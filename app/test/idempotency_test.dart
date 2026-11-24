import 'package:byakugan/api/idempotency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keys fit the server regex', () {
    const serverRule = r'^[A-Za-z0-9_-]{8,64}$';
    for (var i = 0; i < 100; i++) {
      expect(newUploadKey(), matches(RegExp(serverRule)));
    }
  });

  test('keys are 32 lowercase hex chars', () {
    expect(newUploadKey(), matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('100 keys never collide', () {
    final keys = {for (var i = 0; i < 100; i++) newUploadKey()};
    expect(keys.length, 100);
  });
}
