import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

const toolTipHoriPadding = 12.0;

/// A solid black87 tooltip anchored to its child.
///
/// Hover on desktop/web (after a short delay), tap on touch. The overlay entry
/// is IgnorePointer and glued to the anchor with a LayerLink, so it follows
/// scrolling and transforms without any manual position math after layout.
class HoverTooltip extends StatefulWidget {
  const HoverTooltip({
    super.key,
    required this.title,
    this.subtitle,
    this.titleStyle,
    this.subtitleStyle,
    this.textAlign = TextAlign.center,
    this.width = 220,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final TextAlign textAlign;
  final double width;
  final Widget child;

  @override
  State<HoverTooltip> createState() => _HoverTooltipState();
}

class _HoverTooltipState extends State<HoverTooltip>
    with SingleTickerProviderStateMixin {
  static const _hoverDelay = Duration(milliseconds: 60);
  static const _tapHideAfter = Duration(milliseconds: 2000);
  static const _transitionDuration = Duration(milliseconds: 180);
  static const _margin = 16.0;
  static const _gap = 8.0;
  static const _surfaceHeight = 60.0;

  final _link = LayerLink();
  final _anchorKey = GlobalKey();

  OverlayEntry? _entry;
  Timer? _showTimer;
  Timer? _hideTimer;
  PointerDeviceKind? _lastKind;
  bool _closing = false;

  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: _transitionDuration,
  );
  late final Animation<double> _scale = Tween<double>(begin: 0.94, end: 1)
      .animate(
        CurvedAnimation(
          parent: _transition,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );

  bool get _touch => _lastKind == PointerDeviceKind.touch;

  @override
  void dispose() {
    _remove(animate: false);
    _transition.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HoverTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.title != oldWidget.title ||
        widget.subtitle != oldWidget.subtitle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _entry == null) return;
        _remove(animate: false);
        _show();
        if (_touch) _hideTimer = Timer(_tapHideAfter, _remove);
      });
    }
  }

  void _remove({bool animate = true}) {
    _showTimer?.cancel();
    _showTimer = null;
    _hideTimer?.cancel();
    _hideTimer = null;

    final entry = _entry;
    if (entry == null) return;
    if (!animate) {
      entry.remove();
      _entry = null;
      _closing = false;
      _transition.value = 0;
      return;
    }
    if (_closing) return;

    _closing = true;
    _transition.reverse().whenComplete(() {
      if (_entry == entry && _transition.status == AnimationStatus.dismissed) {
        entry.remove();
        _entry = null;
      }
      _closing = false;
    });
  }

  void _scheduleShow() {
    if (_entry != null) {
      // Re-entering during the exit animation reverses it smoothly.
      if (_closing) {
        _closing = false;
        _transition.forward();
      }
      return;
    }
    if (_showTimer != null) return;

    _showTimer = Timer(_hoverDelay, () {
      _showTimer = null;
      _show();
    });
  }

  static const _horizontalPadding = toolTipHoriPadding * 2;

  double _measureWidth(double maxW) {
    var textMax = maxW - _horizontalPadding;
    if (textMax < 0) textMax = 0;

    final dir = Directionality.of(context);
    final titlePainter = TextPainter(
      text: TextSpan(
        text: widget.title,
        style: widget.titleStyle ?? _TooltipSurface.defaultTitleStyle,
      ),
      maxLines: 1,
      textDirection: dir,
    )..layout(maxWidth: textMax);
    var widest = titlePainter.width;

    if (widget.subtitle != null) {
      final subPainter = TextPainter(
        text: TextSpan(
          text: widget.subtitle,
          style: widget.subtitleStyle ?? _TooltipSurface.defaultSubtitleStyle,
        ),
        maxLines: 2,
        textDirection: dir,
      )..layout(maxWidth: textMax);
      if (subPainter.width > widest) widest = subPainter.width;
    }

    return (widest + _horizontalPadding).clamp(0.0, maxW).toDouble();
  }

  void _show() {
    if (_entry != null || !mounted) return;
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final screen = MediaQuery.sizeOf(context);

    final maxW = widget.width.clamp(0.0, screen.width - _margin * 2).toDouble();
    final w = _measureWidth(maxW);

    // Clamp to the screen, then convert the clamped edge back into a
    // follower offset — the same trick showAnchoredDropdown uses.
    var left = anchor.center.dx - w / 2;
    if (left + w > screen.width - _margin) left = screen.width - _margin - w;
    if (left < _margin) left = _margin;
    final shift = left - (anchor.center.dx - w / 2);

    // Not enough room above the anchor? Grow downward instead.
    final below = anchor.top - _gap - _surfaceHeight < _margin;

    final entry = OverlayEntry(
      // Loose constraints: Positioned.fill would give the surface a tight
      // full-screen box, stretching black87 over the page and pushing the
      // text off-screen. top/left only lets the surface size to its content.
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        child: IgnorePointer(
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: below ? Alignment.bottomCenter : Alignment.topCenter,
            followerAnchor: below
                ? Alignment.topCenter
                : Alignment.bottomCenter,
            offset: Offset(shift, below ? _gap : -_gap),
            child: SizedBox(
              width: w,
              child: Center(
                child: ScaleTransition(
                  scale: _scale,
                  alignment: below
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  child: FadeTransition(
                    opacity: _transition,
                    child: _TooltipSurface(
                      maxWidth: maxW,
                      title: widget.title,
                      subtitle: widget.subtitle,
                      titleStyle: widget.titleStyle,
                      subtitleStyle: widget.subtitleStyle,
                      textAlign: widget.textAlign,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    _entry = entry;
    _closing = false;
    _transition.forward(from: 0);
  }

  void _onTap() {
    if (_entry != null || _showTimer != null) {
      // Touch: a second tap is the way out (there is no hover-exit).
      // Desktop: hover already showed it, so a click does nothing.
      if (_touch) _remove();
      return;
    }

    _show();
    if (_touch) _hideTimer = Timer(_tapHideAfter, _remove);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (e) {
        if (e.kind == PointerDeviceKind.touch) return;
        _lastKind = e.kind;
        _scheduleShow();
      },
      onExit: (_) {
        if (!_touch) _remove();
      },
      child: Listener(
        onPointerDown: (e) => _lastKind = e.kind,
        child: GestureDetector(
          // Translucent so the pill's own arrows still win the tap arena.
          behavior: HitTestBehavior.translucent,
          onTap: _onTap,
          child: CompositedTransformTarget(
            key: _anchorKey,
            link: _link,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _TooltipSurface extends StatelessWidget {
  static const defaultTitleStyle = TextStyle(
    fontFamily: 'Chelsea',
    fontSize: 14,
    fontWeight: FontWeight.w800,
    color: YeKe.white,
    decoration: TextDecoration.none,
  );

  static const defaultSubtitleStyle = TextStyle(
    fontFamily: 'Faculty',
    fontSize: 11,
    color: YeKe.cream,
    decoration: TextDecoration.none,
    letterSpacing: 0.7,
  );

  const _TooltipSurface({
    required this.maxWidth,
    required this.title,
    this.subtitle,
    this.titleStyle,
    this.subtitleStyle,
    required this.textAlign,
  });

  final double maxWidth;
  final String title;
  final String? subtitle;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(
        horizontal: toolTipHoriPadding,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            maxLines: 1,
            textAlign: textAlign,
            overflow: TextOverflow.ellipsis,
            style: titleStyle ?? defaultTitleStyle,
          ),
          const SizedBox(height: 2),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              textAlign: textAlign,
              maxLines: 2,
              style: subtitleStyle ?? defaultSubtitleStyle,
            ),
          ],
        ],
      ),
    );
  }
}
