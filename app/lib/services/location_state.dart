import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

class LocationState {
  LocationState._();

  // permission = location shared to YeKe
  // deviceLocationOn = phone not sharing location to ANYBODY
  static final ValueNotifier<LocationPermission?> permission =
      ValueNotifier<LocationPermission?>(null);
  static final ValueNotifier<bool> deviceLocationOn = ValueNotifier<bool>(true);
  static final ValueNotifier<LocationAccuracyStatus?> accuracy =
      ValueNotifier<LocationAccuracyStatus?>(null);

  static bool get granted => isGranted(permission.value);

  static bool _observing = false;
  static const _callTimeout = Duration(seconds: 3);

  static Future<LocationPermission?> refresh() async {
    _observe();

    LocationPermission p;
    try {
      p = await Geolocator.checkPermission().timeout(_callTimeout);
    } catch (_) {
      p = LocationPermission.unableToDetermine;
    }

    var enabled = true;
    try {
      enabled = await Geolocator.isLocationServiceEnabled().timeout(
        _callTimeout,
      );
    } catch (_) {}

    LocationAccuracyStatus? acc;
    if (isGranted(p)) {
      try {
        acc = await Geolocator.getLocationAccuracy().timeout(_callTimeout);
      } catch (_) {}
    }

    if (p == LocationPermission.denied &&
        permission.value == LocationPermission.deniedForever) {
      p = LocationPermission.deniedForever;
    }

    permission.value = p;
    deviceLocationOn.value = enabled;
    accuracy.value = acc;

    return p;
  }

  static void _observe() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(const _Lifecycle());
  }

  static bool isGranted(LocationPermission? p) =>
      p == LocationPermission.whileInUse || p == LocationPermission.always;
}

class _Lifecycle with WidgetsBindingObserver {
  const _Lifecycle();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) LocationState.refresh();
  }
}
