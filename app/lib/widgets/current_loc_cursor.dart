import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/ye_ke.dart';

const _cursorAssets = <String>[
  'assets/images/gf-cursor.webp',
  'assets/images/sonz-cursor.webp',
];

const _pillWidth = 132.0;
const _pillHeight = 64.0;
const _gap = 10.0;
const _margin = 16.0;

class CurrentLocCursor extends StatefulWidget {
  const CurrentLocCursor({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
    this.onPickerShown,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final VoidCallback? onPickerShown;

  @override
  State<CurrentLocCursor> createState() => _CurrentLocCursorState();
}

class _CurrentLocCursorState extends State<CurrentLocCursor>
    with TickerProviderStateMixin {
  final _link = LayerLink();

  OverlayEntry? _entry;

  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  late final _revealCurve = CurvedAnimation(
    parent: _reveal,
    curve: Curves.easeOutBack,
  );

  late final _scale = Tween<double>(begin: 0.85, end: 1).animate(_revealCurve);

  void _show() {
    if (_entry != null || !mounted) return;

    widget.onPickerShown?.call();

    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final screen = MediaQuery.sizeOf(context);

    var left = anchor.center.dx - _pillWidth / 2;
    if (left + _pillWidth > screen.width - _margin) {
      left = screen.width - _margin - _pillWidth;
    }
    if (left < _margin) left = _margin;

    final shift = left - (anchor.center.dx - _pillWidth / 2);
    final below = anchor.top - _gap - _pillHeight < _margin;

    final entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _dismiss,
              child: const ColoredBox(color: Colors.transparent),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            child: CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              targetAnchor: below
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              followerAnchor: below
                  ? Alignment.topCenter
                  : Alignment.bottomCenter,
              offset: Offset(shift, below ? _gap : -_gap),
              child: FadeTransition(
                opacity: _reveal,
                child: ScaleTransition(
                  scale: _scale,
                  alignment: below
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  child: _CursorPickerPill(
                    selectedIndex: widget.selectedIndex,
                    onSelected: _select,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    Overlay.of(context).insert(entry);
    _entry = entry;
    _reveal.forward();
  }

  void _select(int index) {
    HapticFeedback.selectionClick();
    widget.onChanged(index);
  }

  void _dismiss() {
    final entry = _entry;
    if (entry == null) return;

    _reveal.reverse().whenComplete(() {
      if (_entry == entry) {
        entry.remove();
        _entry = null;
      }
    });
  }

  late final _cursorPop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 222),
  )..value = 1;

  @override
  void didUpdateWidget(covariant CurrentLocCursor oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.selectedIndex == widget.selectedIndex) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _cursorPop.forward(from: 0);

      final entry = _entry;
      if (entry != null && entry.mounted) {
        entry.markNeedsBuild();
      }
    });
  }

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;

    _cursorPop.dispose();
    _revealCurve.dispose();
    _reveal.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: _show,
        child: AnimatedBuilder(
          animation: _cursorPop,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_cursorPop.value);
            final scale = 0.65 + 0.35 * t;

            return Transform.scale(scale: scale, child: child);
          },
          child: Image.asset(
            _cursorAssets[widget.selectedIndex],
            width: 35,
            height: 35,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

class _CursorPickerPill extends StatefulWidget {
  const _CursorPickerPill({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_CursorPickerPill> createState() => _CursorPickerPillState();
}

class _CursorPickerPillState extends State<_CursorPickerPill> {
  late int _index = widget.selectedIndex;
  double _dragX = 0;

  void _select(int index) {
    setState(() => _index = index);
    widget.onSelected(index);
  }

  @override
  void didUpdateWidget(covariant _CursorPickerPill oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _index = widget.selectedIndex;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) => _dragX += details.delta.dx,
      onHorizontalDragCancel: () => _dragX = 0,
      onHorizontalDragEnd: (_) {
        if (_dragX < -24) {
          _select(1);
        } else if (_dragX > 24) {
          _select(0);
        }
        _dragX = 0;
      },
      child: Container(
        width: _pillWidth,
        height: _pillHeight,
        decoration: BoxDecoration(
          color: YeKe.pancham,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              left: _index == 0 ? 4 : 68,
              top: 4,
              bottom: 4,
              width: 60,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: YeKe.rotom.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < _cursorAssets.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _select(i),
                      child: Center(
                        child: Image.asset(
                          _cursorAssets[i],
                          width: 50,
                          height: 50,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
