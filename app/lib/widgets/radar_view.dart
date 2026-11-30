import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

class RadarView extends StatefulWidget {
  const RadarView({
    super.key,
    this.gridColor = YeKe.paint,
    this.sweepColor = YeKe.road,
    this.dotColor = YeKe.glow,
    this.dotRadius = 8,
    this.rangeStep = 0,
  });

  final Color gridColor;
  final Color sweepColor;
  final Color dotColor;
  final double dotRadius;
  final int rangeStep;

  @override
  State<RadarView> createState() => _RadarViewState();
}

class _RadarViewState extends State<RadarView> with TickerProviderStateMixin {
  late final _rings = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  double _fromExtraRings = 0;
  double _toExtraRings = 0;

  @override
  void initState() {
    super.initState();
    _toExtraRings = (widget.rangeStep ~/ 2).toDouble();
    _fromExtraRings = _toExtraRings;
  }

  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 11),
  )..repeat();

  @override
  void didUpdateWidget(covariant RadarView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final target = (widget.rangeStep ~/ 2).toDouble();
    if (target == _toExtraRings) return;

    final current =
        _fromExtraRings +
        (_toExtraRings - _fromExtraRings) *
            Curves.easeOutCubic.transform(_rings.value);

    _fromExtraRings = current;
    _toExtraRings = target;
    _rings.forward(from: 0);
  }

  @override
  void dispose() {
    _sweep.dispose();
    _rings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: RadarPainter(
                gridColor: widget.gridColor,
                dotColor: widget.dotColor,
                dotRadius: widget.dotRadius,
                fromExtraRings: _fromExtraRings,
                toExtraRings: _toExtraRings,
                ringAnimation: _rings,
              ),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              painter: SweepPainter(_sweep, color: widget.sweepColor),
            ),
          ),
        ],
      ),
    );
  }
}

class RadarPainter extends CustomPainter {
  RadarPainter({
    required this.gridColor,
    required this.dotColor,
    this.dotRadius = 8,
    required this.fromExtraRings,
    required this.toExtraRings,
    required Animation<double> ringAnimation,
  }) : ringAnimation = ringAnimation,
       super(repaint: ringAnimation);

  static const _ringLayouts = <int, List<double>>{
    3: [1 / 3, 2 / 3, 1],
    4: [0.18, 0.42, 0.72, 1],
    5: [0.12, 0.30, 0.52, 0.76, 1],
  };

  final Color gridColor;
  final Color dotColor;
  final double dotRadius;
  final double fromExtraRings;
  final double toExtraRings;
  final Animation<double> ringAnimation;

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  static List<double> _ringRadii({
    required double extra,
    required double outer,
    required double dot,
  }) {
    final e = extra.clamp(0.0, 2.0).toDouble();
    final full = e.floor();
    final growth = e - full;

    if (full >= 2 || growth == 0) {
      return _ringLayouts[3 + full]!
          .map((fraction) => outer * fraction)
          .toList();
    }

    final from = _ringLayouts[3 + full]!;
    final to = _ringLayouts[4 + full]!;
    final dotFraction = outer > 0
        ? (dot / outer).clamp(0.0, 1.0).toDouble()
        : 0.0;

    return [
      for (var i = 0; i < to.length; i++)
        outer *
            (i == 0
                ? _mix(dotFraction, to[0], growth)
                : _mix(from[i - 1], to[i], growth)),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - 8;

    final line = Paint()
      ..color = gridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final t = Curves.easeOutCubic.transform(ringAnimation.value);
    final extra = _mix(fromExtraRings, toExtraRings, t);

    for (final ringRadius in _ringRadii(
      extra: extra,
      outer: radius,
      dot: dotRadius,
    )) {
      canvas.drawCircle(center, ringRadius, line);
    }

    canvas.drawLine(
      center + const Offset(0, -1) * radius,
      center + const Offset(0, 1) * radius,
      line,
    );
    canvas.drawLine(
      center + const Offset(-1, 0) * radius,
      center + const Offset(1, 0) * radius,
      line,
    );

    canvas.drawCircle(center, dotRadius, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(covariant RadarPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor ||
      oldDelegate.dotColor != dotColor ||
      oldDelegate.dotRadius != dotRadius ||
      oldDelegate.fromExtraRings != fromExtraRings ||
      oldDelegate.toExtraRings != toExtraRings ||
      oldDelegate.ringAnimation != ringAnimation;
}

class SweepPainter extends CustomPainter {
  SweepPainter(this.sweep, {required this.color}) : super(repaint: sweep);

  final Animation<double> sweep;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - 8;
    final angle = sweep.value * 2 * pi - pi / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final tail = Paint()
      ..shader = SweepGradient(
        colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.45)],
        stops: const [0.75, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);

    canvas.drawCircle(center, radius, tail);

    canvas.drawLine(
      center,
      center + Offset(cos(angle), sin(angle)) * radius,
      Paint()
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant SweepPainter oldDelegate) =>
      oldDelegate.sweep != sweep || oldDelegate.color != color;
}
