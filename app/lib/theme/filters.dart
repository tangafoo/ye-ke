import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// Filter recipes shared by the UI. Blur softens; grain textures — they are
/// not interchangeable. Church-glass frost is tint + fine speckle, not blur.
class YeKeFilters {
  YeKeFilters._();

  /// Tailwind backdrop-blur-md. Used by the frosted panels on the profile.
  static final ImageFilter blurMd = ImageFilter.blur(sigmaX: 12, sigmaY: 12);
  static final ImageFilter blurSm = ImageFilter.blur(sigmaX: 6, sigmaY: 6);
}

/// Static speckle for a grainy, frosted-glass look. No blur involved.
///
/// The seed is fixed so a rebuild never reshuffles the texture, and the
/// painter never repaints — the RepaintBoundary keeps that one paint local.
class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  static const _seed = 42;
  static const _count = 3200;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(_seed);
    final light = Paint()..color = Colors.white.withValues(alpha: 0.12);
    final dark = Paint()..color = Colors.black.withValues(alpha: 0.16);

    for (var i = 0; i < _count; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final radius = 0.4 + random.nextDouble() * 1.4;
      canvas.drawCircle(Offset(x, y), radius, random.nextBool() ? light : dark);
    }
  }

  @override
  bool shouldRepaint(covariant _GrainPainter oldDelegate) => false;
}

/// Drop over a tinted scrim to give it the grain of frosted church glass.
/// Ignores pointers so it never steals taps from the content above.
class GrainOverlay extends StatelessWidget {
  const GrainOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(
      child: IgnorePointer(child: CustomPaint(painter: _GrainPainter())),
    );
  }
}
