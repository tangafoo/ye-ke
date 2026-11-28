import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class QuickAction {
  const QuickAction({required this.asset});

  final String asset;
}

class QuickActionService {
  QuickActionService(this._prefs);

  static final ValueNotifier<int> index = ValueNotifier<int>(0);
  static const storageKey = 'yk_quick_action_index';

  static const _publishDelay = Duration(milliseconds: 700);
  static Timer? _publishTimer;

  static var items = [
    QuickAction(asset: 'assets/images/camera-icon.webp'),
    QuickAction(asset: 'assets/images/matchbox-ping.webp'),
  ];

  final SharedPreferences _prefs;

  int load() {
    _publishTimer?.cancel();
    final saved = _prefs.getInt(storageKey) ?? 0;

    final resolved = (saved >= 0 && saved < items.length) ? saved : 0;
    index.value = resolved;

    return resolved;
  }

  int step(int current, int delta) =>
      (current + delta + items.length) % items.length;

  Future<void> save(int value) async {
    _publishTimer?.cancel();
    _publishTimer = Timer(_publishDelay, () {
      index.value = value;
    });

    await _prefs.setInt(storageKey, value);
  }
}
