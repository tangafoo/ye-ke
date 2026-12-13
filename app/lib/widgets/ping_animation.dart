import 'package:flutter/material.dart';

class PingAnimation extends StatefulWidget {
  const PingAnimation({super.key, required this.frames, this.size = 96});

  final List<String> frames;
  final double size;

  @override
  State<PingAnimation> createState() => _PingAnimationState();
}

class _PingAnimationState extends State<PingAnimation>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.frames.isEmpty) return SizedBox.shrink();

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: controller,
        builder: (_, _) {
          final i =
              (controller.value * widget.frames.length).floor() %
              widget.frames.length;

          return Image.asset(
            widget.frames[i],
            fit: BoxFit.contain,
            gaplessPlayback: true,
            cacheWidth: 210,
          );
        },
      ),
    );
  }
}

class PingFrame extends StatelessWidget {
  const PingFrame({
    super.key,
    required this.frames,
    required this.index,
    this.size = 40,
  });

  final List<String> frames;
  final int index;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (frames.isEmpty) return SizedBox.shrink();

    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        frames[index % frames.length],
        fit: BoxFit.contain,
        gaplessPlayback: true,
        cacheWidth: (size * 2).round(),
      ),
    );
  }
}
