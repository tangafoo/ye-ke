import 'dart:convert';

import 'package:http/http.dart' as http;

import 'idempotency.dart';

/// The bits of `GET /me` the app actually shows: your picture and your name.
///
/// Deliberately not the photos client: `POST /photos` needs lat/lng and writes
/// a `street_images` row, which would pin your face onto the public ledger map.
/// An avatar has no location — the only record is `users.avatar_url`.
class AvatarClient {
  final String baseUrl;
  final http.Client _http;

  AvatarClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  /// null = offline or expired session. The screen's placeholder covers both.
  Future<ProfileSnapshot?> load(String token) async {
    try {
      final res = await _http
          .get(
            Uri.parse('$baseUrl/me'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final url = body['avatar_url'] as String?;
      return ProfileSnapshot(
        avatarUrl: (url == null || url.isEmpty) ? null : url,
        handle: body['handle'] as String? ?? '',
        anonName: body['anon_name'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Returns the new avatar URL, or null if the upload didn't land. Fail-soft:
  /// the old picture stays on screen and the user can just tap again.
  Future<String?> upload({
    required String token,
    required List<int> bytes,
  }) async {
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/me/avatar'))
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'X-Idempotency-Key': newUploadKey(),
        })
        ..files.add(
          http.MultipartFile.fromBytes('photo', bytes, filename: 'avatar.jpg'),
        );

      final streamed = await _http
          .send(req)
          .timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode != 201) return null;

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return json['avatar_url'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Removes the avatar. The server only clears the URL pointer (the bytes are
  /// immutable in R2), which is enough to put the app back on its placeholder.
  /// Fail-soft: false means the old picture is still there and can be retried.
  Future<bool> delete(String token) async {
    try {
      final res = await _http
          .delete(
            Uri.parse('$baseUrl/me/avatar'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }
}

/// The three `/me` fields the profile screen shows. A linked account is a
/// handle; everyone else is the two-word name the server minted at launch.
class ProfileSnapshot {
  final String? avatarUrl;
  final String handle;
  final String anonName;

  const ProfileSnapshot({this.avatarUrl, this.handle = '', this.anonName = ''});

  /// A linked row renders one line; an anonymous row renders the tag and the
  /// minted name as two separate widgets so each can be styled on its own.
  bool get isLinked => handle.isNotEmpty;

  String get handleLabel => '@$handle';
}
