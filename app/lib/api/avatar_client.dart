import 'dart:convert';

import 'package:http/http.dart' as http;

import 'idempotency.dart';

/// Your profile picture on the server.
///
/// Deliberately not the photos client: `POST /photos` needs lat/lng and writes
/// a `street_images` row, which would pin your face onto the public ledger map.
/// An avatar has no location — the only record is `users.avatar_url`.
class AvatarClient {
  final String baseUrl;
  final http.Client _http;

  AvatarClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  /// null = never uploaded (or offline) — the screen shows its placeholder.
  /// Both are the same thing to the UI, which is why they collapse here.
  Future<String?> load(String token) async {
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
      return (url == null || url.isEmpty) ? null : url;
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
}
