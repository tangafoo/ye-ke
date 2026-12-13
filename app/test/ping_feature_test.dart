import 'package:byakugan/models/ping.dart';
import 'package:byakugan/models/ping_option.dart';
import 'package:byakugan/widgets/ping_animation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ping options', () {
    test('two options, one per matchstick', () {
      expect(kPingOptions, hasLength(2));
      expect(kPingOptions.map((o) => o.id).toSet(), {'popo-ping', 'graff-ping'});
    });

    test('kinds match the server vocabulary and the label', () {
      final popo = kPingOptions.firstWhere((o) => o.id == 'popo-ping');
      final graff = kPingOptions.firstWhere((o) => o.id == 'graff-ping');

      // Server decides what it accepts; the app must speak exactly that.
      expect(popo.kind, 'activity');
      expect(graff.kind, 'graff');
      expect(popo.label, 'activity');
      expect(graff.label, 'graff');
    });

    test('every option has twelve numbered frames', () {
      for (final o in kPingOptions) {
        expect(o.frames, hasLength(12), reason: o.id);
        expect(o.frames.toSet(), hasLength(12), reason: '${o.id} has duplicates');
        for (var i = 0; i < 12; i++) {
          final suffix = '-${(i + 1).toString().padLeft(2, '0')}.webp';
          expect(o.frames[i].endsWith(suffix), isTrue, reason: o.frames[i]);
        }
      }
    });
  });

  group('ping payload', () {
    test('carries area, photo and ribbon', () {
      final p = Ping.fromJson({
        'id': 'p1',
        'kind': 'graff',
        'lat': 3.1665,
        'lng': 101.6575,
        'area': 'Mont Kiara',
        'image_url': 'https://media/a.jpg',
        'thumb_url': 'https://media/t.jpg',
        'friendship_id': 'f1',
        'created_at': '2026-12-13T10:00:00Z',
        'mine': true,
      });

      expect(p.id, 'p1');
      expect(p.kind, 'graff');
      expect(p.area, 'Mont Kiara');
      expect(p.imageUrl, 'https://media/a.jpg');
      expect(p.thumbUrl, 'https://media/t.jpg');
      expect(p.friendshipId, 'f1');
      expect(p.mine, isTrue);
      expect(p.createdAt.isUtc, isTrue);
    });

    test('missing optional fields do not throw', () {
      final p = Ping.fromJson({
        'id': 'p2',
        'kind': 'activity',
        'lat': 3,
        'lng': 101,
      });

      expect(p.area, '');
      expect(p.imageUrl, '');
      expect(p.friendshipId, isNull);
      expect(p.mine, isFalse);
    });
  });

  testWidgets('frame index wraps instead of overflowing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PingFrame(
          frames: kPingOptions.first.frames,
          index: 12,
          size: 40,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
