import 'dart:async';
import 'package:flutter/material.dart';

import '../theme/breakpoints.dart';
import '../theme/ye_ke.dart';
import 'bottom_bar.dart';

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
    );
  }
}
