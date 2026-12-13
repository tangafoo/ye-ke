import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/peek_state.dart';
import '../theme/ye_ke.dart';

/// The draggable bottom peek: blurred leather, snapping open to the height of
/// its content. The caller owns the children — this widget owns the shell.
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
    this.controller,
    this.onOpenChanged,
  });

  final List<Widget> children;
  final double minHeight;
  final double initialHeight;
  final double maxHeight;

  /// Space to leave below the sheet — pass the shell's bar height on screens
  /// that sit behind the navigation bar.
  final double bottomPad;

  /// Drives open/closed from outside (nav bar taps, screen affordances).
  final PeekController? controller;

  /// Mirror of the sheet's state, for chevrons/analytics/screen effects.
  final ValueChanged<bool>? onOpenChanged;

  @override
  State<BottomPeekSheet> createState() => _BottomPeekSheetState();
}

class _BottomPeekSheetState extends State<BottomPeekSheet> {
  final _contentKey = GlobalKey();
  final _sheet = DraggableScrollableController();

  double? _contentRatio; // content height / available height
  bool _settled = true;

  @override
  void initState() {
    super.initState();
    widget.controller?.open.addListener(_onOpenRequested);
    _sheet.addListener(_onExtent);
  }

  @override
  void dispose() {
    widget.controller?.open.removeListener(_onOpenRequested);
    _sheet.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BottomPeekSheet oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.open.removeListener(_onOpenRequested);
      widget.controller?.open.addListener(_onOpenRequested);
    }
    // Fixed content rarely changes; identity catches a rebuilt list without
    // paying for a measure every frame.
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

      // The grabber sits above the content and is always visible, so the
      // sheet has to fit it too.
      final ratio = ((box.size.height + _handleSpace) / available).clamp(
        widget.initialHeight,
        widget.maxHeight,
      );
      if (_contentRatio == null || (ratio - _contentRatio!).abs() > 0.001) {
        setState(() => _contentRatio = ratio);
      }
    });
  }

  void _onOpenRequested() {
    final open = widget.controller?.isOpen ?? false;
    if (!_sheet.isAttached) return;

    _sheet.animateTo(
      (open ? (_contentRatio ?? widget.maxHeight) : widget.initialHeight).clamp(
        widget.minHeight,
        widget.maxHeight,
      ),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// One extent listener for three jobs: settle detection (blur), the state
  /// callback (threshold crossing only), and letting the handle animate itself.
  void _onExtent() {
    if (!_sheet.isAttached) return;

    final max = _contentRatio ?? widget.maxHeight;
    final settled =
        (_sheet.size - max).abs() < 0.002 ||
        (_sheet.size - widget.initialHeight).abs() < 0.002;

    if (settled != _settled) {
      setState(() => _settled = settled);
      final open =
          (_sheet.size - widget.initialHeight).abs() >
          (max - widget.initialHeight).abs() / 2;
      widget.onOpenChanged?.call(open);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A focused field would sit under the keyboard; the sheet is an extra
    // surface, so it steps aside instead of fighting for room.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }

    _measureAfterFrame();

    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPad),
      child: DraggableScrollableSheet(
        controller: _sheet,
        minChildSize: widget.minHeight,
        initialChildSize: widget.initialHeight,
        // Before the first measurement lands, keep the old ceiling so the sheet
        // still opens; one frame later it snaps to the content height.
        maxChildSize: _contentRatio ?? widget.maxHeight,
        snap: true,
        shouldCloseOnMinExtent: false,
        snapAnimationDuration: const Duration(milliseconds: 220),
        builder: (context, scrollController) {
          return ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            // One subtree, one scrollable: only the blur radius changes. Swapping
            // the tree here would briefly mount two SingleChildScrollViews on
            // the same controller. Sigma 0 during motion keeps WebKit from
            // re-rasterising the blur every frame.
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: _settled ? 6 : 0,
                sigmaY: _settled ? 6 : 0,
              ),
              child: _surface(scrollController),
            ),
          );
        },
      ),
    );
  }

  static const double _handleSpace = 18;

  Widget _surface(ScrollController scrollController) {
    return Container(
      decoration: BoxDecoration(
        color: YeKe.paint.withValues(alpha: 0.6),
        border: Border(
          top: BorderSide(color: YeKe.glow.withValues(alpha: 0.2)),
        ),
      ),
      // A Stack, not a Column: the grabber is an overlay, so a 20 px peek never
      // overflows and the content can scroll independently of it.
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.only(top: _handleSpace),
              child: Column(
                key: _contentKey,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedBuilder(
                  animation: _sheet,
                  builder: (_, _) {
                    // The builder runs before the sheet attaches its controller.
                    final extent = _sheet.isAttached
                        ? _sheet.size
                        : widget.initialHeight;
                    final max = _contentRatio ?? widget.maxHeight;
                    final t = max <= widget.initialHeight
                        ? 0.0
                        : ((extent - widget.initialHeight) /
                                  (max - widget.initialHeight))
                              .clamp(0.0, 1.0);
                    return Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: YeKe.white.withValues(alpha: 0.28 + 0.42 * t),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
