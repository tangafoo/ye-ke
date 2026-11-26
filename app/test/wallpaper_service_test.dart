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

  test('desktop has its own six wallpapers, starting at the brain', () {
    expect(WallpaperService.deskItems.length, 6);
    expect(
      WallpaperService.deskItems.first.asset,
      'assets/images/desk-brain.webp',
    );
    expect(WallpaperService.deskItems[1].border, YeKe.rotom); // cat collage
    expect(WallpaperService.deskItems[2].border, YeKe.oddish); // glitchy star
    expect(WallpaperService.deskItems[3].border, YeKe.stand); // goldfish
    expect(WallpaperService.deskItems[4].border, YeKe.door); // new univ
    expect(WallpaperService.deskItems[5].border, YeKe.glow); // thermal fish
  });

  test('desktop and mobile keep separate saved choices', () async {
    final prefs = await SharedPreferences.getInstance();
    final service = WallpaperService(prefs);
    await service.save(1);
    await service.save(4, desktop: true);

    final reloaded = WallpaperService(await SharedPreferences.getInstance());
    expect(reloaded.load(), 1);
    expect(reloaded.load(desktop: true), 4);
    expect(
      WallpaperService.forPlatform(true)[reloaded.load(desktop: true)].asset,
      'assets/images/desk-new-univ.webp',
    );
  });

  test('desktop arrows wrap over six, not four', () async {
    final service = WallpaperService(await SharedPreferences.getInstance());

    expect(service.step(0, -1, desktop: true), 5);
    expect(service.step(5, 1, desktop: true), 0);
    expect(service.step(2, 1, desktop: true), 3);
  });

  test('a stale desktop index falls back to the first desk art', () async {
    SharedPreferences.setMockInitialValues({
      WallpaperService.deskStorageKey: 99,
    });
    final service = WallpaperService(await SharedPreferences.getInstance());

    expect(service.load(desktop: true), 0);
  });
}
