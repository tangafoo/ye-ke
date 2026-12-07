import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/avatar_client.dart';
import '../config.dart';
import 'identity_service.dart';

/// Whether the current user has a linked account (handle + password).
///
/// A grievance is a real government submission, so we require a linked account
/// before one can be sent — not just an anonymous id. This mirrors
/// [LocationState]: a ValueNotifier the UI reads, with a refresh the screens
/// call before gating. Cached so tapping the grievance card doesn't hit the
/// network every time.
class AccountLinkState {
  AccountLinkState._();

  static final ValueNotifier<bool?> linked = ValueNotifier<bool?>(null);
  static final ValueNotifier<String> handle = ValueNotifier<String>('');

  static final _avatar = AvatarClient(baseUrl: apiBaseUrl);
  static final _identity = IdentityService();

  static const _kLinked = 'yk_account_linked';
  static const _kAccHandle = "yk_account_handle";
  static SharedPreferences? _prefs;

  static bool get isLinked => linked.value == true;

  /// Seed from the local cache at startup (same trick as WallpaperService):
  /// the first frame already knows the last seen state — no Link↔Linked
  /// flash. The server stays the truth; [refresh] corrects a stale cache.
  static void warm(SharedPreferences prefs) {
    _prefs = prefs;
    final cached = prefs.getBool(_kLinked);
    final cachedHandle = prefs.getString(_kAccHandle);

    if (cachedHandle != null) handle.value = cachedHandle;
    if (cached != null) linked.value = cached;
  }

  /// Record a fresh server answer and cache it for the next launch.
  static void remember(bool isLinked, String accHandle) {
    linked.value = isLinked;
    handle.value = accHandle;
    _prefs?.setBool(_kLinked, isLinked);
    _prefs?.setString(_kAccHandle, accHandle);
  }

  /// Sign-out / account deletion: drop the cached answer so the next launch
  /// never shows a stale "Linked". No caller yet — those flows are pending.
  static void forget() {
    linked.value = false;
    handle.value = '';

    _prefs?.remove(_kLinked);
    _prefs?.remove(_kAccHandle);
  }

  /// Re-reads `GET /me` and updates [linked]. null while unknown/offline.
  static Future<void> refresh() async {
    try {
      final token = await _identity.token();
      if (token == null) {
        remember(false, '');
        return;
      }
      final profile = await _avatar.load(token);
      if (profile != null) remember(profile.isLinked, profile.handle);
    } catch (_) {
      // Leave as-is on a transient failure; the gate just stays unknown.
    }
  }
}
