import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

/// The draggable bottom peek: blurred leather, snap-open to 30%, and a
/// scrollable body that grows with the drag. The caller owns the children —
/// this widget only owns the shell.
///
/// Must be the LAST child of a Stack with a bounded height, or later siblings
/// paint over the blur.
class BottomPeekSheet extends StatefulWidget {
  const BottomPeekSheet({
    super.key,
    required this.children,
    this.minHeight = 0.022,
    this.initialHeight = 0.03,
    this.maxHeight = 0.14,
    this.bottomPad = 0,
  });

  final List<Widget> children;
  final double minHeight;
  final double initialHeight;
  final double maxHeight;

  /// Space to leave below the sheet — pass the shell's bar height on screens
  /// that sit behind the navigation bar.
  final double bottomPad;

  @override
  State<BottomPeekSheet> createState() => _BottomPeekSheetState();
}

class _BottomPeekSheetState extends State<BottomPeekSheet> {
  final _contentKey = GlobalKey();
  double? _contentRatio;

  @override
  void didUpdateWidget(covariant BottomPeekSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.children, widget.children)) {
      _measureAfterFrame();
    }
  }

  void _measureAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
      final parent = context.findRenderObject() as RenderBox?;
      if (box == null || parent == null || !box.hasSize || !parent.hasSize) {
        return;
      }
      final available = parent.size.height - widget.bottomPad;
      if (available <= 0) return;
      final ratio = (box.size.height / available).clamp(
        widget.initialHeight,
        widget.maxHeight,
      );
      if (_contentRatio == null || (ratio - _contentRatio!).abs() > 0.001) {
        setState(() => _contentRatio = ratio);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _measureAfterFrame();

    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPad),
      child: DraggableScrollableSheet(
        minChildSize: widget.minHeight,
        initialChildSize: widget.initialHeight,
        maxChildSize: _contentRatio ?? widget.maxHeight,
        snap: true,
        builder: (context, scrollController) {
          return ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: Container(
                decoration: BoxDecoration(
                  color: YeKe.paint.withValues(alpha: 0.6),
                  border: Border(
                    top: BorderSide(color: YeKe.glow.withValues(alpha: 0.2)),
                  ),
                ),
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: Column(
                    key: _contentKey,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.children,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
