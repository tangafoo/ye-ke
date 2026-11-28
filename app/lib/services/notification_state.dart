import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

class NotificationState {
  NotificationState._();

  static final ValueNotifier<PermissionStatus?> status =
      ValueNotifier<PermissionStatus?>(null);

  static bool get granted => isGranted(status.value);

  static bool _observing = false;
  static const _callTimeout = Duration(seconds: 3);

  static Future<PermissionStatus?> refresh() async {
    _observe();

    PermissionStatus s;
    try {
      s = await Permission.notification.status.timeout(_callTimeout);
    } catch (_) {
      s = PermissionStatus.denied;
    }

    status.value = s;
    return s;
  }

  static void _observe() {
    if (_observing) return;

    _observing = true;
    WidgetsBinding.instance.addObserver(const _Lifecycle());
  }

  static bool isGranted(PermissionStatus? s) =>
      s == PermissionStatus.granted ||
      s == PermissionStatus.provisional ||
      s == PermissionStatus.limited;
}

class _Lifecycle with WidgetsBindingObserver {
  const _Lifecycle();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) NotificationState.refresh();
  }
}
