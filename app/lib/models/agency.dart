import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// One selectable SISPAA target agency (a leaf of the "Agensi" cascade).
///
/// Submitting a grievance needs more than the leaf: the form round-trips every
/// level (`cpTarget1..N`), the comma-joined id path (`cpTargetOri`) and the
/// resolved id (`cpTarget`). This model keeps the value path so the client can
/// rebuild all three without a second lookup.
class GrievanceAgency {
  GrievanceAgency({
    required this.value,
    required this.label,
    required this.pathValues,
    required this.pathLabels,
    required this.level,
  });

  /// Raw option value, e.g. `44261:N`. The `:N`/`:S` suffix is stripped for the
  /// resolved id but kept in the path (the browser sends it verbatim).
  final String value;
  final String label;

  /// Ancestor values from root down to and including this node.
  final List<String> pathValues;
  final List<String> pathLabels;
  final int level;

  /// `cpTarget` — the resolved target id (suffix stripped), as the JS sets it.
  String get targetId => value.split(':').first;

  /// `cpTargetOri` — the comma-joined value path, as the JS sets it.
  String get targetOri => pathValues.join(',');

  /// `cpTargetDisp` — the human label the ledger stores as `municipal`.
  String get municipal => label;

  /// `cpTarget1..N` — one entry per level, matching the rendered selects.
  Map<String, String> get cascade {
    final m = <String, String>{};
    for (var i = 0; i < pathValues.length; i++) {
      m['cpTarget${i + 1}'] = pathValues[i];
    }
    return m;
  }
}

/// Loads the SISPAA target tree (bundled asset) and resolves an agency for a
/// location. `infer` is a deliberate seam: until real boundary/reverse-geocode
/// data is wired, it returns null and callers fall back to a manual pick — we
/// fail soft rather than route a complaint to the wrong agency.
class AgencyResolver {
  AgencyResolver._();

  static List<GrievanceAgency> _all = [];
  static bool _loaded = false;

  static const _asset = 'assets/data/sispaa_targets.json';

  /// Every selectable leaf, flattened. Used by the manual picker.
  static List<GrievanceAgency> get all => _all;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await rootBundle.loadString(_asset);
      final decoded = jsonDecode(raw);
      final out = <GrievanceAgency>[];
      if (decoded is List) {
        _walk(decoded, const [], const [], 1, out);
      }
      _all = out;
    } catch (_) {
      // Asset not bundled yet (or malformed) — leave empty, manual pick shows
      // an honest "no agencies loaded" and inference stays off.
      _all = [];
    }
    _loaded = true;
  }

  static void _walk(
    List<dynamic> nodes,
    List<String> parentValues,
    List<String> parentLabels,
    int level,
    List<GrievanceAgency> out,
  ) {
    for (final n in nodes) {
      if (n is! Map<String, dynamic>) continue;
      final value = (n['value'] ?? '') as String;
      final label = (n['label'] ?? '') as String;
      final children = n['children'];
      final values = [...parentValues, value];
      final labels = [...parentLabels, label];

      if (children is List && children.isNotEmpty) {
        _walk(children, values, labels, level + 1, out);
      } else {
        out.add(
          GrievanceAgency(
            value: value,
            label: label,
            pathValues: values,
            pathLabels: labels,
            level: level,
          ),
        );
      }
    }
  }

  /// Best-effort agency for a coordinate. Returns null when we can't resolve a
  /// real boundary — the caller then asks the user to pick. Not guessing.
  static Future<GrievanceAgency?> infer(double lat, double lng) async {
    await load();
    // TODO(data): match lat/lng -> state/district -> the target whose
    // pathLabels contain that district. Needs boundary/reverse-geocode data.
    return null;
  }
}
