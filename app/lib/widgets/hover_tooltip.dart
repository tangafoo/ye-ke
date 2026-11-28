import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';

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
    this.width = 220,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final double width;
  final Widget child;

  @override
  State<HoverTooltip> createState() => _HoverTooltipState();
}

class _HoverTooltipState extends State<HoverTooltip> {
  static const _hoverDelay = Duration(milliseconds: 60);
  static const _tapHideAfter = Duration(milliseconds: 2000);
  static const _margin = 16.0;
  static const _gap = 8.0;
  static const _surfaceHeight = 60.0;

  final _link = LayerLink();
  final _anchorKey = GlobalKey();

  OverlayEntry? _entry;
  Timer? _showTimer;
  Timer? _hideTimer;
  PointerDeviceKind? _lastKind;

  bool get _touch => _lastKind == PointerDeviceKind.touch;

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  void _remove() {
    _entry?.remove();
    _entry = null;

    _showTimer?.cancel();
    _showTimer = null;
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _scheduleShow() {
    if (_entry != null || _showTimer != null) return;

    _showTimer = Timer(_hoverDelay, () {
      _showTimer = null;
      _show();
    });
  }

  void _show() {
    if (_entry != null || !mounted) return;
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final screen = MediaQuery.sizeOf(context);
    final w = widget.width.clamp(0.0, screen.width - _margin * 2).toDouble();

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
            child: _TooltipSurface(
              width: w,
              title: widget.title,
              subtitle: widget.subtitle,
              titleStyle: widget.titleStyle,
              subtitleStyle: widget.subtitleStyle,
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    _entry = entry;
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
  const _TooltipSurface({
    required this.width,
    required this.title,
    this.subtitle,
    this.titleStyle,
    this.subtitleStyle,
  });

  final double width;
  final String title;
  final String? subtitle;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style:
                titleStyle ??
                const TextStyle(
                  fontFamily: 'Chelsea',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: YeKe.white,
                  // TextStyles inherit unset fields from DefaultTextStyle —
                  // an ancestor underline would otherwise show through here.
                  decoration: TextDecoration.none,
                ),
          ),
          const SizedBox(height: 2),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              maxLines: 2,
              style:
                  subtitleStyle ??
                  const TextStyle(
                    fontFamily: 'Faculty',
                    fontSize: 12,
                    color: YeKe.cream,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
