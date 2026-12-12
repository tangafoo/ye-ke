import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:byakugan/api/friend_client.dart';
import 'package:byakugan/models/friend_request.dart';
import 'package:byakugan/services/account_link_state.dart';
import 'package:byakugan/theme/breakpoints.dart';
import 'package:byakugan/widgets/current_loc_cursor.dart';
import 'package:byakugan/widgets/friend_request_modal.dart';
import 'package:byakugan/widgets/radar_range_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:geolocator/geolocator.dart';
import 'package:country_flags/country_flags.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ping.dart';
import '../widgets/radar_view.dart';
import '../widgets/bottom_bar.dart';
import '../widgets/hover_tooltip.dart';
import '../api/ping_client.dart';
import '../api/scan_client.dart';
import '../config.dart';
import '../services/identity_service.dart';
import '../services/location_state.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

enum _MapAction { addMarker, scanHere }

enum _City {
  kl('KL', 'MY', LatLng(3.1390, 101.6869)),
  leipzig('Leipzig', 'DE', LatLng(51.3397, 12.3731)),
  brisbane('Brisbane', 'AU', LatLng(-27.4698, 153.0251)),
  bordeaux('Bordeaux', 'FR', LatLng(44.8378, -0.5792));

  const _City(this.label, this.countryCode, this.center);

  final String label;
  final String countryCode;
  final LatLng center;
}

enum _PanelChoice {
  stories('assets/images/radar-sub.webp'),
  range('assets/images/radar-range.webp');

  const _PanelChoice(this.asset);
  final String asset;
}

enum _ScanFilter {
  pings('Pings'),
  stories('Cop Stories'),
  all('All');

  const _ScanFilter(this.label);
  final String label;
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => MapScreenState();
}

class MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final _mapController = MapController();
  final _tileProvider = NetworkTileProvider(
    headers: {
      'User-Agent': 'Yeke/1.0 (+https://yeeeke.com; yeeee.ke@gmail.com)',
    },
  );
  final _client = PingClient(baseUrl: apiBaseUrl);
  final _scanClient = ScanClient(baseUrl: apiBaseUrl);
  final _friendClient = FriendClient(baseUrl: apiBaseUrl);

  Timer? _friendPoll;
  DateTime? _friendPollUntil;
  List<FriendRequest> _friendRequests = const [];
  AppLifecycleListener? _lifecycle;
  bool _friendPromptShown = false;

  var _mapReady = false;
  var _didAutoCenter = false;

  static const _twoFingerZoomDistance = 140;
  static const _trackpadZoomDistance = 200;
  static const _zoomStepThreshold = 0.001;

  var _trackpadActive = false;
  double _lastTrackpadScale = 1;

  Offset? _lastTwoFingerFocal;
  double _lastTwoFingerSpan = 0;

  late final _bubbleAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final _bubbleCurve = CurvedAnimation(
    parent: _bubbleAnim,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeIn,
  );
  late final _bubbleScale = Tween<double>(
    begin: 0.85,
    end: 1.0,
  ).animate(_bubbleCurve);

  final _activeMapPointers = <int, Offset>{};

  var _covered = false;

  late final _moveAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 888),
  );
  VoidCallback? _moveTick;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _resumeFriendPoll,
      onPause: () => _friendPoll?.cancel(),
      onHide: () => _friendPoll?.cancel(),
    );
    LocationState.permission.addListener(_onLocationSignal);
    LocationState.deviceLocationOn.addListener(_onLocationSignal);
    _loadStart();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _citySelectorTimer?.cancel();
    _currentLocSub?.cancel();
    _moveAnim.dispose();

    // Friendpoll
    _friendPoll?.cancel();
    _lifecycle?.dispose();

    _bubbleCurve.dispose();
    _bubbleAnim.dispose();

    LocationState.permission.removeListener(_onLocationSignal);
    LocationState.deviceLocationOn.removeListener(_onLocationSignal);

    super.dispose();
  }

  void centerOnMe() => _centerOnMe();

  /// Called when the already-selected Map tab is tapped again.
  void toggleRadar() {
    if (!mounted) return;
    setState(() => _radarFull = !_radarFull);
  }

  void _dismissBubble() {
    if (_tapped == null) return;
    _bubbleAnim.reverse().whenComplete(() {
      if (mounted && _bubbleAnim.isDismissed) {
        setState(() => _tapped = null);
      }
    });
  }

  // Friendpoll
  Future<void> pollForFriends() async {
    await AccountLinkState.refresh();
    if (!AccountLinkState.isLinked) return;

    final token = await IdentityService().token();
    if (token == null) return;

    _friendPollUntil = DateTime.now().add(const Duration(minutes: 5));
    _armFriendPoll(token);
  }

  void _armFriendPoll(String token) {
    _friendPoll?.cancel();
    _pollFriends(token);
    _friendPoll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _pollFriends(token),
    );
  }

  Future<void> _pollFriends(String token) async {
    final until = _friendPollUntil;
    if (until == null || !DateTime.now().isBefore(until)) {
      _friendPoll?.cancel();
      return;
    }

    final list = await _friendClient.pending(token);
    if (list == null || !mounted) return;

    if (list.length != _friendRequests.length ||
        !list.every(
          (r) => _friendRequests.any(
            (e) => e.id == r.id && e.otherAccepted == r.otherAccepted,
          ),
        )) {
      setState(() => _friendRequests = list);
    }

    if (_friendRequests.isNotEmpty && !_friendPromptShown && mounted) {
      // _friendPromptShown = true;
      // unawaited(
      //   _friendRequests.length == 1
      //       ? showFriendRequest(context, _friendRequests.first)
      //       : showFriendRequests(context, _friendRequests),
      // );
    }
  }

  void _resumeFriendPoll() {
    final until = _friendPollUntil;
    if (until == null || !DateTime.now().isBefore(until)) return;

    IdentityService().token().then((t) {
      if (t != null && mounted) _armFriendPoll(t);
    });
  }

  void _zoomBy(double zoomDelta, Offset focal) {
    if (zoomDelta.abs() < _zoomStepThreshold) return;

    final camera = _mapController.camera;
    final target = camera.clampZoom(camera.zoom + zoomDelta);
    if ((target - camera.zoom).abs() < _zoomStepThreshold) return;

    _mapController.move(camera.focusedZoomCenter(focal, target), target);
  }

  void _captureTwoFingerTracking() {
    final points = _activeMapPointers.values.toList();

    if (points.length != 2) {
      _lastTwoFingerFocal = null;
      _lastTwoFingerSpan = 0;
      return;
    }

    _lastTwoFingerFocal = (points[0] + points[1]) / 2;
    _lastTwoFingerSpan = (points[0] - points[1]).distance;
  }

  void _onMapPointerDown(PointerDownEvent event, LatLng _) {
    _activeMapPointers[event.pointer] = event.localPosition;
    _captureTwoFingerTracking();
  }

  void _onMapPointerMove(PointerMoveEvent event, LatLng _) {
    if (!_activeMapPointers.containsKey(event.pointer)) return;
    _activeMapPointers[event.pointer] = event.localPosition;

    final lastFocal = _lastTwoFingerFocal;
    if (_activeMapPointers.length != 2 || lastFocal == null) return;

    final points = _activeMapPointers.values.toList();
    final focal = (points[0] + points[1]) / 2;
    final span = (points[0] - points[1]).distance;

    final scaleStep = span > 0 && _lastTwoFingerSpan > 0
        ? math.log(span / _lastTwoFingerSpan) / math.ln2
        : 0.0;
    final swipeStep = -(focal.dy - lastFocal.dy) / _twoFingerZoomDistance;

    _lastTwoFingerSpan = span;
    _lastTwoFingerFocal = focal;

    final zoomDelta = scaleStep.abs() >= _zoomStepThreshold
        ? scaleStep
        : swipeStep;

    _zoomBy(zoomDelta, focal);
  }

  void _onMapPointerUp(PointerUpEvent event, LatLng _) =>
      _endMapPointer(event.pointer);

  void _onMapPointerCancel(PointerCancelEvent event, LatLng _) =>
      _endMapPointer(event.pointer);

  void _endMapPointer(int pointer) {
    _activeMapPointers.remove(pointer);
    _captureTwoFingerTracking();
  }

  // Trackpad handlers for zoom
  void _onTrackpadPanZoomStart(PointerPanZoomStartEvent _) {
    _trackpadActive = true;
    _lastTrackpadScale = 1;
  }

  void _onTrackpadPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (!_trackpadActive) return;

    final scaleStep = event.scale > 0 && _lastTrackpadScale > 0
        ? math.log(event.scale / _lastTrackpadScale) / math.ln2
        : 0.0;
    _lastTrackpadScale = event.scale > 0 ? event.scale : _lastTrackpadScale;

    final swipeStep = -event.panDelta.dy / _trackpadZoomDistance;
    final zoomDelta = scaleStep.abs() >= _zoomStepThreshold
        ? scaleStep
        : swipeStep;

    _zoomBy(zoomDelta, event.localPosition);
  }

  void _onTrackpadPanZoomEnd(PointerPanZoomEndEvent _) {
    _trackpadActive = false;
    _lastTrackpadScale = 1;
  }

  void _animatedMove(
    LatLng dest,
    double destZoom, {
    Curve curve = Curves.easeInCubic,
  }) {
    final cam = _mapController.camera;
    final lat = Tween<double>(begin: cam.center.latitude, end: dest.latitude);
    final lng = Tween<double>(begin: cam.center.longitude, end: dest.longitude);
    final zoom = Tween<double>(begin: cam.zoom, end: destZoom);

    if (_moveTick != null) _moveAnim.removeListener(_moveTick!);
    _moveTick = () {
      final t = curve.transform(_moveAnim.value);
      _mapController.move(
        LatLng(lat.transform(t), lng.transform(t)),
        zoom.transform(t),
      );
    };

    _moveAnim
      ..addListener(_moveTick!)
      ..forward(from: 0);
  }

  void _fitRange(double rangeM) {
    final loc = _currentLoc;
    if (loc == null || !_mapReady) return;

    final dLat = rangeM / 111320.0;
    final dLng = rangeM / (111320.0 * math.cos(loc.latitude * math.pi / 180.0));
    final bounds = LatLngBounds(
      LatLng(loc.latitude - dLat, loc.longitude - dLng),
      LatLng(loc.latitude + dLat, loc.longitude + dLng),
    );

    final fullRadarH = MediaQuery.sizeOf(context).height / 3;
    final fitted = CameraFit.bounds(
      bounds: bounds,
      padding: EdgeInsets.fromLTRB(
        48,
        fullRadarH + 48,
        48,
        kBottomBarHeight + 64,
      ),
    ).fit(_mapController.camera);

    _animatedMove(fitted.center, fitted.zoom, curve: Curves.easeIn);
  }

  var _radarFull = false;
  var _busy = false;

  // ignore: unused_field
  List<Ping> _pings = []; // waiting for the ping UI
  Timer? _debounce;

  static const _kCity = 'map_city';

  var _city = _City.kl;

  LatLng? _startingFrame;
  LatLng? _currentLoc;
  StreamSubscription<Position>? _currentLocSub;

  final double _startZoom = 12;
  var _dragRegistered = false;

  Timer? _citySelectorTimer;

  var _following = false;
  LatLng? _pendingCenter;

  Future<void> _loadStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prevSelectedCity = _City.values
          .asNameMap()[prefs.getString(_kCity)];
      if (prevSelectedCity != null) _city = prevSelectedCity;
    } catch (e) {
      debugPrint("[SharedPrefs] load failed: $e");
    }
    if (!mounted) return;
    setState(() => _startingFrame = _city.center);

    unawaited(_followLocation());
  }

  Future<void> _followLocation() async {
    if (_following) return;
    _following = true;

    try {
      final p = await LocationState.refresh();
      if (!mounted || !LocationState.isGranted(p)) return;

      _startStream();

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
      } catch (e) {
        debugPrint('[map] fresh location input failed: $e');
        pos = await _lastKnown();
      }
      if (pos == null || !mounted || !LocationState.granted) return;

      final fix = LatLng(pos.latitude, pos.longitude);
      debugPrint('[map] fix ${fix.latitude}, ${fix.longitude}');
      setState(() => _currentLoc = fix);
      if (_mapReady && !_didAutoCenter) {
        _didAutoCenter = true;
        _animatedMove(fix, 16);
      }
    } catch (e) {
      debugPrint("could not get current position: $e");
    } finally {
      _following = false;
    }
  }

  void _startStream() {
    _currentLocSub ??=
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
          ),
        ).listen(
          (pos) {
            debugPrint('[map] stream ${pos.latitude} ${pos.longitude}');
            if (!mounted) return;
            setState(() => _currentLoc = LatLng(pos.latitude, pos.longitude));
          },
          onError: (Object e) {
            debugPrint('[map] stream error: $e');
            _currentLocSub?.cancel();
            _currentLocSub = null;
          },
        );
  }

  void _onLocationSignal() {
    final live = LocationState.granted && LocationState.deviceLocationOn.value;

    if (!live) {
      _currentLocSub?.cancel();
      _currentLocSub = null;

      if (_currentLoc != null && mounted) setState(() => _currentLoc = null);
      return;
    }

    if (_currentLocSub != null) return;
    unawaited(_followLocation());
  }

  Future<Position?> _lastKnown() async {
    try {
      // I guess this is a separate thing from the 4 LatLng selector. preserve this.
      final last = await Geolocator.getLastKnownPosition().timeout(
        const Duration(seconds: 3),
      );
      if (last == null) return null;
      if (DateTime.now().difference(last.timestamp) >
          const Duration(minutes: 5)) {
        return null;
      }

      return last;
    } catch (_) {
      return null;
    }
  }

  void _centerOnMe() {
    HapticFeedback.selectionClick();
    final loc = _currentLoc;

    if (loc == null) {
      unawaited(_followLocation());
      return;
    }
    _animatedMove(loc, 18);
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refresh);
  }

  void _onMapEvent(MapEvent event) {
    if (event.source != MapEventSource.onDrag) return;

    if (!_dragRegistered) setState(() => _dragRegistered = true);
    _citySelectorTimer?.cancel();
    _citySelectorTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _dragRegistered = false);
    });
  }

  void _jumpTo(_City city) {
    HapticFeedback.selectionClick();
    setState(() {
      _city = city;
      _pendingCenter = city.center;
      _covered = true;
    });
    SharedPreferences.getInstance().then((p) => p.setString(_kCity, city.name));
  }

  void _onCoverFaded() {
    if (!_covered) return;
    _mapController.move(_pendingCenter ?? _city.center, _startZoom);
    setState(() {
      _covered = false;
      _pendingCenter = null;
    });
  }

  Future<void> _refresh() async {
    try {
      final token = await IdentityService().token();
      final pings = await _client.inBounds(
        _mapController.camera.visibleBounds,
        token: token,
      );

      if (!mounted) return;
      _pings = pings;
    } catch (e) {
      debugPrint('refresh failed: $e');
    }
  }

  // ignore: unused_element
  Future<void> _ping() async {
    // waiting for the ping UI
    if (_busy) return;
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();

    try {
      final token = await IdentityService().token();
      if (token == null) return; //Save to local DB here

      final pos = await Geolocator.getCurrentPosition();
      final p = await _client.create(
        kind: 'roadblock',
        lat: pos.latitude,
        lng: pos.longitude,
        token: token,
      );
      if (p == null || !mounted) return;

      _mapController.move(LatLng(p.lat, p.lng), 18);
      await _refresh();
      unawaited(pollForFriends());
    } on PingCooldownException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ----------------------------------------------------- RADAR VIEW

  /// Succinct is the resting state: one selected panel button, the label and
  /// a still-sweeping mini radar. Full is the 1/4 controls + 3/4 radar layout.
  var _filter = _ScanFilter.all;
  var _selection = _PanelChoice.stories;
  static const _radarTransition = Duration(milliseconds: 300);

  void _toggleSelection() => setState(
    () => _selection = _selection == _PanelChoice.stories
        ? _PanelChoice.range
        : _PanelChoice.stories,
  );

  Widget _panelButton(
    _PanelChoice choice, {
    Key? key,
    required bool selected,
    required VoidCallback onTap,
    bool succinct = false,
  }) {
    final image = AnimatedScale(
      scale: selected ? 1.15 : 1,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutExpo,
      child: Image.asset(
        choice.asset,
        width: 42,
        height: 42,
        fit: BoxFit.contain,
      ),
    );

    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutExpo,
        color: selected ? YeKe.bg1 : YeKe.scaley,
        child: succinct
            ? Padding(padding: const EdgeInsets.all(16), child: image)
            : AnimatedPadding(
                curve: Curves.easeOutExpo,
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.all(selected ? 8 : 12),
                child: Center(child: image),
              ),
      ),
    );
  }

  /// Both succinct and full states build the same widget so the sweep never
  /// stops across the transition. Branches by mode so future scanners (e.g.
  /// carbon emissions) can swap radar configs here.
  RadarView _radar({double dotRadius = 8}) => switch (_selection) {
    _PanelChoice.stories => RadarView(
      dotRadius: dotRadius,
      rangeStep: _rangeIndex,
    ),
    _PanelChoice.range => RadarView(
      dotRadius: dotRadius,
      rangeStep: _rangeIndex,
    ),
  };

  Widget _succinctRadar(double height) {
    return Stack(
      key: const ValueKey('radar-succinct'),
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: YeKe.cement),
        const GrainOverlay(seed: 16, count: 1000, intensity: 0.5),
        Row(
          children: [
            SizedBox(
              // custom hardcoded width set here
              width: 64.0,
              height: height,
              child: _panelButton(
                _selection,
                selected: true,
                succinct: true,
                onTap: _toggleSelection,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'RADAR VIEW',
                    style: TextStyle(
                      fontFamily: 'Chelsea',
                      fontSize: 16,
                      letterSpacing: 0.7,
                      color: YeKe.bg1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Placeholder until the ledger feeds a real count.
                  const Text(
                    '0 police stories found',
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'Faculty',
                      color: Colors.black,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox.square(
                dimension: height - 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: YeKe.night,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: _radar(dotRadius: 4),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static const _rangeMeters = <double>[50, 200, 500, 1000, 2000];

  double _currentRange = 50;
  var _adjustingRange = false;
  int _cursorIndex = 0;

  int get _rangeIndex => _rangeMeters.indexOf(_currentRange);

  String get _rangeLabel {
    if (_rangeIndex == 0) return 'Nearby';
    if (_rangeIndex == _rangeMeters.length - 1) return "Max.";
    return _currentRange >= 1000
        ? '${(_currentRange / 1000).toStringAsFixed(0)}km'
        : '${_currentRange.round()}m';
  }

  Widget _fullRadar() {
    return Stack(
      key: const ValueKey('radar-full'),
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: YeKe.cement),
        const GrainOverlay(),
        Row(
          children: [
            Expanded(
              flex: 1,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutBack,
                      switchOutCurve: Curves.easeIn,
                      layoutBuilder: ((currentChild, previousChildren) => Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.center,
                        children: [
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      )),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.85,
                            end: 1.0,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: switch (_selection) {
                        _PanelChoice.stories => _panelButton(
                          _PanelChoice.stories,
                          selected: true,
                          onTap: () =>
                              setState(() => _selection = _PanelChoice.stories),
                        ),
                        _PanelChoice.range => Center(
                          child: Container(
                            color: YeKe.cream.withValues(alpha: 0.6),
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                const SizedBox(height: 10),
                                Container(
                                  color: Colors.black,
                                  child: Padding(
                                    padding: EdgeInsetsGeometry.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: const Text(
                                      'Range',
                                      style: TextStyle(
                                        fontFamily: 'Chelsea',
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: YeKe.white,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: RadarRangeSlider(
                                      value: _rangeIndex.toDouble(),
                                      onChangeStart: (_) {
                                        setState(() => _adjustingRange = true);
                                        _fitRange(_currentRange);
                                      },
                                      onChanged: (double newValue) {
                                        final next =
                                            _rangeMeters[newValue.round()];
                                        if (next == _currentRange) return;
                                        setState(() => _currentRange = next);
                                        _fitRange(next);
                                      },
                                      onChangeEnd: (_) {
                                        setState(() => _adjustingRange = false);
                                      },
                                    ),
                                  ),
                                ),
                                MenuAnchor(
                                  style: const MenuStyle(
                                    backgroundColor: WidgetStatePropertyAll(
                                      YeKe.bg1,
                                    ),
                                    elevation: WidgetStatePropertyAll(0),
                                    padding: WidgetStatePropertyAll(
                                      EdgeInsets.zero,
                                    ),
                                  ),
                                  builder: (context, controller, _) =>
                                      GestureDetector(
                                        onTap: () => controller.isOpen
                                            ? controller.close()
                                            : controller.open(),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                _filter.label,
                                                style: const TextStyle(
                                                  fontFamily: 'Faculty',
                                                ),
                                              ),
                                              const Icon(
                                                Icons.arrow_drop_down,
                                                size: 16,
                                                color: YeKe.glow,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  menuChildren: [
                                    for (final f in _ScanFilter.values)
                                      MenuItemButton(
                                        onPressed: () =>
                                            setState(() => _filter = f),
                                        child: Text(f.label),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      },
                    ),
                  ),
                  Expanded(
                    child: _panelButton(
                      _PanelChoice.range,
                      selected: _selection == _PanelChoice.range,
                      onTap: _toggleSelection,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 24,
                    child: Center(
                      child: Text(
                        'YeKe Scanner 1.0',
                        style: TextStyle(
                          fontFamily: 'Faculty',
                          color: YeKe.bg1,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 14, 16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: YeKe.night,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: YeKe.scaley,
                              offset: const Offset(6, 0),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          children: [
                            Positioned.fill(child: _radar()),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                ),
                                child: Text(_rangeLabel),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _radarPanel(double sucHeight, double fullHeight) {
    final isDesktop = Breakpoints.isDesktop(context);
    final screen = MediaQuery.sizeOf(context);

    final width = !isDesktop
        ? double.infinity
        : (_radarFull ? screen.width : ContentWidth.chat);

    return Align(
      alignment: Alignment.topLeft,
      child: AnimatedContainer(
        duration: _radarTransition,
        curve: Curves.easeOut,
        width: width,
        margin: _radarFull
            ? EdgeInsets.zero
            : EdgeInsets.fromLTRB(10, 12, 10, 0),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_radarFull ? 0 : 6),
          boxShadow: [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: _radarTransition,
              curve: Curves.easeInOut,
              // Succinct is exactly one tab-slot tall: a quarter of full.
              height: _radarFull ? fullHeight : sucHeight,
              child: AnimatedSwitcher(
                duration: _radarTransition,
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                transitionBuilder: (child, animation) {
                  // One slide for the whole panel — no per-part choreography.
                  final from = _radarFull
                      ? const Offset(0, 1)
                      : const Offset(0, -1);
                  return SlideTransition(
                    position: Tween<Offset>(
                      begin: from,
                      end: Offset.zero,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  );
                },
                child: _radarFull ? _fullRadar() : _succinctRadar(sucHeight),
              ),
            ),
            GestureDetector(
              onTap: () => setState(() => _radarFull = !_radarFull),
              child: Container(
                width: double.infinity,
                color: YeKe.dusky,
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      _radarFull
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 16,
                      color: YeKe.sub,
                    ),
                    if (!_radarFull)
                      Positioned(
                        right: 4,
                        width: sucHeight - 4,
                        child: Text(
                          _rangeLabel,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'Faculty',
                            fontSize: 11,
                            color: YeKe.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------- ACTIONS

  LatLng? _tapped;

  static const _bubbleW = 210.0;
  static const _bubbleScanRadiusM = 200.0;
  static const _bubbleH = 150.0;
  static const _bubbleMargin = 8.0;

  void _onMapTap(TapPosition tap, LatLng point) {
    if (_tapped != null) {
      _dismissBubble();
      return;
    }

    final cam = _mapController.camera;
    final size = cam.nonRotatedSize;
    final p = cam.latLngToScreenOffset(point);

    final fits =
        p.dy >= _bubbleH + _bubbleMargin &&
        p.dx >= _bubbleW / 2 + _bubbleMargin &&
        p.dx <= size.width - _bubbleW / 2 - _bubbleMargin;

    if (!fits) _animatedMove(point, cam.zoom);

    setState(() => _tapped = point);
    _bubbleAnim.forward(from: 0);
  }

  void _showIncidents(List<Map<String, dynamic>> incidents) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: YeKe.cream,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        minChildSize: 0.25,
        maxChildSize: 0.9,
        builder: (_, scroll) => incidents.isEmpty
            ? const Center(
                child: Text(
                  'No cop stories here yet',
                  style: TextStyle(color: YeKe.night),
                ),
              )
            : ListView.builder(
                controller: scroll,
                itemCount: incidents.length,
                itemBuilder: (_, i) => Card(
                  child: ListTile(
                    title: Text(incidents[i]['title'] as String? ?? ''),
                  ),
                ),
              ),
      ),
    );
  }

  var _scanning = false;

  Future<void> _scanAt(LatLng point, {required double radiusM}) async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      if (!_radarFull) _radarFull = true;
    });

    try {
      // the preview (street photos) comes back first; the scan keeps sweeping
      _scanClient
          .preview(point)
          .then((pre) {
            final imgs = pre?['images'] as List<dynamic>? ?? const [];
            debugPrint(
              '[scan] preview: ${imgs.length} street photos (${pre?['from']})',
            );
            for (final im in imgs.cast<Map<String, dynamic>>()) {
              debugPrint(
                '  ${(im['distance_m'] as num).round()}m ${im['thumb_url']}',
              );
            }
          })
          .catchError((Object e) => debugPrint('[scan] preview failed: $e'));

      final res = await _scanClient.scan(point, radiusM: radiusM);
      if (res == null) {
        debugPrint('[scan] no response');
        return;
      }
      final incidents = res['incidents'] as List<dynamic>? ?? const [];
      final police = res['police'] as List<dynamic>? ?? const [];
      debugPrint(
        '[scan] ${incidents.length} incidents, ${police.length} police stations, lanes ran: ${res['lanes']}',
      );
      for (final i in incidents.cast<Map<String, dynamic>>()) {
        final m = (i['distance_m'] as num).round();
        final date = (i['first_published'] as String? ?? '').split('T').first;
        final articles = i['articles'] as List<dynamic>? ?? const [];
        debugPrint(
          '  ${m}m [${i['status']}] x${articles.length} ${i['place_name']} | ${i['title']} $date',
        );
        if ((i['image_url'] as String? ?? '').isNotEmpty) {
          debugPrint('      photo ${i['image_url']}');
        }
      }
      for (final p in police.cast<Map<String, dynamic>>()) {
        debugPrint(
          '  police ${(p['distance_m'] as num).round()}m ${p['title']}',
        );
      }

      if (!mounted) return;
      if (_showStories) {
        _showIncidents(incidents.cast<Map<String, dynamic>>());
      }
    } catch (e) {
      debugPrint('[scan] failed: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  bool get _showStories => _filter != _ScanFilter.pings;

  Future<void> _onMapAction(_MapAction action) async {
    final point = _tapped!;

    setState(() => _tapped = null);
    switch (action) {
      case _MapAction.addMarker:
        debugPrint('ok $point');
      case _MapAction.scanHere:
        await _scanAt(point, radiusM: _bubbleScanRadiusM);
    }
  }

  Future<void> _scanCurrentLoc() async {
    final point = _currentLoc;
    if (point == null) return;

    HapticFeedback.selectionClick();
    await _scanAt(point, radiusM: _currentRange);
  }

  @override
  Widget build(BuildContext context) {
    // The first frame can arrive with a zero viewport; keep the slot positive
    // so the mini radar's square never gets a negative dimension.
    final isDesktop = Breakpoints.isDesktop(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    final fullRadarHeight = MediaQuery.sizeOf(context).height / 3;
    final succinctHeight = (fullRadarHeight / 4).clamp(64.0, double.infinity);

    return ColoredBox(
      color: YeKe.paint,
      child: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: _startingFrame == null
                  ? const Center(
                      child: CircularProgressIndicator(color: YeKe.rotom),
                    )
                  : Stack(
                      children: [
                        Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerPanZoomStart: _onTrackpadPanZoomStart,
                          onPointerPanZoomUpdate: _onTrackpadPanZoomUpdate,
                          onPointerPanZoomEnd: _onTrackpadPanZoomEnd,
                          child: FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              interactionOptions: const InteractionOptions(
                                flags:
                                    InteractiveFlag.all &
                                    ~InteractiveFlag.pinchMove &
                                    ~InteractiveFlag.pinchZoom &
                                    ~InteractiveFlag.rotate,
                              ),
                              onPointerDown: _onMapPointerDown,
                              onPointerMove: _onMapPointerMove,
                              onPointerUp: _onMapPointerUp,
                              onPointerCancel: _onMapPointerCancel,
                              onMapReady: () {
                                _mapReady = true;
                                _refresh();
                                final fix = _currentLoc;
                                if (fix != null) {
                                  _didAutoCenter = true;
                                  _animatedMove(fix, 16);
                                }
                              },
                              initialCenter: _startingFrame!,
                              initialZoom: _startZoom,
                              onMapEvent: _onMapEvent,
                              maxZoom: 22,
                              onTap: _onMapTap,
                              onSecondaryTap: _onMapTap,
                              onPositionChanged: _onPositionChanged,
                            ),
                            children: [
                              TileLayer(
                                tileProvider: _tileProvider,
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'com.byakugan.byakugan',
                                maxNativeZoom: 19,
                                evictErrorTileStrategy: EvictErrorTileStrategy
                                    .notVisibleRespectMargin,
                                errorTileCallback: (tile, error, stack) =>
                                    debugPrint(
                                      '[tiles] ${tile.coordinates}: $error',
                                    ),
                              ),
                              if (_currentLoc != null) ...[
                                _RangePulseLayer(
                                  point: _currentLoc!,
                                  rangeM: _currentRange,
                                  adjusting: _adjustingRange,
                                ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: _currentLoc!,
                                      width: 35,
                                      height: 35,
                                      child: CurrentLocCursor(
                                        selectedIndex: _cursorIndex,
                                        onChanged: (index) {
                                          setState(() {
                                            _cursorIndex = index;
                                          });
                                        },
                                        onPickerShown: _dismissBubble,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              RichAttributionWidget(
                                alignment: AttributionAlignment.bottomLeft,
                                attributions: [
                                  TextSourceAttribution(
                                    'OpenStreetMap contributors',
                                  ),
                                ],
                              ),
                              if (_tapped != null)
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: _tapped!,
                                      width: _bubbleW,
                                      height: _bubbleH,
                                      alignment: Alignment.topCenter,
                                      child: AnimatedBuilder(
                                        animation: _bubbleAnim,
                                        builder: (_, child) => IgnorePointer(
                                          ignoring:
                                              _bubbleAnim.status ==
                                              AnimationStatus.reverse,
                                          child: FadeTransition(
                                            opacity: _bubbleAnim,
                                            child: ScaleTransition(
                                              scale: _bubbleScale,
                                              alignment: Alignment.bottomCenter,
                                              child: child,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          children: [
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: BackdropFilter(
                                                filter: YeKeFilters.blurSm,
                                                child: Container(
                                                  padding: const EdgeInsets.all(
                                                    8,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: YeKe.night
                                                        .withValues(alpha: 0.2),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        'MARKER'.characters
                                                            .join('\n'),
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          height: 1.2,
                                                          fontSize: 12,
                                                          fontFamily: 'Chelsea',
                                                          color: YeKe.night,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 12),
                                                      Column(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .start,
                                                        children: [
                                                          Container(
                                                            decoration: BoxDecoration(
                                                              boxShadow: [
                                                                BoxShadow(
                                                                  blurRadius: 6,
                                                                  offset:
                                                                      Offset(
                                                                        0,
                                                                        4,
                                                                      ),
                                                                  blurStyle:
                                                                      BlurStyle
                                                                          .inner,
                                                                ),
                                                              ],
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              color: YeKe.rotom,
                                                            ),
                                                            child: FilledButton(
                                                              style: FilledButton.styleFrom(
                                                                backgroundColor:
                                                                    YeKe.door,
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tapTargetSize:
                                                                    MaterialTapTargetSize
                                                                        .shrinkWrap,
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      vertical:
                                                                          0,
                                                                      horizontal:
                                                                          8,
                                                                    ),
                                                                textStyle: const TextStyle(
                                                                  fontSize: 14,
                                                                  color:
                                                                      YeKe.bg1,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                              ),
                                                              onPressed: () =>
                                                                  _onMapAction(
                                                                    _MapAction
                                                                        .addMarker,
                                                                  ),
                                                              child: Text(
                                                                'Add Ping',
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            height: 9,
                                                          ),
                                                          Container(
                                                            decoration: BoxDecoration(
                                                              boxShadow: [
                                                                BoxShadow(
                                                                  blurRadius: 6,
                                                                  offset:
                                                                      Offset(
                                                                        0,
                                                                        4,
                                                                      ),
                                                                  blurStyle:
                                                                      BlurStyle
                                                                          .inner,
                                                                ),
                                                              ],
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              color: YeKe.rotom,
                                                            ),
                                                            child: FilledButton(
                                                              style: FilledButton.styleFrom(
                                                                backgroundColor:
                                                                    Colors
                                                                        .transparent,
                                                                shadowColor: Colors
                                                                    .transparent,
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tapTargetSize:
                                                                    MaterialTapTargetSize
                                                                        .shrinkWrap,
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      vertical:
                                                                          0,
                                                                      horizontal:
                                                                          8,
                                                                    ),
                                                                textStyle: const TextStyle(
                                                                  fontSize: 14,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                              ),
                                                              onPressed: () =>
                                                                  _onMapAction(
                                                                    _MapAction
                                                                        .scanHere,
                                                                  ),
                                                              child: Text(
                                                                'Scan here',
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            CustomPaint(
                                              size: Size(16, 10),
                                              painter: _ArrowPainter(
                                                YeKe.night.withValues(
                                                  alpha: 0.3,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: _covered ? 1 : 0,
                              curve: Curves.easeOut,
                              duration: Duration(milliseconds: 420),
                              onEnd: _onCoverFaded,
                              child: const ColoredBox(color: YeKe.night),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 12,
                          // Clear the 64 px nav bar plus its indicator inset.
                          bottom:
                              kBottomBarHeight +
                              bottomInset +
                              (isDesktop ? 12.0 : 32.0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IgnorePointer(
                                ignoring: _dragRegistered,
                                child: AnimatedOpacity(
                                  opacity: _dragRegistered ? 0 : 1,
                                  duration: const Duration(seconds: 1),
                                  curve: Curves.decelerate,
                                  child: Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: MenuAnchor(
                                      style: const MenuStyle(
                                        backgroundColor: WidgetStatePropertyAll(
                                          Colors.transparent,
                                        ),
                                        elevation: WidgetStatePropertyAll(0),
                                        padding: WidgetStatePropertyAll(
                                          EdgeInsets.zero,
                                        ),
                                      ),
                                      builder: (context, controller, _) =>
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: YeKe.dusky,
                                              elevation: 4,
                                              shadowColor: Colors.black54,
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 2,
                                              ),
                                            ),
                                            onPressed: () => controller.isOpen
                                                ? controller.close()
                                                : controller.open(),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  _city.label,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                CountryFlag.fromCountryCode(
                                                  _city.countryCode,
                                                  theme: const ImageTheme(
                                                    width: 20,
                                                    height: 14,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      menuChildren: [
                                        BackdropFilter(
                                          filter: ImageFilter.blur(
                                            sigmaX: 12,
                                            sigmaY: 4,
                                          ),
                                          child: ColoredBox(
                                            color: YeKe.night.withValues(
                                              alpha: 0.5,
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                              child: Directionality(
                                                textDirection:
                                                    TextDirection.ltr,
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: [
                                                    for (final city
                                                        in _City.values)
                                                      MenuItemButton(
                                                        onPressed: () =>
                                                            _jumpTo(city),
                                                        trailingIcon:
                                                            CountryFlag.fromCountryCode(
                                                              city.countryCode,
                                                              theme:
                                                                  const ImageTheme(
                                                                    width: 22,
                                                                    height: 14,
                                                                  ),
                                                            ),
                                                        child: Text(city.label),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (_currentLoc != null) ...[
                                const SizedBox(width: 8),
                                IgnorePointer(
                                  ignoring: _dragRegistered,
                                  child: AnimatedOpacity(
                                    opacity: _dragRegistered ? 0 : 1,
                                    duration: const Duration(milliseconds: 700),
                                    curve: Curves.easeInOut,
                                    child: FilledButton(
                                      onPressed: _scanning
                                          ? null
                                          : _scanCurrentLoc,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: YeKe.rotom,
                                        foregroundColor: YeKe.white,
                                        disabledBackgroundColor: YeKe.dusky
                                            .withValues(alpha: 0.5),
                                        elevation: 4,
                                        shadowColor: Colors.black54,
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        textStyle: const TextStyle(
                                          fontSize: 14,
                                          fontFamily: 'Chelsea',
                                        ),
                                      ),
                                      child: _scanning
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: YeKe.white,
                                              ),
                                            )
                                          : const Text('Scan'),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 8),
                              ValueListenableBuilder<LocationPermission?>(
                                valueListenable: LocationState.permission,
                                builder: (context, permission, child) =>
                                    ValueListenableBuilder<bool>(
                                      valueListenable:
                                          LocationState.deviceLocationOn,
                                      builder: (context, deviceLocationOn, _) {
                                        final granted = LocationState.isGranted(
                                          permission,
                                        );
                                        final enabled =
                                            granted && deviceLocationOn;
                                        final live = _currentLoc != null;
                                        final locating =
                                            enabled && !live && _following;

                                        final button = IconButton.filled(
                                          onPressed: enabled
                                              ? _centerOnMe
                                              : null,
                                          style: IconButton.styleFrom(
                                            backgroundColor: live
                                                ? YeKe.astroboy
                                                : YeKe.dusky,
                                            disabledBackgroundColor: YeKe.dusky
                                                .withValues(alpha: 0.5),
                                          ),
                                          icon: locating
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: YeKe.door,
                                                      ),
                                                )
                                              : Icon(
                                                  Icons.location_pin,
                                                  color: live
                                                      ? YeKe.night
                                                      : YeKe.door.withValues(
                                                          alpha: enabled
                                                              ? 1
                                                              : 0.5,
                                                        ),
                                                  size: 18,
                                                ),
                                        );

                                        return enabled
                                            ? button
                                            : HoverTooltip(
                                                title: 'No location enabled',
                                                child: button,
                                              );
                                      },
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            Positioned.fill(
              child: _radarPanel(succinctHeight, fullRadarHeight),
            ),
          ],
        ),
      ),
    );
  }
}

class _RangePulseLayer extends StatefulWidget {
  const _RangePulseLayer({
    required this.point,
    required this.rangeM,
    required this.adjusting,
  });

  final LatLng point;
  final double rangeM;
  final bool adjusting;

  @override
  State<_RangePulseLayer> createState() => _RangePulseLayerState();
}

class _RangePulseLayerState extends State<_RangePulseLayer>
    with TickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  late final _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  late double _displayedRangeM = widget.rangeM;
  Tween<double>? _rangeTween;

  Timer? _resumeTimer;
  var _showBorder = false;

  void _activateBorder() {
    _resumeTimer?.cancel();
    _pulse.stop();
    _pulse.value = 0;
    if (!_spin.isAnimating) _spin.repeat();
    if (!_showBorder) setState(() => _showBorder = true);
  }

  void _scheduleResume() {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || widget.adjusting) return;
      _spin.stop();
      setState(() => _showBorder = false);
      _pulse.repeat();
    });
  }

  @override
  void initState() {
    super.initState();
    _morph.addListener(() {
      final tween = _rangeTween;
      if (tween != null) {
        _displayedRangeM = tween.transform(
          Curves.easeOutCubic.transform(_morph.value),
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant _RangePulseLayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.adjusting && !oldWidget.adjusting) {
      _activateBorder();
    }

    if (oldWidget.rangeM != widget.rangeM) {
      _activateBorder();
      _rangeTween = Tween<double>(begin: _displayedRangeM, end: widget.rangeM);
      _morph.forward(from: 0);

      if (!widget.adjusting) _scheduleResume();
    } else if (!widget.adjusting && oldWidget.adjusting) {
      _scheduleResume();
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _pulse.dispose();
    _spin.dispose();
    _morph.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext contex) {
    final camera = MapCamera.of(context);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulse, _spin, _morph]),
        builder: (context, _) {
          if (_showBorder) {
            final center = camera.latLngToScreenOffset(widget.point);
            final edgeLat = LatLng(
              widget.point.latitude + (_displayedRangeM / 111320.0),
              widget.point.longitude,
            );
            final radiusPx =
                (camera.latLngToScreenOffset(edgeLat) - center).distance;

            return IgnorePointer(
              child: CustomPaint(
                size: Size.infinite,
                painter: _SpiningRangePainter(
                  center: center,
                  radiusPx: radiusPx,
                  angle: _spin.value * 2 * math.pi,
                  color: YeKe.door.withValues(alpha: 0.5),
                ),
              ),
            );
          }

          final t = const Interval(
            0,
            1600 / 2600,
            curve: Curves.easeIn,
          ).transform(_pulse.value);

          return CircleLayer(
            circles: [
              CircleMarker(
                point: widget.point,
                radius: widget.rangeM * t,
                useRadiusInMeter: true,
                color: YeKe.stand.withValues(alpha: 0.5 * (1 - t)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SpiningRangePainter extends CustomPainter {
  const _SpiningRangePainter({
    required this.center,
    required this.radiusPx,
    required this.angle,
    required this.color,
  });

  final Offset center;
  final double radiusPx;
  final double angle;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (radiusPx <= 0) return;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.butt;

    const segments = 27;
    const sweep = (2 * math.pi / segments) * 0.6;
    final rect = Rect.fromCircle(center: center, radius: radiusPx);

    for (var i = 0; i < segments; i++) {
      final start = angle + (i * 2 * math.pi / segments);
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpiningRangePainter old) =>
      old.center != center ||
      old.radiusPx != radiusPx ||
      old.angle != angle ||
      old.color != color;
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ArrowPainter old) => old.color != color;
}
