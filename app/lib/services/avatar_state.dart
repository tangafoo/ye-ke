import 'package:flutter/foundation.dart';

/// The current profile picture, published app-wide as a local signal.
///
/// The profile screen owns the server call and writes here after load, upload
/// and delete. The bottom-bar badge reads it with a ValueListenableBuilder.
/// Nothing is persisted here — it is a live mirror of the /me avatar_url.
class AvatarState {
  AvatarState._();

  static final ValueNotifier<String?> url = ValueNotifier<String?>(null);

  static void set(String? value) {
    if (url.value == value) return;
    url.value = value;
  }
}
