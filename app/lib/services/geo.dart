import 'dart:convert';

import 'package:http/http.dart' as http;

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
  static Future<String?> streetName(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&zoom=18&addressdetails=1',
      );
      final res = await http.get(uri, headers: {
        'User-Agent': 'YeKe/1.0 (grievance location display)',
        'Accept-Language': 'en',
      }).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final addr = (body['address'] as Map<String, dynamic>?) ?? {};
      final road = addr['road'] ?? addr['pedestrian'] ?? addr['suburb'];
      final city = addr['city'] ?? addr['town'] ?? addr['state'];
      if (road != null) {
        return city != null ? '$road, $city' : road as String;
      }
      final display = body['display_name'] as String?;
      return display?.split(',').first.trim();
    } catch (_) {
      return null;
    }
  }
}
