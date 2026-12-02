import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/ye_ke.dart';

class RadarRangeSlider extends StatefulWidget {
  const RadarRangeSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<RadarRangeSlider> createState() => _RadarRangeSliderState();
}

class _RadarRangeSliderState extends State<RadarRangeSlider> {
  ui.Image? _thumb;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  Future<void> _loadThumb() async {
    try {
      final data = await rootBundle.load('assets/images/radar-sub.webp');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );

      final frame = await codec.getNextFrame();
      codec.dispose();

      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _thumb = frame.image);
    } catch (_) {}
  }

  @override
  void dispose() {
    _thumb?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SliderTheme.of(context).copyWith(
      trackHeight: 4,
      activeTrackColor: YeKe.glow,
      inactiveTrackColor: YeKe.scaley,
      activeTickMarkColor: YeKe.astroboy.withValues(alpha: 0.8),
      inactiveTickMarkColor: YeKe.stand.withValues(alpha: 0.5),
      overlayColor: YeKe.stand.withValues(alpha: 0.42),
      showValueIndicator: ShowValueIndicator.never,
      thumbShape: _RadarThumbShape(_thumb),
    );

    return SliderTheme(
      data: theme,
      child: Slider(
        value: widget.value,
        min: 0,
        max: 4,
        divisions: 4,
        onChanged: widget.onChanged,
        onChangeStart: widget.onChangeStart,
        onChangeEnd: widget.onChangeEnd,
      ),
    );
  }
}

class _RadarThumbShape extends SliderComponentShape {
  const _RadarThumbShape(this.image);

  final ui.Image? image;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(28, 28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final image = this.image;

    if (image == null) {
      canvas.drawCircle(center, 14, Paint()..color = YeKe.glow);
      return;
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.pi / 2);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(center: Offset.zero, width: 35, height: 35),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }
}
