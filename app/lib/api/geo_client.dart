import 'dart:convert';

import '../models/geo_place.dart';
import 'package:http/http.dart' as http;

class GeoClient {
  GeoClient({required this.baseUrl, http.Client? client})
    : _http = client ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  final Map<String, GeoPlace?> _memo = {};

  Future<GeoPlace?> reverse(double lat, double lng) async {
    final key = '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';
    if (_memo.containsKey(key)) return _memo[key];

    final uri = Uri.parse(
      '$baseUrl/geo/reverse',
    ).replace(queryParameters: {'lat': '$lat', 'lng': '$lng'});

    try {
      final res = await _http.get(uri).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;

      final place = GeoPlace.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>,
      );
      return _memo[key] = (place.street == null && place.area.isEmpty)
          ? null
          : place;
    } catch (_) {
      return null;
    }
  }
}
