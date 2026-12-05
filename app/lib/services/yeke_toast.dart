import 'package:flutter/foundation.dart';

/// One global bottom toast. The single [BottomToast] is mounted above the
/// Navigator (MaterialApp.builder); any screen shows a message by calling
/// [YekeToast.show]. No per-screen mounts, no root-Overlay inserts.
class ToastMsg {
  const ToastMsg({
    this.visible = false,
    this.message = '',
    this.epoch = 0,
    this.actionLabel = 'Dismiss',
    this.onAction,
  });

  final bool visible;
  final String message;
  final int epoch;
  final String actionLabel;
  final VoidCallback? onAction;

  ToastMsg hidden() => ToastMsg(
    visible: false,
    message: message,
    epoch: epoch,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

class YekeToast {
  YekeToast._();

  static final ValueNotifier<ToastMsg> state = ValueNotifier(const ToastMsg());
  static int _epoch = 0;

  static void show(
    String message, {
    String actionLabel = 'Dismiss',
    VoidCallback? onAction,
  }) {
    _epoch++;
    state.value = ToastMsg(
      visible: true,
      message: message,
      epoch: _epoch,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void dismiss() {
    final s = state.value;
    if (!s.visible) return;
    state.value = s.hidden();
  }
}
