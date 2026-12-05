import 'package:flutter/widgets.dart';

/// A shell-body overlay layer: mounted in the shell Scaffold's body Stack, so
/// it paints ABOVE the screens but BELOW the bottomNavigationBar / FAB (which
/// Scaffold draws above the body). Use for modals that should leave the bottom
/// bar sharp and on top (`behindBottomBar: true`); route-based dialogs remain
/// available for overlays that must cover everything.
class YekeOverlay {
  YekeOverlay._();

  static final ValueNotifier<Widget?> content = ValueNotifier<Widget?>(null);

  static void show(Widget w) => content.value = w;
  static void dismiss() => content.value = null;
}
