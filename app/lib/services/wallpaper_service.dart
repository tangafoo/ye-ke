import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/ye_ke.dart';

/// One wallpaper and the chrome that belongs to it. The border travels with
/// the picture, so swapping the background swaps the Ledger panel's edge too.
class Wallpaper {
  const Wallpaper(this.asset, this.border);

  final String asset;
  final Color border;
}

/// The profile screen's wallpaper choice. Local-only by decision: no account,
/// no DB, no sync — wipe the app and everyone is back on brick.
class WallpaperService {
  WallpaperService(this._prefs);

  static const storageKey = 'yk_wallpaper_index';

  /// Mobile art only, brick first. Desktop keeps the cement scaffold.
  static var items = [
    Wallpaper('assets/images/brick-wp.webp', YeKe.leather),
    Wallpaper('assets/images/city-wp.webp', YeKe.stand),
    Wallpaper('assets/images/sirens-wp.webp', YeKe.door),
    Wallpaper('assets/images/star-wp.webp', YeKe.astroboy),
  ];

  final SharedPreferences _prefs;

  /// A missing or stale index falls back to brick instead of pointing at an
  /// asset that isn't bundled anymore.
  int load() {
    final saved = _prefs.getInt(storageKey) ?? 0;
    return (saved >= 0 && saved < items.length) ? saved : 0;
  }

  Future<void> save(int index) => _prefs.setInt(storageKey, index);

  /// Wrap both ways so neither arrow ever dead-ends.
  int step(int index, int delta) =>
      (index + delta + items.length) % items.length;
}
