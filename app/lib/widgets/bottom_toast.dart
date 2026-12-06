import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, MaskFilter, BlendMode;
import 'package:flutter/material.dart';

import '../theme/breakpoints.dart';
import '../theme/ye_ke.dart';
import 'bottom_bar.dart';

/// The app's one bottom toast, rendered INLINE as a Positioned.
///
/// It is mounted exactly once, above the Navigator (MaterialApp.builder), so it
/// paints over every route and the shell bottom bar without any root-Overlay
/// tricks. Screens never mount it; they call `YekeToast.show(...)`.
/// Owns its 5 s clock and calls [onDismiss]; bump [epoch] to re-show / restart
/// the clock while already visible.
class BottomToast extends StatefulWidget {
  const BottomToast({
    super.key,
    required this.visible,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.onDismiss,
    required this.epoch,
  });

  final bool visible;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback onDismiss;
  final int epoch;

  @override
  State<BottomToast> createState() => _BottomToastState();
}

class _BottomToastState extends State<BottomToast> {
  static const _duration = Duration(milliseconds: 220);
  static const _gap = 16.0;
  static const _live = Duration(seconds: 5);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _arm();
  }

  @override
  void didUpdateWidget(BottomToast old) {
    super.didUpdateWidget(old);

    final restart = widget.epoch != old.epoch && widget.visible;
    if (restart || (widget.visible && !old.visible)) {
      _arm();
    } else if (!widget.visible && old.visible) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(_live, () {
      if (!mounted) return;
      widget.onDismiss();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom =
        kBottomBarHeight + MediaQuery.viewPaddingOf(context).bottom + _gap;

    return Positioned(
      left: Breakpoints.isiPad(context) ? 0.0 : 90.0,
      right: Breakpoints.isiPad(context) ? 0.0 : 12.0,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedSlide(
          offset: widget.visible ? Offset.zero : const Offset(0, 0.3),
          duration: _duration,
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: widget.visible ? 1 : 0,
            duration: _duration,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ContentWidth.card),
                child: _GlowHalo(
                  visible: widget.visible,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 6),
                    decoration: BoxDecoration(
                      color: YeKe.bg1,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: YeKe.stroke),
                      boxShadow: const [
                        BoxShadow(
                          color: YeKe.abyss,
                          blurRadius: 12,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.message,
                            style: const TextStyle(
                              fontFamily: 'Faculty',
                              fontSize: 13,
                              height: 1.3,
                              color: YeKe.white,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: widget.onAction,
                          style: TextButton.styleFrom(
                            foregroundColor: YeKe.astroboy,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                              fontFamily: 'Faculty',
                              fontSize: 13,
                              letterSpacing: 0.6,
                            ),
                          ),
                          child: Text(widget.actionLabel),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A slow shimmering halo behind the toast: a sweep gradient of the YeKe
/// accents rotating in a circle (Mew-card holo idea, simplified), blurred so it
/// reads as light shining outward from the card. Self-contained so every toast
/// gets it for free.
class _GlowHalo extends StatefulWidget {
  const _GlowHalo({required this.child, required this.visible});

  final Widget child;
  final bool visible;

  @override
  State<_GlowHalo> createState() => _GlowHaloState();
}

class _GlowHaloState extends State<_GlowHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  bool _lit = false;
  bool _shards = false;
  Timer? _delay;
  Timer? _shardsDelay;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _arm();
  }

  @override
  void didUpdateWidget(_GlowHalo old) {
    super.didUpdateWidget(old);
    // Re-arm on EVERY show: the halo is mounted once at app start, so a
    // mount-time timer would fire long before the first toast appears.
    if (widget.visible && !old.visible) {
      _arm();
    } else if (!widget.visible && old.visible) {
      _delay?.cancel();
      _shardsDelay?.cancel();
      setState(() {
        _lit = false;
        _shards = false;
      });
    }
  }

  void _arm() {
    _delay?.cancel();
    _shardsDelay?.cancel();
    setState(() {
      _lit = false;
      _shards = false;
    });
    _delay = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() => _lit = true); // A: halo enter (500ms)
      _shardsDelay = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _shards = true); // B: shards after A
      });
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _shardsDelay?.cancel();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -5,
          top: -3.5,
          right: -5,
          bottom: -3.5,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _spin,
              builder: (_, __) => Stack(
                children: [
                  // A: whole-halo enter — scale + fade, 500ms easeOut.
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _lit ? 1 : 0,
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOut,
                      child: AnimatedScale(
                        scale: _lit ? 1 : 0.8,
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOut,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: SweepGradient(
                                colors: const [
                                  YeKe.oddish,
                                  YeKe.astroboy,
                                  YeKe.mussandea,
                                  YeKe.rotom,
                                  YeKe.stand,
                                  YeKe.stand,
                                ],
                                transform: GradientRotation(
                                  _spin.value * 2 * math.pi,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // B: shards + whites fade 0→100 AFTER A, 400ms easeOut.
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _shards ? 1 : 0,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut,
                      child: CustomPaint(painter: _PrismPainter(_spin.value)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Thin light streaks leaking OUT from the toast rectangle's perimeter (not a
/// centre circle): short tapered rays, All-Might style, each gated by its own
/// flicker phase so only a few show at once. [t] = slow spin progress 0..1.
class _PrismPainter extends CustomPainter {
  _PrismPainter(this.t);

  final double t;

  static const _colors = [YeKe.rotom, YeKe.stand];

  /// Point + outward normal at fraction [u] around the rect perimeter.
  (Offset, Offset) _edge(Rect r, double u) {
    final w = r.width, h = r.height;
    final d = (u % 1) * 2 * (w + h);
    if (d < w) return (r.topLeft + Offset(d, 0), const Offset(0, -1));
    if (d < w + h) return (r.topRight + Offset(0, d - w), const Offset(1, 0));
    if (d < 2 * w + h) {
      return (r.bottomRight + Offset(-(d - w - h), 0), const Offset(0, 1));
    }
    return (r.bottomLeft + Offset(0, -(d - 2 * w - h)), const Offset(-1, 0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    // The card sits inside the glow bounds (5px horizontal, 3.5px vertical bleed).
    final rect = Rect.fromLTWH(5, 3.5, size.width - 10, size.height - 7);
    final oldR = math.max(size.width, size.height) / 2;
    final len = oldR * 0.20; // 20% of the old centre-ray length
    final rnd = math.Random(7);

    const n = 12;
    for (var i = 0; i < n; i++) {
      final jitter = (rnd.nextDouble() - 0.5) * 0.5;
      final lenMul = 0.6 + rnd.nextDouble() * 0.6;
      final phase = rnd.nextDouble() * 2 * math.pi;

      // Smooth 0..1 gate; scale + opacity animate together (no wrap / pop).
      final gate = math
          .pow((math.sin(t * 2 * math.pi * 2 + phase) + 1) / 2, 2)
          .toDouble();
      if (gate <= 0.001) continue;

      // Fixed perimeter slot; the shard grows/shrinks in place (transform-like).
      final u = i / n;
      final (p, normal) = _edge(rect, u);
      final a = math.atan2(normal.dy, normal.dx) + jitter;
      final dir = Offset(math.cos(a), math.sin(a));
      final perp = Offset(-dir.dy, dir.dx);
      final tip = p + dir * (len * lenMul * gate);
      final b1 = p + perp * (1.3 * gate);
      final b2 = p - perp * (1.3 * gate);

      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(b1.dx, b1.dy)
        ..lineTo(b2.dx, b2.dy)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = _colors[i % _colors.length].withValues(alpha: 0.45 * gate),
      );
    }

    // White refraction streaks (lens-flare / dispersion): a blurred bloom +
    // sharp white core + faint cyan/magenta fringe, additive so they read as
    // light rather than paint.
    final rndW = math.Random(23);
    const nw = 2;
    for (var k = 0; k < nw; k++) {
      final phase = rndW.nextDouble() * 2 * math.pi;
      final lenMul = 1.0 + rndW.nextDouble() * 0.3;
      final gate = math
          .pow((math.sin(t * 2 * math.pi * 3 + phase) + 1) / 2, 2)
          .toDouble();
      if (gate <= 0.001) continue;
      final u = (k + 0.5) / nw;
      final (p, normal) = _edge(rect, u);
      final a =
          math.atan2(normal.dy, normal.dx) + (rndW.nextDouble() - 0.5) * 0.3;
      final dir = Offset(math.cos(a), math.sin(a));
      final perp = Offset(-dir.dy, dir.dx);
      final L = len * 0.7 * lenMul * gate;
      final tip = p + dir * L;
      final b1 = p + perp * (1.0 * gate);
      final b2 = p - perp * (1.0 * gate);

      // Sharp tapered shard (pointed tip), not a round needle.
      final shard = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(b1.dx, b1.dy)
        ..lineTo(b2.dx, b2.dy)
        ..close();
      canvas.drawPath(
        shard,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.2 * gate)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
          ..blendMode = BlendMode.plus,
      );
      canvas.drawPath(
        shard,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.6 * gate)
          ..blendMode = BlendMode.plus,
      );

      // Dispersion fringe: sharp thin lines.
      canvas.drawLine(
        p + perp * 1.4,
        tip + perp * 1.4,
        Paint()
          ..color = YeKe.door.withValues(alpha: 0.35 * gate)
          ..strokeWidth = 1
          ..blendMode = BlendMode.plus,
      );
      canvas.drawLine(
        p - perp * 1.4,
        tip - perp * 1.4,
        Paint()
          ..color = YeKe.stand.withValues(alpha: 0.35 * gate)
          ..strokeWidth = 1
          ..blendMode = BlendMode.plus,
      );
    }

    // White flickers: fixed seeded spots, brightness spikes a few times/rev.
    final rnd2 = math.Random(11);
    for (var j = 0; j < 8; j++) {
      final fx = rnd2.nextDouble();
      // Keep sparkles in the upper ~70% so none sit low under the card.
      final fy = rnd2.nextDouble() * 0.7;
      final phase = rnd2.nextDouble() * 2 * math.pi;
      final flick = math
          .pow((math.sin(t * 2 * math.pi * 4 + phase) + 1) / 2, 6)
          .toDouble();
      if (flick < 0.05) continue;
      final p = Offset(fx * size.width, fy * size.height);
      canvas.drawCircle(
        p,
        1.6,
        Paint()..color = Colors.white.withValues(alpha: flick),
      );
      final sp = Paint()
        ..color = Colors.white.withValues(alpha: flick * 0.8)
        ..strokeWidth = 1;
      canvas.drawLine(p + const Offset(-4, 0), p + const Offset(4, 0), sp);
      canvas.drawLine(p + const Offset(0, -4), p + const Offset(0, 4), sp);
    }
  }

  @override
  bool shouldRepaint(covariant _PrismPainter old) => old.t != t;
}
