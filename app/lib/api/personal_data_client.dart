import 'dart:convert';

import 'package:http/http.dart' as http;

/// The saved complainant identity block (grievance pre-fill). Null field = not
/// saved. PII: only ever fetched from the own-scoped `/me/personal-data`.
class PersonalData {
  const PersonalData({
    this.fullName,
    this.ic,
    this.passportNo,
    this.phone,
    this.email,
  });

  final String? fullName;
  final String? ic;
  final String? passportNo;
  final String? phone;
  final String? email;

  bool get hasAny =>
      fullName != null ||
      ic != null ||
      passportNo != null ||
      phone != null ||
      email != null;

  /// The doc type + number to pre-fill, derived from whichever id is saved.
  ({String docTyp, String docNo}) get doc {
    if (ic != null && ic!.isNotEmpty) return (docTyp: 'NRIC', docNo: ic!);
    if (passportNo != null && passportNo!.isNotEmpty) {
      return (docTyp: 'PASS', docNo: passportNo!);
    }
    return (docTyp: 'NRIC', docNo: '');
  }

  static PersonalData fromJson(Map<String, dynamic> j) => PersonalData(
    fullName: j['full_name'] as String?,
    ic: j['ic'] as String?,
    passportNo: j['passport_no'] as String?,
    phone: j['phone'] as String?,
    email: j['email'] as String?,
  );
}

class PersonalDataClient {
  final String baseUrl;
  final http.Client _http;

  PersonalDataClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  Future<PersonalData?> load(String token) async {
    try {
      final res = await _http
          .get(
            Uri.parse('$baseUrl/me/personal-data'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      return PersonalData.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> save(String token, PersonalData p) async {
    try {
      final res = await _http
          .post(
            Uri.parse('$baseUrl/me/personal-data'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'full_name': p.fullName ?? '',
              'ic': p.ic ?? '',
              'passport_no': p.passportNo ?? '',
              'phone': p.phone ?? '',
              'email': p.email ?? '',
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<bool> remove(String token) async {
    try {
      final res = await _http
          .delete(
            Uri.parse('$baseUrl/me/personal-data'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }
}
