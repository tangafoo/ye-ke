import 'package:byakugan/screens/live_screen.dart';
import 'package:byakugan/services/geo.dart';
import 'package:byakugan/widgets/ping_picker_modal.dart';

import 'screens/chat_screen.dart';
import 'screens/location_primer_screen.dart';
import 'screens/map_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/notification_primer_screen.dart';
import 'screens/yeke_primer_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';

import 'services/account_link_state.dart';
import 'services/identity_service.dart';
import 'services/wallpaper_service.dart';
import 'services/yeke_overlay.dart';
import 'services/yeke_toast.dart';
import 'theme/filters.dart';
import 'widgets/bottom_bar.dart';
import 'widgets/bottom_toast.dart';

import 'theme/ye_ke.dart';

void main() {
  runApp(const YekeApp());
}

class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

enum _Stage { deciding, primers, ready }

class _StartupGateState extends State<StartupGate> {
  _Stage _stage = _Stage.deciding;

  var _pages = <Widget Function(VoidCallback)>[];

  static const _kOnboardingDone = 'onboarding_done';

  @override
  void initState() {
    super.initState();
    IdentityService().ensureRegistered();
    _decide();
  }

  Future<bool> _locationGranted() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _notificationsGranted() async {
    try {
      final s = await Permission.notification.status;
      return s.isGranted || s.isProvisional || s.isLimited;
    } catch (_) {
      return false;
    }
  }

  Future<void> _decide() async {
    final prefs = await SharedPreferences.getInstance();
    // Warm the singletons before any screen builds — screens read them sync.
    WallpaperService.init(prefs);
    AccountLinkState.warm(prefs);

    if (prefs.getBool(_kOnboardingDone) ?? false) {
      if (!mounted) return;
      setState(() => _stage = _Stage.ready);
      return;
    }

    final locationGranted = await _locationGranted();
    final notificationsGranted = await _notificationsGranted();

    if (!mounted) return;
    setState(() {
      _pages = [
        (next) => LocationPrimerScreen(
          onFinished: next,
          permissionGiven: locationGranted,
        ),
        (next) => NotificationPrimerScreen(
          onFinished: next,
          permissionGiven: notificationsGranted,
        ),
        (next) => YekePrimerScreen(onFinished: next),
      ];
      _stage = _Stage.primers;
    });
  }

  Future<void> _finishFlow() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setBool(_kOnboardingDone, true);

    if (!mounted) return;
    setState(() => _stage = _Stage.ready);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _Stage.deciding => const ColoredBox(color: YeKe.night),
      _Stage.primers => PrimerFlow(
        pageBuilders: _pages,
        onCompletePrimers: _finishFlow,
      ),
      _Stage.ready => const AppShell(),
    };
  }
}

class PrimerFlow extends StatefulWidget {
  final List<Widget Function(VoidCallback next)> pageBuilders;
  final VoidCallback onCompletePrimers;

  const PrimerFlow({
    super.key,
    required this.pageBuilders,
    required this.onCompletePrimers,
  });

  @override
  State<PrimerFlow> createState() => _PrimerFlowState();
}

class _PrimerFlowState extends State<PrimerFlow> {
  static const _wideBreakpoint = 840.0;
  final _controller = PageController();
  var _page = 0;

  void _prev() {
    if (_page == 0) return;

    _controller.previousPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutQuart,
    );
  }

  void _next() {
    if (_page >= widget.pageBuilders.length - 1) {
      widget.onCompletePrimers();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutQuart,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desktop =
        MediaQuery.sizeOf(context).width - 48 >=
        _wideBreakpoint; // 48 = padding on both 24px sides
    final isFirst = _page == 0;
    final isLast = _page == widget.pageBuilders.length - 1;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          includeRepeats: false,
        ): _prev,
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          includeRepeats: false,
        ): () {
          if (!isLast) _next();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(
            children: [
              PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  for (var i = 0; i < widget.pageBuilders.length; i++)
                    widget.pageBuilders[i](() {
                      if (i == _page) _next();
                    }),
                ],
              ),

              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: YeKe.cement.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: Text(
                            '${_page + 1}/${widget.pageBuilders.length}',
                            key: ValueKey(_page),
                            style: const TextStyle(
                              color: YeKe.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              Positioned(
                left: 0,
                right: 0,
                bottom: 18,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.pageBuilders.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 8,
                        width: i == _page ? 22 : 8,
                        decoration: BoxDecoration(
                          color: i == _page ? YeKe.stand : YeKe.cement,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),

              if (desktop) ...[
                Positioned(
                  left: 24,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _PageArrow(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Previous',
                      visible: !isFirst,
                      onPressed: _prev,
                    ),
                  ),
                ),
                Positioned(
                  right: 24,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _PageArrow(
                      icon: Icons.arrow_forward_rounded,
                      tooltip: 'Next',
                      visible: !isLast,
                      onPressed: _next,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PageArrow extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool visible;
  final VoidCallback onPressed;

  const _PageArrow({
    required this.icon,
    required this.tooltip,
    required this.visible,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IconButton.filled(
          onPressed: visible ? onPressed : null,
          tooltip: tooltip,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            backgroundColor: YeKe.cement.withValues(alpha: 0.3),
            foregroundColor: YeKe.text,
          ),
        ),
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  var _tabIndex = 0;
  var _prevIndex = 0;
  var _forward = true;
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _goTab(int i) {
    if (i == _tabIndex) return;
    setState(() {
      _prevIndex = _tabIndex;
      _forward = i > _tabIndex;
      _tabIndex = i;
    });
    _slide.forward(from: 0);
  }

  /// One-screen slide: the incoming tab enters from the right (forward) or
  /// left (back), the outgoing exits the opposite way — never traversing
  /// intermediate tabs. Non-participating tabs stay mounted but offstage.
  Widget _tabLayer(int i, Widget child) {
    final active = i == _tabIndex;
    final sliding = i == _prevIndex && _slide.isAnimating;
    if (!active && !sliding) return Offstage(offstage: true, child: child);
    final Offset begin;
    final Offset end;
    if (active) {
      begin = _forward ? const Offset(1, 0) : const Offset(-1, 0);
      end = Offset.zero;
    } else {
      begin = Offset.zero;
      end = _forward ? const Offset(-1, 0) : const Offset(1, 0);
    }
    return SlideTransition(
      position: Tween<Offset>(
        begin: begin,
        end: end,
      ).animate(CurvedAnimation(parent: _slide, curve: Curves.easeOutCirc)),
      child: child,
    );
  }

  final _mapKey = GlobalKey<MapScreenState>();

  void _onQuickActionHold(int index) {
    if (index == 0) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const LiveScreen()));
      return;
    }
    // _tabIndex being 1 will (as a state) kinda select the 'Map' screen so no MaterialPageRoute needed - we go by index listeners !
    _goTab(1);
    final area = _areaOfCurrentFix();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _mapKey.currentState?.centerOnMe();
      await Future<void>.delayed(const Duration(milliseconds: 300));

      if (!mounted) return;
      showPingPicker(
        context,
        area: area,
        onPick: (option) => _mapKey.currentState?.publishPing(option.kind),
      );
    });
  }

  Future<String?> _areaOfCurrentFix() async {
    try {
      final pos =
          await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition();
      return await MyGeo.areaName(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Stack(
            children: [
              _tabLayer(0, ChatScreen(onOpenProfile: () => _goTab(2))),
              _tabLayer(1, MapScreen(key: _mapKey)),
              _tabLayer(2, const ProfileScreen()),
            ],
          ),
          // Shell-body overlay: above screens, below the bottom bar / FAB.
          const Positioned.fill(child: _ShellOverlay()),
          // Positioned(
          //   top: 0,
          //   right: 0,
          //   child: SafeArea(
          //     child: Padding(
          //       padding: const EdgeInsets.only(top: 12, right: 12),
          //       child: Image.asset(
          //         'assets/images/activity-icon.webp',
          //         height: 42,
          //       ),
          //     ),
          //   ),
          // ),
        ],
      ),
      floatingActionButton: QuickButton(onHold: _onQuickActionHold),
      floatingActionButtonLocation: const CameraBtnLocation(),
      bottomNavigationBar: BottomBar(
        index: _tabIndex,
        onSelect: (i) {
          if (i == _tabIndex && i == 1) {
            _mapKey.currentState?.toggleRadar();
          } else {
            _goTab(i);
          }
        },
      ),
    );
  }
}

class YekeApp extends StatelessWidget {
  const YekeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ye Ke',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: YeKe.rotom,
            foregroundColor: YeKe.white,
            disabledBackgroundColor: YeKe.road.withValues(alpha: 0.5),
            disabledForegroundColor: YeKe.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              letterSpacing: 1.1,
              fontFamily: 'Chelsea',
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        scaffoldBackgroundColor: YeKe.white,
        fontFamily: 'Chelsea',
        useMaterial3: true,
        tooltipTheme: TooltipThemeData(
          verticalOffset: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(
            color: YeKe.text,
            fontSize: 12,
            fontFamily: 'Chelsea',
          ),
        ),
      ),
      builder: (context, child) => Stack(
        children: [
          Positioned.fill(child: child ?? const SizedBox.shrink()),
          // One global toast, above every route and the shell bottom bar.
          ValueListenableBuilder<ToastMsg>(
            valueListenable: YekeToast.state,
            builder: (_, m, __) => BottomToast(
              visible: m.visible,
              message: m.message,
              epoch: m.epoch,
              actionLabel: m.actionLabel,
              onAction: () {
                YekeToast.dismiss();
                m.onAction?.call();
              },
              onDismiss: YekeToast.dismiss,
            ),
          ),
        ],
      ),
      home: const StartupGate(),
    );
  }
}

/// Renders [YekeOverlay.content] as a scrim + centered card inside the shell
/// body (below the bottom bar). Fades in/out; tap the scrim to dismiss.
class _ShellOverlay extends StatelessWidget {
  const _ShellOverlay();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Widget?>(
      valueListenable: YekeOverlay.content,
      builder: (_, w, __) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: w == null
            ? const SizedBox.shrink()
            : Stack(
                key: const ValueKey('shell-overlay'),
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: YekeOverlay.dismiss,
                      child: BackdropFilter(
                        filter: YeKeFilters.blurSm,
                        child: Container(color: Colors.black45),
                      ),
                    ),
                  ),
                  Center(child: w),
                ],
              ),
      ),
    );
  }
}
