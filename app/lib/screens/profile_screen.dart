import 'dart:async';
import 'dart:ui';

import 'package:byakugan/screens/profile_copy.dart';
import 'package:byakugan/screens/quick_actions_copy.dart';
import 'package:byakugan/services/notification_state.dart';
import 'package:byakugan/services/quick_actions_service.dart';
import 'package:byakugan/theme/breakpoints.dart';
import 'package:byakugan/widgets/bottom_bar.dart';
import 'package:byakugan/widgets/link_account_modal.dart';
import 'package:byakugan/widgets/sign_in_modal.dart';
import 'package:byakugan/widgets/sign_out_modal.dart';
import 'package:byakugan/services/yeke_toast.dart';
import 'package:byakugan/widgets/hover_tooltip.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/avatar_client.dart';
import '../api/personal_data_client.dart';
import '../widgets/anchored_dropdown.dart';
import '../widgets/del_account_modal.dart';
import '../widgets/personal_data_chip.dart';
import '../widgets/personal_data_overlay.dart';
import '../config.dart';
import '../services/avatar_state.dart';
import '../services/location_state.dart';
import '../services/identity_service.dart';
import '../services/wallpaper_service.dart';
import '../services/account_link_state.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

/// Flutter's canonical 26% black step — just above a "very subtle" 12%, and
/// below the 38% that would start flattening the art. A plain ColoredBox, not
/// an Opacity widget: fractional Opacity needs an offscreen buffer.
const _scrim = Colors.black26;

/// The `ANONYMOUS` tag (or `@handle`). Separate style from the name below.
var _anonTagStyle = TextStyle(
  color: YeKe.white.withValues(alpha: 0.8),
  fontFamily: 'Faculty',
  letterSpacing: 1.5,
  fontSize: 10,
);

/// The namegen two-word name — its own Text so it can be styled on its own.
const _anonNameStyle = TextStyle(
  color: YeKe.white,
  fontFamily: 'Chelsea',
  fontSize: 16,
  letterSpacing: 0.7,
  fontWeight: FontWeight.bold,
);

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with TickerProviderStateMixin {
  final _avatar = AvatarClient(baseUrl: apiBaseUrl);
  final _pdClient = PersonalDataClient(baseUrl: apiBaseUrl);
  PersonalData? _pd;
  final _picker = ImagePicker();
  final _identity = IdentityService();

  String? _avatarUrl;
  bool _linked = false;
  String _identityText = ''; // handle when linked, anonName otherwise
  bool _busy = false;
  bool _signingOut = false;

  /// Hold the bare wallpaper to ghost the UI away and fade out its grain.
  bool _showWallpaper = false;
  static const _revealDuration = Duration(milliseconds: 260);

  /// Movement since the hold began, -1..1. Eased tween retargeted from the
  /// current value — the smooth follow that felt right; no raw notifier jump.
  static const _tiltDuration = Duration(milliseconds: 180);
  late final AnimationController _tiltCtl = AnimationController(
    vsync: this,
    duration: _tiltDuration,
  );
  late final Animation<double> _tiltCurve = CurvedAnimation(
    parent: _tiltCtl,
    curve: const Interval(0.12, 1.0, curve: Curves.easeOut),
  );
  Tween<Offset> _tiltTween = ConstantTween(Offset.zero);
  Offset? _tiltOrigin;

  Timer? _holdTimer;
  Offset? _holdStart;

  static const _holdDelay = Duration(milliseconds: 500);
  static const _holdMoveSlop = 24.0;

  void _cancelHoldWallpaperReveal() {
    _holdTimer?.cancel();
    _holdStart = null;
  }

  void _updateTiltAt(Offset global) {
    final origin = _tiltOrigin ?? global;

    final size = MediaQuery.sizeOf(context);
    final dx = (global.dx - origin.dx) / (size.width / 2);
    final dy = (global.dy - origin.dy) / (size.height / 2);

    _setTilt(Offset(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0)));
  }

  void _onHoldDown(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;

    _cancelHoldWallpaperReveal();

    final origin = e.localPosition;
    _holdStart = origin;
    _holdTimer = Timer(_holdDelay, () {
      if (!mounted || _holdStart == null) return;
      _tiltOrigin = origin;
      _setTilt(Offset.zero);
      setState(() => _showWallpaper = true);
    });
  }

  void _onHoldMove(PointerMoveEvent e) {
    final start = _holdStart;
    if (start == null) return;
    if (_showWallpaper) {
      _updateTiltAt(e.localPosition);
    } else if ((e.localPosition - start).distance > _holdMoveSlop) {
      _cancelHoldWallpaperReveal();
    }
  }

  void _onHoldUp(_) {
    final revealing = _showWallpaper;
    _cancelHoldWallpaperReveal();
    if (revealing) _endReveal();
  }

  void _setTilt(Offset target) {
    final current = _tiltTween.evaluate(_tiltCurve);
    _tiltTween = Tween<Offset>(begin: current, end: target);
    _tiltCtl.forward(from: 0);
  }

  void _endReveal() {
    _tiltOrigin = null;
    _setTilt(Offset.zero);
    if (mounted) setState(() => _showWallpaper = false);
  }

  /// Hold the avatar itself to pop it out over a black scrim, Instagram-style.
  /// The overlay is a sibling layer, so the source avatar stays where it is.
  OverlayEntry? _avatarRevealEntry;
  static const _avatarRevealDuration = Duration(milliseconds: 320);
  late final AnimationController _avatarRevealCtl = AnimationController(
    vsync: this,
    duration: _avatarRevealDuration,
  );

  void _startAvatarReveal() {
    if (_busy || _avatarUrl == null || _avatarRevealEntry != null) return;
    final box =
        _avatarAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final source = box.localToGlobal(Offset.zero) & box.size;
    final url = _avatarUrl!;
    final entry = OverlayEntry(
      builder: (_) => _AvatarRevealLayer(
        animation: _avatarRevealCtl,
        source: source,
        url: url,
      ),
    );
    Overlay.of(context).insert(entry);
    _avatarRevealEntry = entry;
    _avatarRevealCtl.forward();
  }

  void _endAvatarReveal() {
    final entry = _avatarRevealEntry;
    if (entry == null) return;
    _avatarRevealCtl.reverse().whenComplete(() {
      // A new hold may have started during the reverse — don't kill it.
      if (_avatarRevealEntry == entry) {
        entry.remove();
        _avatarRevealEntry = null;
      }
    });
  }

  @override
  void dispose() {
    _borderTimer?.cancel();
    _avatarRevealEntry?.remove();
    _avatarRevealCtl.dispose();
    _tiltCtl.dispose();
    _gearSpin.dispose();
    _cancelHoldWallpaperReveal();
    super.dispose();
  }

  /// Link + measured anchor so the dropdown knows which way to open.
  final LayerLink _avatarLink = LayerLink();
  final GlobalKey _avatarAnchorKey = GlobalKey();

  bool? _desktop;

  int _wallpaperIndex = 0;

  QuickActionService? _quickAction;
  int _quickActionIndex = 0;

  bool _notifBusy = false;
  bool _locBusy = false;

  void _showToast(String text) {
    YekeToast.show(
      text,
      actionLabel: kIsWeb ? 'Dismiss' : 'Go',
      onAction: kIsWeb ? null : () => unawaited(openAppSettings()),
    );
  }

  static String _notifLabel(PermissionStatus? s) => switch (s) {
    null => 'Status unavailable',
    PermissionStatus.granted ||
    PermissionStatus.provisional ||
    PermissionStatus.limited => 'On',
    PermissionStatus.permanentlyDenied => 'Denied',
    _ => 'Not set',
  };

  /// The Saved panel's edge follows the wallpaper, but half a second late —
  /// the picture lands first, then the chrome catches up.
  static const _borderDelay = Duration(milliseconds: 500);
  static const _borderFade = Duration(milliseconds: 400);
  static const _cardMaxWidth = 560.0;

  /// Settings gear: one 360° ease-in turn per tap. Only the asset rotates —
  /// the black plate behind it stays put.
  static const _gearSpinDuration = Duration(seconds: 1);
  late final AnimationController _gearSpin = AnimationController(
    vsync: this,
    duration: _gearSpinDuration,
  );
  late final Animation<double> _gearTurn = CurvedAnimation(
    parent: _gearSpin,
    curve: Curves.easeIn,
  );

  void _spinGear() {
    HapticFeedback.selectionClick();
    _gearSpin.forward(from: 0);
  }

  static const _changeButtonDx = 8.0;
  static const _changeButtonDy = 4.0;

  static const _avatarTopOverhang = 24.0;
  final double _avatarSize = 64.0;
  static double _avatarRightOverhang(bool desktop) =>
      (desktop ? 28.0 : 8.0) + _changeButtonDx;

  static const _changeButtonSize = 32.0;

  Timer? _borderTimer;
  Color _savedBorder = WallpaperService.items.first.border;

  @override
  void initState() {
    super.initState();
    _load();
    _loadQuickAction();
    LocationState.refresh();
    NotificationState.refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final desktop = Breakpoints.isDesktop(context);
    if (desktop == _desktop) return;
    _desktop = desktop;
    _borderTimer?.cancel();
    // Synchronous restore from the startup-warmed cache: the FIRST frame
    // already shows the saved choice — no default-art flash, no crossfade.
    final index = WallpaperService.instance.load(desktop: desktop);
    setState(() {
      _wallpaperIndex = index;
      _savedBorder = WallpaperService.forPlatform(desktop)[index].border;
    });
  }

  Future<void> _loadQuickAction() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    final service = QuickActionService(prefs);
    setState(() {
      _quickAction = service;
      _quickActionIndex = service.load();
    });
  }

  void _cycleQuickAction(int delta) {
    final service = _quickAction;
    if (service == null) return;

    final next = service.step(_quickActionIndex, delta);
    setState(() => _quickActionIndex = next);
    unawaited(service.save(next));
  }

  static String _locLabel(
    LocationPermission? p,
    bool service,
    LocationAccuracyStatus? acc,
  ) {
    if (!LocationState.isGranted(p)) {
      return switch (p) {
        LocationPermission.deniedForever => 'Not shared',
        LocationPermission.unableToDetermine => 'Status Unavailable',
        _ => 'Not set',
      };
    }

    if (!service) return 'On - device off';
    if (acc == LocationAccuracyStatus.reduced) return 'On (approximate)';
    return 'On';
  }

  Future<void> _toggleLocation(bool on) async {
    if (_locBusy) return;
    setState(() => _locBusy = true);
    HapticFeedback.selectionClick();

    try {
      if (on) {
        final p = await Geolocator.requestPermission();

        if (p == LocationPermission.deniedForever) {
          LocationState.permission.value = p;

          if (!await openAppSettings()) _showToast(ProfileCopy.locOn);
        } else {
          await LocationState.refresh();
        }
      } else {
        _showToast(ProfileCopy.locOff);
      }
    } catch (e) {
      debugPrint('location toggle failed: $e');
    }

    if (mounted) setState(() => _locBusy = false);
  }

  Future<void> _toggleNotifications(bool on) async {
    if (_notifBusy) return;
    setState(() => _notifBusy = true);
    HapticFeedback.selectionClick();

    try {
      if (on) {
        final s = await Permission.notification.request();

        if (!NotificationState.isGranted(s)) _showToast(ProfileCopy.notifOn);
        await NotificationState.refresh();
      } else {
        _showToast(ProfileCopy.notifOff);
      }
    } catch (e) {
      debugPrint('notification toggle failed: $e');
    }

    if (mounted) setState(() => _notifBusy = false);
  }

  /// The arrows move the index and remember it locally; nothing hits the DB.
  void _cycleWallpaper(int delta) {
    final desktop = _desktop ?? Breakpoints.isDesktop(context);
    final service = WallpaperService.instance;
    final list = WallpaperService.forPlatform(desktop);
    final current = _wallpaperIndex.clamp(0, list.length - 1);
    final next = service.step(current, delta, desktop: desktop);

    setState(() => _wallpaperIndex = next);
    service.save(next, desktop: desktop);

    // Rapid taps restart the wait — only the last wallpaper's colour lands.
    _borderTimer?.cancel();
    _borderTimer = Timer(_borderDelay, () {
      if (!mounted) return;
      setState(() => _savedBorder = list[next].border);
    });
  }

  Future<void> _load() async {
    // Retries registration on a launch that was offline, so the avatar row
    // exists by the time someone wants to change their picture.
    await _identity.ensureRegistered();
    final token = await _identity.token();
    if (token == null) return;

    final profile = await _avatar.load(token);
    if (mounted && profile != null) {
      setState(() {
        _avatarUrl = profile.avatarUrl;
        _linked = profile.isLinked;
        _identityText = profile.isLinked ? profile.handle : profile.anonName;
      });
      AvatarState.set(_avatarUrl);
      // Same /me answer feeds the shared cache — no second request.
      AccountLinkState.remember(profile.isLinked, profile.handle);
    }

    final pd = await _pdClient.load(token);
    if (mounted) setState(() => _pd = pd);
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await _identity.signOut();
      AccountLinkState.forget();
      AvatarState.set(null);
      if (!mounted) return;

      setState(() {
        _linked = false;
        _identityText = '';
        _avatarUrl = null;
        _pd = null;
      });

      // Start a new anonymous session on this device. Existing account data
      // stays on the account; this does not migrate the old anonymous record.
      await _load();
      if (mounted) YekeToast.show('Signed out ⸺ see ya');
    } catch (_) {
      if (mounted) YekeToast.show("Couldn't sign out on this device");
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _deleteAccount() async {
    // Backend account deletion isn't wired yet; keep the action honest.
    YekeToast.show('Account deletion is not available yet.');
  }

  Future<void> _openPersonalData() async {
    final pd = _pd;
    final token = await _identity.token();
    if (pd == null || token == null || !mounted) return;
    final changed = await showPersonalDataOverlay(
      context,
      initial: pd,
      onSave: (next) => _pdClient.save(token, next),
      onRemove: () => _pdClient.remove(token),
    );
    if (changed == true && mounted) {
      final refreshed = await _pdClient.load(token);
      if (mounted) setState(() => _pd = refreshed);
    }
  }

  Future<void> _pickAvatar() async {
    if (_busy) return;

    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      // No photo-library prompt, and no EXIF treasure hunt in the answer.
      requestFullMetadata: false,
    );
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      // Bytes, not File(path): on web the path is a blob: URL, not a file.
      final bytes = await picked.readAsBytes();
      final token = await _identity.token();
      if (token == null) return;

      final url = await _avatar.upload(token: token, bytes: bytes);
      if (!mounted) return;
      if (url == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("couldn't save your photo — try again")),
        );
        return;
      }
      setState(() => _avatarUrl = url);
      AvatarState.set(url);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// No picture yet → straight to the picker (there's nothing to delete).
  /// An existing picture → a sheet, so removing it is a deliberate second tap.
  Future<void> _onAvatarTap() async {
    if (_busy) return;
    if (_avatarUrl == null) {
      await _pickAvatar();
      return;
    }

    final chosenAvatarAct = await showAnchoredDropdown<String>(
      context: context,
      link: _avatarLink,
      anchorKey: _avatarAnchorKey,
      width: 200,
      content: const _AvatarActions(),
    );
    if (!mounted) return;

    switch (chosenAvatarAct) {
      case 'change':
        await _pickAvatar();
      case 'delete':
        await _deleteAvatar();
      case null:
        break;
    }
  }

  Future<void> _deleteAvatar() async {
    if (_busy) return;

    setState(() => _busy = true);
    try {
      final token = await _identity.token();
      if (token == null) return;

      final ok = await _avatar.delete(token);
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("couldn't delete your photo — try again"),
          ),
        );
        return;
      }
      setState(() => _avatarUrl = null);
      AvatarState.set(null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Full-bleed wallpaper behind everything. The key is the index, so tapping
  /// an arrow cross-fades the old image out and the new one in — no slide.
  Widget _wallpaperBackground(bool isDesktop, int index) {
    // Mona Lisa eye: the picture slides to look at the cursor. Crucially the
    // inner Stack must NOT clip — Stack defaults to hardEdge, which trimmed
    // the bleed *before* the translate and exposed the edge. Let the image
    // stay overscanned, move it, then let the outer ClipRect trim it.
    const moveX = 20.0;
    const moveY = 15.0;
    const bleedX = 48.0;
    const bleedY = 36.0;

    return Positioned.fill(
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _tiltCurve,
          builder: (_, image) {
            final tilt = _tiltTween.evaluate(_tiltCurve);
            return Transform.translate(
              offset: Offset(tilt.dx * moveX, tilt.dy * moveY),
              child: image,
            );
          },
          // Built once — tilt frames only rebuild the Transform above.
          child: Stack(
            // Keep the overscan — the outer ClipRect does the trimming.
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -bleedX,
                top: -bleedY,
                right: -bleedX,
                bottom: -bleedY,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: Image.asset(
                    WallpaperService.forPlatform(isDesktop)[index].asset,
                    key: ValueKey(index),
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = _desktop ?? Breakpoints.isDesktop(context);
    final wallpapers = WallpaperService.forPlatform(isDesktop);
    // A web window can cross the 600px cut-off mid-session; never index the
    // other platform's (shorter) list with this platform's saved choice.
    final index = _wallpaperIndex < wallpapers.length ? _wallpaperIndex : 0;

    return Scaffold(
      backgroundColor: YeKe.cement,
      body: Stack(
        children: [
          _wallpaperBackground(isDesktop, index),
          // Two tints above the wallpaper (black26 + a light night wash) with
          // the grain on top of both. The whole layer clears on hold, so the
          // revealed picture gets its contrast back.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _showWallpaper ? 0 : 1,
                duration: _revealDuration,
                curve: Curves.easeInOut,
                child: ColoredBox(
                  color: _scrim,
                  child: ColoredBox(
                    color: YeKe.night.withValues(alpha: 0.4),
                    child: const GrainOverlay(),
                  ),
                ),
              ),
            ),
          ),
          // Hold-only hit layer, below the content so its widgets still win
          // the gesture arena. Empty wallpaper area reaches this detector.
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onHoldDown,
              onPointerMove: _onHoldMove,
              onPointerUp: _onHoldUp,
              onPointerCancel: _onHoldUp,
            ),
          ),
          // ONE fade for the whole subtree: one intermediate buffer, not one
          // per panel. The panels' backdrop filters stop seeing the wallpaper
          // while this buffer exists, so the frost drops out with the fade.
          Positioned.fill(
            child: AnimatedOpacity(
              opacity: _showWallpaper ? 0.2 : 1,
              duration: _revealDuration,
              curve: Curves.easeInOut,
              child: LayoutBuilder(
                builder: (context, viewport) => ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    dragDevices: const {
                      PointerDeviceKind.touch,
                      PointerDeviceKind.mouse,
                      PointerDeviceKind.trackpad,
                      PointerDeviceKind.stylus,
                      PointerDeviceKind.invertedStylus,
                    },
                  ),
                  child: SingleChildScrollView(
                    hitTestBehavior: HitTestBehavior.translucent,
                    // A hold reveals the wallpaper; pointer movement should
                    // tilt it, not drag the profile content underneath.
                    physics: _showWallpaper
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: viewport.maxHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: 50 - _avatarTopOverhang,
                          bottom:
                              kBottomBarHeight +
                              MediaQuery.viewPaddingOf(context).bottom +
                              100,
                        ),
                        child: Center(
                          // The padding goes on the outside so the Stack's origin IS the
                          // card's top-left corner. That way -24 really is -24 from the card.
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isDesktop ? 32 : 16,
                              15,
                              isDesktop ? 32 : 16,
                              30,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          _cardMaxWidth +
                                          _avatarRightOverhang(isDesktop),
                                    ),
                                    child: Stack(
                                      // Default is hardEdge, which would slice the avatar.
                                      clipBehavior: Clip.none,
                                      children: [
                                        // Top and right padding reserve the overhang so the avatar
                                        // and its change button sit proud of the card's top-right corner.
                                        Padding(
                                          padding: EdgeInsets.only(
                                            top: _avatarTopOverhang,
                                            right: _avatarRightOverhang(
                                              isDesktop,
                                            ),
                                          ),
                                          child: Container(
                                            width: double.infinity,
                                            decoration: BoxDecoration(
                                              boxShadow: [
                                                BoxShadow(
                                                  blurRadius: 6,
                                                  offset: Offset(0, 6),
                                                  blurStyle: BlurStyle.inner,
                                                ),
                                              ],
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              color: YeKe.rotom,
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    16,
                                                    22,
                                                    16,
                                                    16,
                                                  ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  // Anon rows always carry their minted name;
                                                  // never show the ANONYMOUS tag on its own.
                                                  if (_linked) ...[
                                                    Text(
                                                      'HANDLE',
                                                      style: _anonTagStyle,
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      '@$_identityText',
                                                      style: _anonNameStyle,
                                                    ),
                                                  ],
                                                  if (!_linked &&
                                                      _identityText
                                                          .isNotEmpty) ...[
                                                    Text(
                                                      'ANONYMOUS',
                                                      style: _anonTagStyle,
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      _identityText,
                                                      style: _anonNameStyle,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),

                                        Positioned(
                                          top: 0,
                                          right: 0,
                                          // Cross-fade with the overlay copy: as the big one
                                          // grows, this one goes, so it reads as one avatar.
                                          child: FadeTransition(
                                            opacity: ReverseAnimation(
                                              _avatarRevealCtl,
                                            ),
                                            child: SizedBox(
                                              width:
                                                  _avatarSize + _changeButtonDx,
                                              height:
                                                  _avatarSize + _changeButtonDy,
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  Positioned(
                                                    top: 0,
                                                    left: 0,
                                                    child: Container(
                                                      decoration:
                                                          const BoxDecoration(
                                                            shape:
                                                                BoxShape.circle,
                                                            boxShadow: [
                                                              BoxShadow(
                                                                color: Colors
                                                                    .black45,
                                                                blurRadius: 6,
                                                                offset:
                                                                    Offset.zero,
                                                                blurStyle:
                                                                    BlurStyle
                                                                        .outer,
                                                              ),
                                                            ],
                                                          ),
                                                      child: CompositedTransformTarget(
                                                        key: _avatarAnchorKey,
                                                        link: _avatarLink,
                                                        child: _Avatar(
                                                          url: _avatarUrl,
                                                          busy: _busy,
                                                          onTap: _onAvatarTap,
                                                          // Wins the gesture arena over the wallpaper's hold-to-reveal
                                                          // Listener below, popping out the full-screen avatar overlay.
                                                          onLongPress:
                                                              _startAvatarReveal,
                                                          onLongPressEnd:
                                                              _endAvatarReveal,
                                                          onLongPressCancel:
                                                              _endAvatarReveal,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  Positioned(
                                                    right: 0,
                                                    bottom: 0,
                                                    child: IconButton.filled(
                                                      onPressed: _busy
                                                          ? null
                                                          : _onAvatarTap,
                                                      iconSize: 12,
                                                      style: IconButton.styleFrom(
                                                        backgroundColor: YeKe
                                                            .abyss
                                                            .withValues(
                                                              alpha: 0.9,
                                                            ),
                                                        foregroundColor:
                                                            YeKe.white,
                                                        fixedSize: const Size(
                                                          _changeButtonSize,
                                                          _changeButtonSize,
                                                        ),
                                                        padding:
                                                            EdgeInsets.zero,
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                        shape:
                                                            const CircleBorder(),
                                                      ),
                                                      icon: const Icon(
                                                        Icons.recycling,
                                                      ),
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
                                ),
                                const SizedBox(height: 30),
                                // Section header row: tight black highlighter label on the
                                // left, badge icon on the right.

                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    Container(
                                      color: Colors.black,
                                      child: Padding(
                                        padding: EdgeInsetsGeometry.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        child: const Text(
                                          'Saved',
                                          style: TextStyle(
                                            fontFamily: 'Chelsea',
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            color: YeKe.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black45,
                                            blurRadius: 6,
                                            offset: Offset.zero,
                                            blurStyle: BlurStyle.outer,
                                          ),
                                        ],
                                      ),
                                      child: Container(
                                        padding: EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          color: Colors.black54,
                                        ),
                                        child: Image.asset(
                                          'assets/images/saved-flag.webp',
                                          width: 25,
                                          height: 25,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: BackdropFilter(
                                    filter: YeKeFilters.blurSm,
                                    // No double-border preset in BoxDecoration — two
                                    // nested lines with a gap is the standard approach.
                                    child: AnimatedContainer(
                                      duration: _borderFade,
                                      curve: Curves.easeIn,
                                      height: 180,
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: _savedBorder,
                                          width: 2,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: AnimatedContainer(
                                        duration: _borderFade,
                                        curve: Curves.easeIn,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.2,
                                          ),
                                          border: Border.all(
                                            color: _savedBorder,
                                            width: 2,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                        child: const Text(
                                          "Nothing saved at the moment",
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                ...[
                                  const SizedBox(height: 30),
                                  // Settings rows use Wrap (spaceBetween) so each label/control
                                  // pair sits on one line when wide and wraps cleanly when narrow.
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: _cardMaxWidth,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 12,
                                            children: [
                                              Container(
                                                color: Colors.black,
                                                child: Padding(
                                                  padding:
                                                      EdgeInsetsGeometry.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  child: const Text(
                                                    'Settings',
                                                    style: TextStyle(
                                                      fontFamily: 'Chelsea',
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: YeKe.white,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                decoration: const BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black45,
                                                      blurRadius: 6,
                                                      offset: Offset.zero,
                                                      blurStyle:
                                                          BlurStyle.outer,
                                                    ),
                                                  ],
                                                ),
                                                child: Container(
                                                  padding: EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                    color: Colors.black54,
                                                  ),
                                                  child: GestureDetector(
                                                    onTap: _spinGear,
                                                    child: RotationTransition(
                                                      turns: _gearTurn,
                                                      child: Image.asset(
                                                        'assets/images/gear.webp',
                                                        width: 22,
                                                        height: 22,
                                                        fit: BoxFit.contain,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),

                                          ValueListenableBuilder<bool?>(
                                            valueListenable:
                                                AccountLinkState.linked,
                                            builder: (_, linked, _) {
                                              if (linked ?? _linked) {
                                                return const SizedBox.shrink();
                                              }
                                              // Not linked: the first thing you can do.
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 14,
                                                ),
                                                child: Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Container(
                                                        color: YeKe.pancham
                                                            .withValues(
                                                              alpha: 0.8,
                                                            ),
                                                        child: Padding(
                                                          padding:
                                                              EdgeInsetsGeometry.symmetric(
                                                                horizontal: 6,
                                                                vertical: 2,
                                                              ),
                                                          child: TextButton(
                                                            onPressed: () {
                                                              showLinkAccountModal(
                                                                context,
                                                                behindBottomBar:
                                                                    true,
                                                              );
                                                            },
                                                            style: TextButton.styleFrom(
                                                              visualDensity:
                                                                  VisualDensity
                                                                      .compact,
                                                              tapTargetSize:
                                                                  MaterialTapTargetSize
                                                                      .shrinkWrap,
                                                              alignment: Alignment
                                                                  .centerLeft,
                                                              minimumSize:
                                                                  Size.zero,
                                                              padding:
                                                                  EdgeInsets
                                                                      .zero,
                                                            ),

                                                            child: Text(
                                                              'Link Account',
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    'Faculty',
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                                color:
                                                                    YeKe.white,
                                                                letterSpacing:
                                                                    1.1,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      ClipPath(
                                                        clipper:
                                                            const _SlantRightClipper(
                                                              8,
                                                            ),
                                                        child: Container(
                                                          color: YeKe.stand
                                                              .withValues(
                                                                alpha: 0.85,
                                                              ),
                                                          child: Padding(
                                                            padding:
                                                                EdgeInsetsGeometry.fromLTRB(
                                                                  6,
                                                                  2,
                                                                  12,
                                                                  2,
                                                                ),
                                                            child: Text(
                                                              'preserve your YeKe data',
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    'Faculty',
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                                color: YeKe.bg1,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),

                                          if (_pd != null && _pd!.hasAny) ...[
                                            const SizedBox(height: 14),
                                            Wrap(
                                              alignment:
                                                  WrapAlignment.spaceBetween,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              spacing: 12,
                                              runSpacing: 8,
                                              children: [
                                                Container(
                                                  color: YeKe.pancham
                                                      .withValues(alpha: 0.7),
                                                  child: const Padding(
                                                    padding:
                                                        EdgeInsetsGeometry.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    child: Text(
                                                      'Personal data',
                                                      style: TextStyle(
                                                        fontFamily: 'Faculty',
                                                        fontSize: 14,
                                                        color: YeKe.white,
                                                        letterSpacing: 1.1,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                GestureDetector(
                                                  onTap: _openPersonalData,
                                                  child: const PersonalDataChip(
                                                    width: 56,
                                                    height: 36,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                          const SizedBox(height: 14),
                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 8,
                                            children: [
                                              Container(
                                                color: YeKe.pancham.withValues(
                                                  alpha: 0.9,
                                                ),
                                                child: const Padding(
                                                  padding:
                                                      EdgeInsetsGeometry.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    'Quick Action',
                                                    style: TextStyle(
                                                      fontFamily: 'Faculty',
                                                      fontSize: 14,
                                                      color: YeKe.white,
                                                      letterSpacing: 1.1,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              HoverTooltip(
                                                title: QuickActionsCopy
                                                    .items[_quickActionIndex]
                                                    .title,
                                                subtitle: QuickActionsCopy
                                                    .items[_quickActionIndex]
                                                    .subtitle,
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  child: BackdropFilter(
                                                    filter: YeKeFilters.blurMd,
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: YeKe.bg1
                                                            .withValues(
                                                              alpha: 0.2,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              40,
                                                            ),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          IconButton(
                                                            onPressed: () =>
                                                                _cycleQuickAction(
                                                                  -1,
                                                                ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            constraints:
                                                                const BoxConstraints(),
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_left,
                                                              color: YeKe.cream,
                                                              size: 28,
                                                            ),
                                                          ),
                                                          AnimatedSwitcher(
                                                            duration:
                                                                const Duration(
                                                                  milliseconds:
                                                                      300,
                                                                ),
                                                            transitionBuilder:
                                                                (
                                                                  child,
                                                                  animation,
                                                                ) => ScaleTransition(
                                                                  scale:
                                                                      animation,
                                                                  child: FadeTransition(
                                                                    opacity:
                                                                        animation,
                                                                    child:
                                                                        child,
                                                                  ),
                                                                ),
                                                            child: Image.asset(
                                                              key: ValueKey(
                                                                _quickActionIndex,
                                                              ),
                                                              QuickActionService
                                                                  .items[_quickActionIndex]
                                                                  .asset,
                                                              width: 42,
                                                              height: 42,
                                                              fit: BoxFit
                                                                  .contain,
                                                            ),
                                                          ),
                                                          IconButton(
                                                            onPressed: () =>
                                                                _cycleQuickAction(
                                                                  1,
                                                                ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            constraints:
                                                                const BoxConstraints(),
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_right,
                                                              color: YeKe.cream,
                                                              size: 28,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 8,
                                            children: [
                                              Container(
                                                color: YeKe.pancham.withValues(
                                                  alpha: 0.9,
                                                ),
                                                child: const Padding(
                                                  padding:
                                                      EdgeInsetsGeometry.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    'Location',
                                                    style: TextStyle(
                                                      fontFamily: 'Faculty',
                                                      fontSize: 14,

                                                      color: YeKe.white,
                                                      letterSpacing: 1.1,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              ListenableBuilder(
                                                listenable: Listenable.merge([
                                                  LocationState.permission,
                                                  LocationState
                                                      .deviceLocationOn,
                                                  LocationState.accuracy,
                                                ]),
                                                builder: (context, _) {
                                                  final permission =
                                                      LocationState
                                                          .permission
                                                          .value;
                                                  final locationShared =
                                                      LocationState
                                                          .deviceLocationOn
                                                          .value;
                                                  final accuracy = LocationState
                                                      .accuracy
                                                      .value;

                                                  return Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      GestureDetector(
                                                        onTap:
                                                            LocationState.isGranted(
                                                                  permission,
                                                                ) &&
                                                                !locationShared
                                                            ? () async {
                                                                try {
                                                                  await Geolocator.openLocationSettings();
                                                                } catch (e) {
                                                                  debugPrint(
                                                                    'openLocationSettings failed: $e',
                                                                  );
                                                                }
                                                              }
                                                            : null,
                                                        child: Container(
                                                          color: YeKe.bg1,
                                                          child: Padding(
                                                            padding:
                                                                EdgeInsetsGeometry.symmetric(
                                                                  horizontal:
                                                                      12,
                                                                  vertical: 2,
                                                                ),
                                                            child: Text(
                                                              _locLabel(
                                                                permission,
                                                                locationShared,
                                                                accuracy,
                                                              ),
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    'Faculty',
                                                                fontSize: 14,
                                                                color:
                                                                    YeKe.white,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Switch(
                                                        value:
                                                            LocationState.isGranted(
                                                              permission,
                                                            ),
                                                        onChanged: _locBusy
                                                            ? null
                                                            : _toggleLocation,
                                                        activeThumbColor:
                                                            YeKe.cream,
                                                        activeTrackColor:
                                                            YeKe.astroboy,
                                                        inactiveThumbColor:
                                                            YeKe.cream,
                                                        inactiveTrackColor:
                                                            YeKe.pancham,
                                                        trackOutlineColor:
                                                            const WidgetStatePropertyAll(
                                                              Colors
                                                                  .transparent,
                                                            ),
                                                        materialTapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                      ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 8,
                                            children: [
                                              Container(
                                                color: YeKe.pancham.withValues(
                                                  alpha: 0.9,
                                                ),
                                                child: const Padding(
                                                  padding:
                                                      EdgeInsetsGeometry.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    'Notifications',
                                                    style: TextStyle(
                                                      fontFamily: 'Faculty',
                                                      fontSize: 14,
                                                      color: YeKe.white,
                                                      letterSpacing: 1.1,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              ListenableBuilder(
                                                listenable:
                                                    NotificationState.status,
                                                builder: (context, _) {
                                                  final s = NotificationState
                                                      .status
                                                      .value;

                                                  return Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        color: YeKe.bg1,
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 12,
                                                                vertical: 2,
                                                              ),
                                                          child: Text(
                                                            _notifLabel(s),
                                                            style:
                                                                const TextStyle(
                                                                  fontFamily:
                                                                      'Faculty',
                                                                  fontSize: 14,
                                                                  color: YeKe
                                                                      .white,
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Switch(
                                                        value:
                                                            NotificationState.isGranted(
                                                              s,
                                                            ),
                                                        onChanged: _notifBusy
                                                            ? null
                                                            : _toggleNotifications,
                                                        activeThumbColor:
                                                            YeKe.cream,
                                                        activeTrackColor:
                                                            YeKe.paint,
                                                        inactiveThumbColor:
                                                            YeKe.cream,
                                                        inactiveTrackColor:
                                                            YeKe.pancham,
                                                        trackOutlineColor:
                                                            const WidgetStatePropertyAll(
                                                              Colors
                                                                  .transparent,
                                                            ),
                                                        materialTapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                      ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 12,
                                            children: [
                                              Container(
                                                color: YeKe.pancham.withValues(
                                                  alpha: 0.9,
                                                ),
                                                child: const Padding(
                                                  padding:
                                                      EdgeInsetsGeometry.fromLTRB(
                                                        3,
                                                        2,
                                                        1,
                                                        2,
                                                      ),
                                                  child: Text(
                                                    'Change wallpaper',
                                                    style: TextStyle(
                                                      fontFamily: 'Faculty',
                                                      fontSize: 14,
                                                      color: YeKe.white,
                                                      letterSpacing: 1.1,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              HoverTooltip(
                                                title: wallpapers[index].name,
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  child: BackdropFilter(
                                                    filter: YeKeFilters.blurMd,
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: YeKe.bg1
                                                            .withValues(
                                                              alpha: 0.2,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              40,
                                                            ),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          IconButton(
                                                            onPressed: () =>
                                                                _cycleWallpaper(
                                                                  -1,
                                                                ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            constraints:
                                                                const BoxConstraints(),
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_left,
                                                              color: YeKe.cream,
                                                              size: 28,
                                                            ),
                                                          ),
                                                          AnimatedSwitcher(
                                                            duration:
                                                                const Duration(
                                                                  milliseconds:
                                                                      300,
                                                                ),
                                                            transitionBuilder:
                                                                (
                                                                  child,
                                                                  animation,
                                                                ) => ScaleTransition(
                                                                  scale:
                                                                      animation,
                                                                  child: FadeTransition(
                                                                    opacity:
                                                                        animation,
                                                                    child:
                                                                        child,
                                                                  ),
                                                                ),
                                                            child: ClipOval(
                                                              key: ValueKey(
                                                                index,
                                                              ),
                                                              child: Image.asset(
                                                                wallpapers[index]
                                                                    .asset,
                                                                width: 30,
                                                                height: 30,
                                                                fit: BoxFit
                                                                    .cover,
                                                              ),
                                                            ),
                                                          ),
                                                          IconButton(
                                                            onPressed: () =>
                                                                _cycleWallpaper(
                                                                  1,
                                                                ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            constraints:
                                                                const BoxConstraints(),
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_right,
                                                              color: YeKe.cream,
                                                              size: 28,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),

                                          Wrap(
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 12,
                                            runSpacing: 8,
                                            children: [
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const SizedBox(height: 8),
                                                  ValueListenableBuilder<bool?>(
                                                    valueListenable:
                                                        AccountLinkState.linked,
                                                    builder: (_, linked, _) {
                                                      final linkedNow =
                                                          linked ?? _linked;

                                                      if (linkedNow) {
                                                        return SizedBox(
                                                          width:
                                                              double.infinity,
                                                          child: Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .max,
                                                            mainAxisAlignment:
                                                                MainAxisAlignment
                                                                    .spaceBetween,
                                                            children: [
                                                              Container(
                                                                color: YeKe
                                                                    .pancham
                                                                    .withValues(
                                                                      alpha:
                                                                          0.9,
                                                                    ),
                                                                child: Padding(
                                                                  padding:
                                                                      EdgeInsetsGeometry.symmetric(
                                                                        horizontal:
                                                                            6,
                                                                        vertical:
                                                                            2,
                                                                      ),
                                                                  child: TextButton(
                                                                    onPressed:
                                                                        () {},
                                                                    style: TextButton.styleFrom(
                                                                      visualDensity:
                                                                          VisualDensity
                                                                              .compact,
                                                                      tapTargetSize:
                                                                          MaterialTapTargetSize
                                                                              .shrinkWrap,
                                                                      alignment:
                                                                          Alignment
                                                                              .centerLeft,
                                                                      minimumSize:
                                                                          Size.zero,
                                                                      padding:
                                                                          EdgeInsets
                                                                              .zero,
                                                                    ),
                                                                    child: Text(
                                                                      'Linked',
                                                                      style: TextStyle(
                                                                        fontFamily:
                                                                            'Faculty',
                                                                        fontSize:
                                                                            14,
                                                                        fontWeight:
                                                                            FontWeight.w800,
                                                                        color: YeKe
                                                                            .white,
                                                                        letterSpacing:
                                                                            1.1,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              Transform.rotate(
                                                                angle:
                                                                    0.7853981633974483,
                                                                child: Container(
                                                                  width: 20,
                                                                  height: 20,
                                                                  decoration: BoxDecoration(
                                                                    color: YeKe
                                                                        .astroboy,
                                                                    borderRadius:
                                                                        BorderRadius.circular(
                                                                          3,
                                                                        ),
                                                                  ),
                                                                  child: Transform.rotate(
                                                                    angle:
                                                                        -0.7853981633974483,
                                                                    child: const Icon(
                                                                      Icons
                                                                          .check,
                                                                      color: YeKe
                                                                          .bg1,
                                                                      size: 14,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        );
                                                      } else {
                                                        return Column(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            const SizedBox(
                                                              height: 12,
                                                            ),

                                                            // Sign-in flow.
                                                            Container(
                                                              color: YeKe.bg1
                                                                  .withValues(
                                                                    alpha: 0.8,
                                                                  ),
                                                              child: Padding(
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          6,
                                                                      vertical:
                                                                          2,
                                                                    ),
                                                                child: TextButton(
                                                                  onPressed: () {
                                                                    showSignInModal(
                                                                      context,
                                                                      behindBottomBar:
                                                                          true,
                                                                      onSignedIn:
                                                                          _load,
                                                                    );
                                                                  },
                                                                  style: TextButton.styleFrom(
                                                                    visualDensity:
                                                                        VisualDensity
                                                                            .compact,
                                                                    tapTargetSize:
                                                                        MaterialTapTargetSize
                                                                            .shrinkWrap,
                                                                    alignment:
                                                                        Alignment
                                                                            .centerLeft,
                                                                    minimumSize:
                                                                        Size.zero,
                                                                    padding:
                                                                        EdgeInsets
                                                                            .zero,
                                                                  ),
                                                                  child: Text(
                                                                    'Sign In',
                                                                    style: TextStyle(
                                                                      fontFamily:
                                                                          'Faculty',
                                                                      fontSize:
                                                                          14,
                                                                      color: YeKe
                                                                          .white,
                                                                      letterSpacing:
                                                                          1.1,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        );
                                                      }
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          ValueListenableBuilder<bool?>(
                                            valueListenable:
                                                AccountLinkState.linked,
                                            builder: (_, linked, _) {
                                              if (!(linked ?? _linked)) {
                                                return const SizedBox.shrink();
                                              }
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 20,
                                                ),
                                                child: Align(
                                                  alignment:
                                                      AlignmentDirectional
                                                          .centerStart,
                                                  child: Container(
                                                    color: YeKe.pancham
                                                        .withValues(alpha: 0.7),
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                      child: TextButton(
                                                        onPressed: _signingOut
                                                            ? null
                                                            : () => showSignOutModal(
                                                                context,
                                                                behindBottomBar:
                                                                    true,
                                                                onConfirm:
                                                                    _signOut,
                                                              ),
                                                        style: TextButton.styleFrom(
                                                          foregroundColor:
                                                              YeKe.white,
                                                          disabledForegroundColor:
                                                              YeKe.sub,
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          tapTargetSize:
                                                              MaterialTapTargetSize
                                                                  .shrinkWrap,
                                                          alignment: Alignment
                                                              .centerLeft,
                                                          minimumSize:
                                                              Size.zero,
                                                          padding:
                                                              EdgeInsets.zero,
                                                        ),
                                                        child: _signingOut
                                                            ? Row(
                                                                mainAxisSize:
                                                                    MainAxisSize
                                                                        .min,
                                                                children: [
                                                                  const SizedBox(
                                                                    width: 12,
                                                                    height: 12,
                                                                    child: CircularProgressIndicator(
                                                                      strokeWidth:
                                                                          1.8,
                                                                      color: YeKe
                                                                          .cream,
                                                                    ),
                                                                  ),
                                                                  const SizedBox(
                                                                    width: 6,
                                                                  ),
                                                                  const Text(
                                                                    'Signing out…',
                                                                    style: TextStyle(
                                                                      fontFamily:
                                                                          'Faculty',
                                                                      fontSize:
                                                                          14,
                                                                    ),
                                                                  ),
                                                                ],
                                                              )
                                                            : const Text(
                                                                'Sign out',
                                                                style: TextStyle(
                                                                  fontFamily:
                                                                      'Faculty',
                                                                  fontSize: 14,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  letterSpacing:
                                                                      1.1,
                                                                ),
                                                              ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                          ValueListenableBuilder<bool?>(
                                            valueListenable:
                                                AccountLinkState.linked,
                                            builder: (_, linked, _) {
                                              if (!(linked ?? _linked)) {
                                                return const SizedBox.shrink();
                                              }
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 20,
                                                ),
                                                child: Align(
                                                  alignment:
                                                      AlignmentDirectional
                                                          .centerStart,
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Container(
                                                        color: YeKe.pancham
                                                            .withValues(
                                                              alpha: 0.7,
                                                            ),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 2,
                                                              ),
                                                          child: TextButton(
                                                            onPressed: () =>
                                                                showDeleteAccountModal(
                                                                  context,
                                                                  onConfirm:
                                                                      _deleteAccount,
                                                                ),
                                                            style: TextButton.styleFrom(
                                                              foregroundColor:
                                                                  YeKe.white,
                                                              visualDensity:
                                                                  VisualDensity
                                                                      .compact,
                                                              tapTargetSize:
                                                                  MaterialTapTargetSize
                                                                      .shrinkWrap,
                                                              alignment: Alignment
                                                                  .centerLeft,
                                                              minimumSize:
                                                                  Size.zero,
                                                              padding:
                                                                  EdgeInsets
                                                                      .zero,
                                                            ),
                                                            child: const Text(
                                                              'Delete Account',
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    'Faculty',
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                                letterSpacing:
                                                                    1.1,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      Container(
                                                        color: YeKe.red
                                                            .withValues(
                                                              alpha: 0.85,
                                                            ),
                                                        child: const Padding(
                                                          padding:
                                                              EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 2,
                                                              ),
                                                          child: Text(
                                                            'clean your YeKe footprint',
                                                            style: TextStyle(
                                                              fontFamily:
                                                                  'Faculty',
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              color: YeKe.white,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlantRightClipper extends CustomClipper<Path> {
  const _SlantRightClipper(this.slant);
  final double slant;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width - slant, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(covariant _SlantRightClipper old) => old.slant != slant;
}

/// The empty state is the flower circle, not "nothing": the first-timer still
/// sees a thing to tap. A tap opens the picker when empty, or the anchored
/// dropdown when there's a picture to change or remove.
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.url,
    required this.busy,
    required this.onTap,
    this.onLongPress,
    this.onLongPressEnd,
    this.onLongPressCancel,
  });

  final String? url;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onLongPressEnd;
  final VoidCallback? onLongPressCancel;

  static const double _size = 64;

  @override
  Widget build(BuildContext context) {
    // Default flower avatar shown when no photo is set or while one is decoding.
    final placeholder = CircleAvatar(
      radius: _size / 2,
      backgroundColor: YeKe.cream,
      child: Image.asset('assets/images/flower.webp', width: 45, height: 45),
    );

    return MouseRegion(
      cursor: busy ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onTap,
        onLongPress: busy ? null : onLongPress,
        onLongPressEnd: busy ? null : (_) => onLongPressEnd?.call(),
        onLongPressCancel: busy ? null : onLongPressCancel,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (url == null)
              placeholder
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: ClipOval(
                  child: Image.network(
                    url!,
                    width: _size,
                    height: _size,
                    fit: BoxFit.cover,
                    // The server's avatar is already 256 px; decode at 2x the
                    // circle so it stays sharp without holding a full-size frame.
                    cacheWidth: (_size * 2).round(),
                    // Never render a blank hole while the bytes are in flight (or
                    // a dead URL is hanging). Same circle as the empty state.
                    frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) return child;
                      return placeholder;
                    },
                    errorBuilder: (_, _, _) => placeholder,
                  ),
                ),
              ),
            if (busy)
              const SizedBox(
                width: _size,
                height: _size,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: YeKe.white,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The two things you can do to a picture that's already there. Hard-edged
/// blocks, centred labels: change in protest amber, delete in white with a
/// red border and red text. The pop just returns which one was picked.
class _AvatarActions extends StatelessWidget {
  const _AvatarActions();

  static const _optionStyle = TextStyle(
    fontFamily: 'Chelsea',
    fontSize: 13,
    color: Color(0xFF000000),
    fontWeight: FontWeight.w800,
    letterSpacing: 0.7,
  );

  static const _deleteStyle = TextStyle(
    fontFamily: 'Chelsea',
    fontSize: 13,
    color: YeKe.dusky,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.7,
  );

  Widget _action(
    BuildContext context, {
    required String label,
    required TextStyle style,
    required Color fill,
    BoxDecoration? decoration,
    required String result,
  }) {
    return Material(
      color: fill,
      // Clip the fill and the ink to the same radius as the border, or the
      // square Material shows through the rounded Container's corners.
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => Navigator.pop(context, result),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.center,
          decoration: decoration,
          child: Text(label, style: style),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _action(
              context,
              label: 'Change Avatar',
              style: _optionStyle,
              fill: YeKe.stand,
              result: 'change',
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
            ),
            const SizedBox(height: 8),
            _action(
              context,
              label: 'Remove',
              style: _deleteStyle,
              fill: YeKe.white.withValues(alpha: 0.9),
              decoration: BoxDecoration(
                border: Border.fromBorderSide(
                  BorderSide(color: YeKe.rotom, width: 2),
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              result: 'delete',
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen viewer: a black scrim fades in while the avatar's rect grows
/// from where it sits on the card to a centred, padded square. IgnorePointer
/// keeps the long-press gesture with the original avatar underneath.
class _AvatarRevealLayer extends StatelessWidget {
  const _AvatarRevealLayer({
    required this.animation,
    required this.source,
    required this.url,
  });

  final Animation<double> animation;
  final Rect source;
  final String url;

  @override
  Widget build(BuildContext context) {
    // AnimatedBuilder is what re-reads the controller each tick — without it
    // this layer builds once at t=0 and the avatar never appears to grow.
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final screen = MediaQuery.sizeOf(context);
        final side = (screen.width - 48).clamp(0.0, screen.height * 0.8);
        final target = Rect.fromCenter(
          center: Offset(screen.width / 2, screen.height / 2),
          width: side,
          height: side,
        );
        final t = Curves.easeIn.transform(animation.value);
        final rect = Rect.lerp(source, target, t)!;

        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              FadeTransition(
                opacity: animation,
                child: BackdropFilter(
                  filter: YeKeFilters.blurMd,
                  child: ColoredBox(color: Colors.black.withValues(alpha: 0.7)),
                ),
              ),
              Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: ClipOval(
                  child: Image.network(
                    url,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
