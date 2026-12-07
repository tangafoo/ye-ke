import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/ye_ke.dart';

/// One wallpaper and the chrome that belongs to it. The border travels with
/// the picture, so swapping the background swaps the Saved panel's edge too.
class Wallpaper {
  const Wallpaper(this.asset, this.border, this.name);

  final String asset;
  final Color border;
  final String name;
}

/// The profile screen's wallpaper choice. Local-only by decision: no account,
/// no DB, no sync — wipe the app and everyone is back on brick.
class WallpaperService {
  WallpaperService(this._prefs);

  /// Initialized once at startup (StartupGate already awaits prefs), so the
  /// profile restores its choice synchronously — no flash of the default art.
  static WallpaperService? _instance;
  static WallpaperService get instance => _instance!;
  static void init(SharedPreferences prefs) =>
      _instance = WallpaperService(prefs);

  static const storageKey = 'yk_wallpaper_index';
  static const deskStorageKey = 'yk_desk_wallpaper_index';

  /// Mobile art, brick first.
  static var items = [
    Wallpaper('assets/images/brick-wp.webp', YeKe.leather, 'Bricks'),
    Wallpaper('assets/images/city-wp.webp', YeKe.stand, 'Riso'),
    Wallpaper('assets/images/sirens-wp.webp', YeKe.door, 'Sirens'),
    Wallpaper(
      'assets/images/star-wp.webp',
      YeKe.astroboy,
      'Cant Stop Twinkling',
    ),
  ];

  /// Desktop gets its own landscape set. Same local-only rule: no account, no
  /// DB, no sync — wipe the app and both platforms start on their first art.
  static var deskItems = [
    Wallpaper('assets/images/desk-brain.webp', YeKe.mussandea, 'Brain'),
    Wallpaper('assets/images/desk-cat-collage.webp', YeKe.rotom, 'Cat Collage'),
    Wallpaper(
      'assets/images/desk-glitchy-star.webp',
      YeKe.oddish,
      'Green Screen',
    ),
    Wallpaper('assets/images/desk-goldfishy.webp', YeKe.stand, 'Goldfishy'),
    Wallpaper('assets/images/desk-new-univ.webp', YeKe.door, 'Sirens'),
    Wallpaper('assets/images/desk-thermal-fishy.webp', YeKe.glow, 'Heatmap'),
  ];

  static List<Wallpaper> forPlatform(bool desktop) =>
      desktop ? deskItems : items;

  final SharedPreferences _prefs;

  /// A missing or stale index falls back to the first picture instead of
  /// pointing at an asset that isn't bundled anymore. Mobile and desktop keep
  /// separate choices — the same app can run at both widths.
  int load({bool desktop = false}) {
    final list = forPlatform(desktop);
    final saved = _prefs.getInt(desktop ? deskStorageKey : storageKey) ?? 0;
    return (saved >= 0 && saved < list.length) ? saved : 0;
  }

  Future<void> save(int index, {bool desktop = false}) =>
      _prefs.setInt(desktop ? deskStorageKey : storageKey, index);

  /// Wrap both ways so neither arrow ever dead-ends.
  int step(int index, int delta, {bool desktop = false}) {
    final length = forPlatform(desktop).length;
    return (index + delta + length) % length;
  }
}
