import 'dart:convert';

import 'package:byakugan/api/avatar_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('load', () {
    test('a first-time account has no avatar', () async {
      final client = MockClient(
        (_) async =>
            http.Response(jsonEncode({'id': 'u1', 'avatar_url': ''}), 200),
      );
      final avatars = AvatarClient(baseUrl: 'http://api.test', client: client);

      expect(await avatars.load('yk_secret'), isNull);
      client.close();
    });

    test('the stored url comes back unchanged', () async {
      const url = 'https://img.test/avatar/u1/key_256.jpg';
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/me');
        expect(request.headers['Authorization'], 'Bearer yk_secret');
        return http.Response(jsonEncode({'avatar_url': url}), 200);
      });
      final avatars = AvatarClient(baseUrl: 'http://api.test', client: client);

      expect(await avatars.load('yk_secret'), url);
      client.close();
    });

    test('an expired session leaves the placeholder up', () async {
      final client = MockClient((_) async => http.Response('', 401));
      final avatars = AvatarClient(baseUrl: 'http://api.test', client: client);

      expect(await avatars.load('yk_secret'), isNull);
      client.close();
    });
  });

  group('upload', () {
    test('posts bytes under photo with a safe idempotency key', () async {
      const url = 'https://img.test/avatar/u1/new_256.jpg';
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'avatar_url': url}), 201);
      });
      final avatars = AvatarClient(baseUrl: 'http://api.test', client: client);

      final got = await avatars.upload(
        token: 'yk_secret',
        bytes: [0xFF, 0xD8, 0xFF],
      );

      expect(got, url);
      expect(captured.method, 'POST');
      expect(captured.url.path, '/me/avatar');
      expect(captured.headers['Authorization'], 'Bearer yk_secret');
      expect(
        captured.headers['X-Idempotency-Key'],
        matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')),
      );
      final body = latin1.decode(captured.bodyBytes);
      expect(body, contains('name="photo"'));
      expect(body, contains('filename="avatar.jpg"'));
      client.close();
    });

    test('a rejected image returns null instead of throwing', () async {
      final client = MockClient((_) async => http.Response('only JPEG', 415));
      final avatars = AvatarClient(baseUrl: 'http://api.test', client: client);

      expect(
        await avatars.upload(token: 'yk_secret', bytes: [1, 2, 3]),
        isNull,
      );
      client.close();
    });
  });
}
