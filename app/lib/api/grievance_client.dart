import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/grievance.dart';
import 'idempotency.dart';

/// Result of one grievance call. The backend returns plain-text error bodies
/// with a status code, so we map those to a typed outcome instead of throwing.
enum GrievanceError {
  none,
  unlinked, // 401 — no linked account (handle + password required)
  badRequest, // 400 — bad json or wrong OTP
  forbidden, // 403 — session belongs to another account
  gone, // 410 — session expired or already used
  validation, // 422 — SPAB re-rendered the form (token/validation)
  capped, // 429 — daily OTP or submission cap
  hostDown, // 503 — SPAB paused (shape change / captcha)
  network, // 502 / offline / timeout
}

class GrievanceResult {
  const GrievanceResult.ok(this.sessionId, this.ticketId)
    : error = GrievanceError.none,
      message = '';

  const GrievanceResult.fail(this.error, this.message)
    : sessionId = null,
      ticketId = null;

  final String? sessionId;
  final String? ticketId;
  final GrievanceError error;
  final String message;

  bool get ok => error == GrievanceError.none;
}

/// Calls `POST /grievance/begin` + `/finish` (the SISPAA OTP flow) and uploads
/// grievance photos. Same auth + idempotency shape as [AvatarClient].
class GrievanceClient {
  final String baseUrl;
  final http.Client _http;

  GrievanceClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  /// Opens a SPAB session and triggers the OTP SMS. Returns the opaque
  /// `session_id` to hold until the user types the code.
  Future<GrievanceResult> begin(String token, GrievanceDraft draft) async {
    try {
      final res = await _http
          .post(
            Uri.parse('$baseUrl/grievance/begin'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(draft.toJson()),
          )
          .timeout(const Duration(seconds: 30));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final id = body['session_id'] as String?;
        if (id == null) {
          return const GrievanceResult.fail(
            GrievanceError.network,
            'no session id',
          );
        }
        return GrievanceResult.ok(id, null);
      }
      return _fail(res);
    } catch (_) {
      return const GrievanceResult.fail(GrievanceError.network, 'offline');
    }
  }

  /// Verifies the 6-digit code and submits the form. Returns the real SISPAA
  /// `ticket_id` (ID Tiket) on success.
  Future<GrievanceResult> finish(
    String token, {
    required String sessionId,
    required String code,
  }) async {
    try {
      final res = await _http
          .post(
            Uri.parse('$baseUrl/grievance/finish'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'SessionID': sessionId, 'Code': code}),
          )
          .timeout(const Duration(seconds: 45));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return GrievanceResult.ok(null, body['ticket_id'] as String? ?? '');
      }
      return _fail(res);
    } catch (_) {
      return const GrievanceResult.fail(GrievanceError.network, 'offline');
    }
  }

  /// Uploads one grievance photo. Target endpoint `POST /grievance/photos`
  /// (separate R2 prefix `grievances/<userId>`) — the endpoint may not exist
  /// yet; returns false so the UI keeps the local preview and can retry.
  Future<bool> uploadPhoto({
    required String token,
    required String sessionId,
    required List<int> bytes,
    required String filename,
  }) async {
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/grievance/photos'))
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'X-Idempotency-Key': newUploadKey(),
          'X-Grievance-Session': sessionId,
        })
        ..files.add(
          http.MultipartFile.fromBytes('photo', bytes, filename: filename),
        );

      final streamed = await _http.send(req).timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      return res.statusCode == 201 || res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  GrievanceResult _fail(http.Response res) {
    final msg = res.body.trim();
    switch (res.statusCode) {
      case 401:
        return GrievanceResult.fail(GrievanceError.unlinked, msg);
      case 400:
        return GrievanceResult.fail(GrievanceError.badRequest, msg);
      case 403:
        return GrievanceResult.fail(GrievanceError.forbidden, msg);
      case 410:
        return GrievanceResult.fail(GrievanceError.gone, msg);
      case 422:
        return GrievanceResult.fail(GrievanceError.validation, msg);
      case 429:
        return GrievanceResult.fail(GrievanceError.capped, msg);
      case 503:
        return GrievanceResult.fail(GrievanceError.hostDown, msg);
      default:
        return GrievanceResult.fail(GrievanceError.network, msg);
    }
  }
}
