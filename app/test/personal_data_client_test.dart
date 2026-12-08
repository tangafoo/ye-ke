import 'dart:convert';

import 'package:byakugan/api/personal_data_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('load reads the full name and saved contact details', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/me/personal-data');
      expect(request.headers['Authorization'], 'Bearer yk_test');
      return http.Response(
        jsonEncode({
          'full_name': 'Aisha Rahman',
          'ic': '900101011234',
          'passport_no': null,
          'phone': '0123456789',
          'email': 'aisha@example.com',
        }),
        200,
      );
    });
    final personalData = PersonalDataClient(
      baseUrl: 'https://api.test',
      client: client,
    );

    final loaded = await personalData.load('yk_test');

    expect(loaded?.fullName, 'Aisha Rahman');
    expect(loaded?.doc.docTyp, 'NRIC');
    expect(loaded?.hasAny, isTrue);
    client.close();
  });

  test('save sends the full name to the own-scoped endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/me/personal-data');
      expect(request.headers['Authorization'], 'Bearer yk_test');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['full_name'], 'Aisha Rahman');
      expect(body['ic'], '900101011234');
      return http.Response('', 204);
    });
    final personalData = PersonalDataClient(
      baseUrl: 'https://api.test',
      client: client,
    );

    final saved = await personalData.save(
      'yk_test',
      const PersonalData(fullName: 'Aisha Rahman', ic: '900101011234'),
    );

    expect(saved, isTrue);
    client.close();
  });
}
