import 'dart:convert';

import 'package:http/http.dart' as http;

class GeoPlace {
  const GeoPlace({
    this.street,
    required this.stateCode,
    required this.state,
    required this.localities,
  });

  final String? street;
  final String stateCode;
  final String state;
  final List<String> localities;
}

/// Malaysia geometry for the grievance flow. The bbox mirrors the BE scanner's
/// (`internal/scan/region.go` MY = {0.85, 99.6, 7.4, 119.3}) so FE display and
/// BE clamping agree on the border. The BE remains the enforcement point.
class MyGeo {
  MyGeo._();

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

  /// Best-effort street name for a coordinate (Nominatim). Fail-soft: null on
  /// offline / timeout / rate-limit, and the caller falls back to a label.
  static Future<String?> streetName(double lat, double lng) async =>
      (await reverse(lat, lng))?.street;

  static Future<GeoPlace?> reverse(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&zoom=18&addressdetails=1',
      );
      final res = await http
          .get(
            uri,
            headers: {'User-Agent': 'YeKe/1.0', 'Accept-Language': 'en'},
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final addr = (body['address'] as Map<String, dynamic>?) ?? {};

      final road = addr['road'] ?? addr['pedestrian'] ?? addr['suburb'];
      final city = addr['city'] ?? addr['town'] ?? addr['state'];
      final street = road != null
          ? (city != null ? '$road, $city' : road as String)
          : (body['display_name'] as String?)?.split(',').first.trim();

      final localities =
          [
                addr['city'],
                addr['town'],
                addr['municipality'],
                addr['city_district'],
                addr['suburb'],
                addr['district'],
                addr['county'],
              ]
              .whereType<String>()
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();

      return GeoPlace(
        street: street,
        stateCode: (addr['ISO3166-2-lvl4'] as String? ?? '').toUpperCase(),
        state: (addr['state'] as String? ?? '').trim(),
        localities: localities,
      );
    } catch (_) {
      return null;
    }
  }
}
