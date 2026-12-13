import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

/// The draggable bottom peek: blurred leather, snap-open to 30%, and a
/// scrollable body that grows with the drag. The caller owns the children —
/// this widget only owns the shell.
///
/// Must be the LAST child of a Stack with a bounded height, or later siblings
/// paint over the blur.
class BottomPeekSheet extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPad),
      child: DraggableScrollableSheet(
        minChildSize: minHeight,
        initialChildSize: initialHeight,
        maxChildSize: maxHeight,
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
                child: ListView(
                  controller: scrollController,
                  children: children,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
