import 'dart:async';

import 'package:byakugan/theme/filters.dart';
import 'package:byakugan/theme/ye_ke.dart';
import 'package:flutter/material.dart';

const _busyColors = [YeKe.rotom, YeKe.door, YeKe.oddish];

class BusyModal {
  BusyModal._(this._navigator);

  final NavigatorState _navigator;
  bool _closed = false;

  /// Pops the overlay. Safe to call twice, and safe if the route is already
  /// gone (a `close` in `finally` plus an early return must not double-pop).
  void close() {
    if (_closed) return;
    _closed = true;
    if (_navigator.mounted && _navigator.canPop()) _navigator.pop();
  }
}

BusyModal showBusyModal(BuildContext context, {List<String>? labels}) {
  final nav = Navigator.of(context, rootNavigator: true);

  unawaited(
    showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierLabel: 'Working',
      // The page paints its own dim + blur so the card sits on top of it.
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (_, __, ___) => _BusyCard(labels: labels),
    ),
  );

  return BusyModal._(nav);
}

class _BusyCard extends StatefulWidget {
  const _BusyCard({this.labels});

  final List<String>? labels;

  @override
  State<_BusyCard> createState() => _BusyCardState();
}

class _BusyCardState extends State<_BusyCard> {
  Timer? _ticker;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 1900), (_) {
      if (!mounted) return;
      setState(() => _index++);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final hasLabel = labels != null && labels.isNotEmpty;

    return Stack(
      children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: YeKeFilters.blurSm,
            child: Container(color: Colors.black45),
          ),
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
            decoration: BoxDecoration(
              color: YeKe.scaley,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: YeKe.stroke),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: _busyColors[_index % _busyColors.length],
                  ),
                ),
                if (hasLabel) ...[
                  const SizedBox(height: 20),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.25),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Text(
                          labels[_index % labels.length],
                          key: ValueKey<int>(_index),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: YeKe.sub,
                            fontFamily: 'Chelsea',
                            letterSpacing: 0.8,
                            fontSize: 12,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
