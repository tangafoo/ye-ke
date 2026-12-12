import 'dart:convert';

import 'package:byakugan/models/friend_request.dart';
import 'package:http/http.dart' as http;

class FriendClient {
  FriendClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Future<List<FriendRequest>?> pending(String token) async {
    try {
      final res = await _http
          .get(
            Uri.parse('$baseUrl/friend-requests'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final list = body['requests'] as List<dynamic>? ?? const [];

      return [
        for (final j in list) FriendRequest.fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      return null;
    }
  }

  Future<bool> accept(String token, String id) =>
      _post(token, '/make-friend/$id/accept');

  Future<bool> decline(String token, String id) =>
      _post(token, '/make-friend/$id/decline');

  Future<bool> dismiss(String token, String id) =>
      _post(token, '/make-friend/$id/dismiss');

  Future<bool> _post(String token, String path) async {
    try {
      final res = await _http
          .post(
            Uri.parse("$baseUrl$path"),
            headers: {"Authorization": 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
