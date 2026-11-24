import 'package:byakugan/services/wallpaper_service.dart';
import 'package:byakugan/theme/ye_ke.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('everyone starts on brick', () async {
    final service = WallpaperService(await SharedPreferences.getInstance());

    expect(service.load(), 0);
    expect(WallpaperService.items.first.asset, 'assets/images/brick-wp.webp');
    expect(WallpaperService.items.length, 4);
  });

  test('each wallpaper carries its own Saved border colour', () {
    expect(WallpaperService.items[0].border, YeKe.leather); // brick
    expect(WallpaperService.items[1].border, YeKe.stand); // city
    expect(WallpaperService.items[2].border, YeKe.door); // sirens
    expect(WallpaperService.items[3].border, YeKe.astroboy); // star
  });

  test('a saved choice survives a new service instance', () async {
    final prefs = await SharedPreferences.getInstance();
    await WallpaperService(prefs).save(2);

    final reloaded = WallpaperService(await SharedPreferences.getInstance());
    expect(reloaded.load(), 2);
    expect(
      WallpaperService.items[reloaded.load()].asset,
      'assets/images/sirens-wp.webp',
    );
  });

  test('arrows wrap in both directions', () async {
    final service = WallpaperService(await SharedPreferences.getInstance());
    final last = WallpaperService.items.length - 1;

    expect(service.step(0, -1), last);
    expect(service.step(last, 1), 0);
    expect(service.step(1, 1), 2);
  });

  test(
    'a stale index falls back to brick instead of a missing asset',
    () async {
      SharedPreferences.setMockInitialValues({WallpaperService.storageKey: 99});
      final service = WallpaperService(await SharedPreferences.getInstance());

      expect(service.load(), 0);
    },
  );
}
