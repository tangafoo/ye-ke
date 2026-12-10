import '../config.dart';
import '../models/geo_place.dart';
import '../api/geo_client.dart';

/// Malaysia geometry for YeKe. The bbox mirrors the BE scanner's
/// (`internal/scan/region.go` MY = {0.85, 99.6, 7.4, 119.3}) so FE display and
/// BE clamping agree on the border. The BE remains the enforcement point.
class MyGeo {
  MyGeo._();

  static final _client = GeoClient(baseUrl: apiBaseUrl);

  static const minLat = 0.85;
  static const minLng = 99.6;
  static const maxLat = 7.4;
  static const maxLng = 119.3;

  /// Suria KLCC — the filing point used when outside Malaysia / no fix.
  static const suriaKlccLabel = 'Suria KLCC, Kuala Lumpur';
  static const suriaKlccLat = 3.1578;
  static const suriaKlccLng = 101.7117;

  static bool inMalaysia(double lat, double lng) =>
      lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;

  /// Best-effort street name for a coordinate (Yeke BE). Fail-soft: null on
  /// offline / timeout / rate-limit, and the caller falls back to a label.
  static Future<String?> streetName(double lat, double lng) async =>
      (await reverse(lat, lng))?.street;

  static Future<String?> areaName(double lat, double lng) async {
    final p = await reverse(lat, lng);
    if (p == null || p.area.isEmpty) return null;
    return p.area;
  }

  static Future<GeoPlace?> reverse(double lat, double lng) =>
      _client.reverse(lat, lng);
}
