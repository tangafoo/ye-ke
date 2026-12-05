import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Ye Ke brain with its idle sway. Used in two places now — the chat
/// landing and the send/OTP overlay — so the motion lives in one spot and both
/// stay in sync. 3 s of sway, 8 s of rest, repeat: the sine runs to zero by
/// t=1 so the resting stretch is genuinely still, not a paused mid-sway.
class YeKeBrain extends StatefulWidget {
  const YeKeBrain({super.key, this.width = 120});

  final double width;

  @override
  State<YeKeBrain> createState() => _YeKeBrainState();
}

class _YeKeBrainState extends State<YeKeBrain>
    with SingleTickerProviderStateMixin {
  static const _cycle = Duration(seconds: 11);
  static const _active = 3.0;

  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: _cycle,
  )..repeat();

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _sway,
      builder: (_, brain) {
        final t = (_sway.value * _cycle.inSeconds / _active).clamp(0.0, 1.0);
        // Left arc then right, tiny amplitude — the x drift is a couple of px.
        final wave = -math.sin(t * 2 * math.pi);
        return Transform.translate(
          offset: Offset(wave * 2, 0),
          child: Transform.rotate(angle: -0.06 + wave * 0.045, child: brain),
        );
      },
      child: Image.asset('assets/images/yeke-brain.webp', width: widget.width),
    );
  }
}
