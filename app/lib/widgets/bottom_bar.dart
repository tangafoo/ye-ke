import 'dart:math' as math;

import 'package:byakugan/services/quick_actions_service.dart';
import 'package:flutter/material.dart';
import '../theme/ye_ke.dart';
import 'avatar_badge.dart';

class MenuItem {
  final String label;
  final String icon;
  const MenuItem(this.label, this.icon);
}

const _menuItems = <MenuItem>[
  MenuItem('Chat', 'assets/images/chat-icon.webp'),
  MenuItem('Map', 'assets/images/map-icon.webp'),
  MenuItem('Profile', 'assets/images/user-icon.webp'),
];

const kBottomBarHeight = 64.0;
const _livestreamBtnHeight = 80.0;

class BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;

  const BottomBar({super.key, required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    // The outer box carries the bar colour into the home-indicator inset, so
    // the labels sit above the gesture area with no gap underneath.
    return Container(
      color: YeKe.abyss,
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Container(
        height: kBottomBarHeight,
        decoration: const BoxDecoration(
          color: YeKe.bg1,
          border: Border(top: BorderSide(color: YeKe.rotom, width: 4)),
        ),
        child: Row(
          children: [
            for (var i = 0; i < _menuItems.length + 1; i++)
              Expanded(
                child: i == 0
                    ? Container(color: YeKe.glass)
                    : _MenuSlot(
                        item: _menuItems[i - 1],
                        selected: index == i - 1,
                        onTap: () => onSelect(i - 1),
                        // Expanded hands down a tight width; Center relaxes it
                        // so the badge keeps its square 44x44 box (a circle).
                        badge: _menuItems[i - 1].label == 'Profile'
                            ? const Center(child: AvatarBadge())
                            : null,
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MenuSlot extends StatelessWidget {
  final MenuItem item;
  final bool selected;
  final VoidCallback onTap;
  final Widget? badge;

  const _MenuSlot({
    required this.item,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? YeKe.leather : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (item.icon.isNotEmpty)
              // Expanded is tight in height: it squeezed the 44px square into
              // an oval. loose lets the badge keep its own dimensions.
              Flexible(
                fit: FlexFit.loose,
                // The badge carries its own size; padding here ate the height
                // and clamped the 44px square into a 44x30 oval.
                // Same fixed square as the avatar badge; the plain icons
                // stay unclipped, they just get the same reliable sizing.
                child:
                    badge ??
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Image.asset(item.icon, fit: BoxFit.contain),
                    ),
              ),
            const SizedBox(height: 2),
            Text(
              item.label,
              style: TextStyle(
                color: selected ? YeKe.text : YeKe.sub,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CameraButton extends StatefulWidget {
  final VoidCallback onTap;
  const CameraButton({super.key, required this.onTap});

  @override
  State<CameraButton> createState() => _CameraButtonState();
}

class _CameraButtonState extends State<CameraButton>
    with SingleTickerProviderStateMixin {
  // 2.5 s level → lift → hold → gravity drop → 10 s level, then repeat.
  static const _breakBeforeMs = 4000;
  static const _liftMs = 300;
  static const _holdMs = 600;
  static const _fallMs = 900;
  static const _activeMs = _liftMs + _holdMs + _fallMs;
  static const _breakAfterMs = 10000;
  static const _cycle = Duration(
    milliseconds: _breakBeforeMs + _activeMs + _breakAfterMs,
  );
  static const _tilt = -0.128;
  late final AnimationController _nod = AnimationController(
    vsync: this,
    duration: _cycle,
  )..repeat();

  @override
  void dispose() {
    _nod.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: YeKe.rotom,
      shape: const CircleBorder(),
      elevation: 6,
      shadowColor: Color(0x73000000),
      child: InkWell(
        onTap: widget.onTap,
        customBorder: const CircleBorder(),
        child: Container(
          height: _livestreamBtnHeight,
          width: _livestreamBtnHeight,
          padding: const EdgeInsets.all(6),
          alignment: Alignment.center,
          // Animate the slot, not the asset — swapping the image later keeps
          // the motion. Pivot is bottom-left so that corner never moves: the
          // camera is aslant, gravity drops the right side level, tiny bump.
          child: AnimatedBuilder(
            animation: _nod,
            builder: (_, camera) {
              final ms = _nod.value * _cycle.inMilliseconds;
              // Starts at zero — the same as the untransformed button — so
              // there is no jump when the controller begins or loops.
              var angle = 0.0;
              final active = ms - _breakBeforeMs;
              if (active >= 0 && active < _activeMs) {
                if (active < _liftMs) {
                  // Lift into the aslant pose from where it already sits.
                  angle = _tilt * Curves.easeOut.transform(active / _liftMs);
                } else if (active < _liftMs + _holdMs) {
                  // Hold at the taller pose for 0.6 s before gravity wins.
                  angle = _tilt;
                } else {
                  final f = (active - _liftMs - _holdMs) / _fallMs;
                  angle = _tilt * (1 - Curves.easeIn.transform(f));
                  if (f > 0.75) {
                    // Small settle after the right side hits level ground.
                    final b = (f - 0.75) / 0.25;
                    angle += 0.022 * math.sin(b * math.pi) * (1 - b);
                  }
                }
              }
              return Transform(
                alignment: Alignment.bottomLeft,
                transform: Matrix4.rotationZ(angle),
                child: camera,
              );
            },
            child: ValueListenableBuilder<int>(
              valueListenable: QuickActionService.index,
              builder: (_, index, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: animation,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Image.asset(
                  QuickActionService.items[index].asset,
                  key: ValueKey(index),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CameraBtnLocation extends FloatingActionButtonLocation {
  const CameraBtnLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final base = FloatingActionButtonLocation.startDocked.getOffset(
      scaffoldGeometry,
    );
    return base + const Offset(0, 12);
  }
}
