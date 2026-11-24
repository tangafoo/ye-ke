import 'package:flutter/material.dart';

import '../theme/filters.dart';
import '../theme/ye_ke.dart';

/// A modal dropdown that grows out of a [CompositedTransformTarget] instead of
/// sliding up from the screen edge. It shifts horizontally to stay on screen,
/// and its arrow keeps pointing at the anchor wherever it ends up.
Future<T?> showAnchoredDropdown<T>({
  required BuildContext context,
  required LayerLink link,
  required GlobalKey anchorKey,
  required Widget content,
  double width = 280,
  double gap = 10,
}) {
  final screen = MediaQuery.sizeOf(context);
  const margin = 16.0;
  final menuWidth = width.clamp(0.0, screen.width - margin * 2);

  // Measure the anchor for real — a LeaderLayer carries position but no size.
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  final anchorX = box == null
      ? (link.leader?.offset.dx ?? screen.width / 2)
      : box.localToGlobal(Offset.zero).dx + box.size.width / 2;

  var left = anchorX - menuWidth / 2;
  if (left + menuWidth > screen.width - margin) {
    left = screen.width - margin - menuWidth;
  }
  if (left < margin) left = margin;

  // Convert the clamped left edge back into a follower offset.
  final shift = left - (anchorX - menuWidth / 2);
  final arrowX = (anchorX - left).clamp(12.0, menuWidth - 12);

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    // Almost clear, but non-zero so the barrier is hit-testable.
    barrierColor: const Color(0x01000000),
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, __) => CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.bottomCenter,
      followerAnchor: Alignment.topCenter,
      offset: Offset(shift, gap),
      child: _DropdownSurface(width: menuWidth, arrowX: arrowX, child: content),
    ),
  );
}

/// Frost is clipped to the dropdown only — an unclipped BackdropFilter blurs
/// the entire screen. The dropdown itself is never clipped by this widget.
class _DropdownSurface extends StatelessWidget {
  const _DropdownSurface({
    required this.child,
    required this.width,
    required this.arrowX,
  });

  final Widget child;
  final double width;
  final double arrowX;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: width,
          height: 10,
          child: Stack(
            children: [
              Positioned(
                left: arrowX - 8,
                child: SizedBox(
                  width: 16,
                  height: 10,
                  child: CustomPaint(
                    painter: _UpArrow(YeKe.night.withValues(alpha: 0.5)),
                  ),
                ),
              ),
            ],
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: BackdropFilter(
            filter: YeKeFilters.blurMd,
            child: Material(
              color: YeKe.night.withValues(alpha: 0.5),
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ],
    );
  }
}

class _UpArrow extends CustomPainter {
  const _UpArrow(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _UpArrow old) => old.color != color;
}
