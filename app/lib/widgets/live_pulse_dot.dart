import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

/// A small live-indicator dot: solid core plus a 1 s ping ring that repeats
/// every 5 s — the Tailwind `animate-ping` cadence, same Interval pattern as
/// MapScreen's range pulse. Used by the Chat screen's ruling-body row and the
/// grievance report's reporting-to line.
class LivePulseDot extends StatefulWidget {
  const LivePulseDot({super.key, this.size = 8, this.color = YeKe.oddish});

  final double size;
  final Color color;

  @override
  State<LivePulseDot> createState() => _LivePulseDotState();
}

class _LivePulseDotState extends State<LivePulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  )..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: controller,
            builder: (_, __) {
              // 1 s ping, 4 s rest — only the dot repaints each frame.
              final t = const Interval(
                0,
                1000 / 5000,
                curve: Curves.easeOut,
              ).transform(controller.value);
              if (t == 0 || t == 1) return const SizedBox.shrink();
              return Transform.scale(
                scale: 1 + t * 1.8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: 0.75 * (1 - t)),
                  ),
                  child: SizedBox(width: s, height: s),
                ),
              );
            },
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color,
            ),
            child: SizedBox(width: s, height: s),
          ),
        ],
      ),
    );
  }
}
