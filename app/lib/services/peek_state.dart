import 'package:flutter/foundation.dart';

/// Imperative handle on one screen's peek. Screens and the nav bar both drive
/// the same object, so "open" is never inferred from layout.
class PeekController {
  final ValueNotifier<bool> _open = ValueNotifier<bool>(false);

  ValueListenable<bool> get open => _open;
  bool get isOpen => _open.value;

  void expand() => _open.value = true;
  void collapse() => _open.value = false;
  void toggle() => _open.value = !_open.value;

  void dispose() => _open.dispose();
}

/// One per tab, same order as the bottom bar: Legal, Map, Profile. Static so
/// the open/closed state survives tab swaps.
class PeekState {
  PeekState._();

  static final List<PeekController> controllers = [
    PeekController(),
    PeekController(),
    PeekController(),
  ];

  static void toggle(int tab) {
    if (tab < 0 || tab >= controllers.length) return;
    controllers[tab].toggle();
  }
}
