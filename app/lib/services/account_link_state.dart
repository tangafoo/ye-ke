import 'package:flutter/widgets.dart';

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

  static final _avatar = AvatarClient(baseUrl: apiBaseUrl);
  static final _identity = IdentityService();

  static bool get isLinked => linked.value == true;

  /// Re-reads `GET /me` and updates [linked]. null while unknown/offline.
  static Future<void> refresh() async {
    try {
      final token = await _identity.token();
      if (token == null) {
        linked.value = false;
        return;
      }
      final profile = await _avatar.load(token);
      linked.value = profile?.isLinked ?? linked.value;
    } catch (_) {
      // Leave as-is on a transient failure; the gate just stays unknown.
    }
  }
}
