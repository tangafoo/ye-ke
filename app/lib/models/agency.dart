import 'dart:convert';

import 'package:byakugan/services/geo.dart';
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

  static const _directPbtByIso = <String, String>{
    'MY-14': '28493', // Dewan Bandaraya Kuala Lumpur
    'MY-15': '42427', // Labuan Corporation
    'MY-16': '28496', // Perbadanan Putrajaya
    'MY-09': '42341', // Majlis Perbandaran Kangar (Perlis)
  };

  static const _pbtParentByIso = <String, String>{
    'MY-01': '47856', // Johor
    'MY-02': '48544', // Kedah
    'MY-03': '50612', // Kelantan
    'MY-04': '28711:N', // Melaka
    'MY-05': '28733', // Negeri Sembilan
    'MY-06': '28745:N', // Pahang
    'MY-07': '42438', // Pulau Pinang (PBTs sit directly under state)
    'MY-08': '46367', // Perak
    'MY-10': '28819:N', // Selangor
    'MY-11': '48913:N', // Terengganu
    'MY-12': '28524', // Sabah
    'MY-13': '28296', // Sarawak (PBTs sit directly under state)
  };

  static GrievanceAgency? _byValue(String val) {
    for (final a in _all) {
      if (a.value == val) return a;
    }
    return null;
  }

  static List<GrievanceAgency> _pbtsInState(String iso) {
    final parent = _pbtParentByIso[iso];
    if (parent == null) return const [];

    return _all.where((a) {
      if (a.pathValues.length < 2) return false;
      if (a.pathValues[a.pathValues.length - 2] != parent) return false;

      if (iso == 'MY-07' || iso == 'MY-13') {
        final l = a.label.toLowerCase();
        if (l.contains('agama')) return false;
        return l.contains('majlis') ||
            l.contains('dewan bandaraya') ||
            l.contains('city council');
      }
      return true;
    }).toList();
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

      final selectable = value.isNotEmpty && !value.endsWith(':N');

      if (selectable) {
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

      if (children is List && children.isNotEmpty) {
        _walk(children, values, labels, level + 1, out);
      }
    }
  }

  static final _pbtNoise = RegExp(
    r'\b(majlis|bandaraya|perbandaran|perbadaran|daerah|dewan|diraja|'
    r'city|municipal|district|council|bersejarah|luar bandar|'
    r'bandaraya pelancongan)\b|\([^)]*\)',
    caseSensitive: false,
  );

  static String _coreName(String label) => label
      .toLowerCase()
      .replaceAll(_pbtNoise, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Best-effort agency for a coordinate. Returns null when we can't resolve a
  /// real boundary — the caller then asks the user to pick. Not guessing.
  static Future<GrievanceAgency?> infer(double lat, double lng) async {
    await load();
    if (_all.isEmpty) return null;

    if (!MyGeo.inMalaysia(lat, lng)) {
      return _byValue(_directPbtByIso['MY-14']!);
    }

    final place = await MyGeo.reverse(lat, lng);
    if (place == null || place.stateCode.isEmpty) return null;

    final direct = _directPbtByIso[place.stateCode];
    if (direct != null) return _byValue(direct);

    final candidates = _pbtsInState(place.stateCode);
    if (candidates.isEmpty) return null;

    for (final raw in place.localities) {
      final loc = raw.toLowerCase();

      for (final pbt in candidates) {
        if (_coreName(pbt.label) == loc) return pbt;
      }

      for (final pbt in candidates) {
        final core = _coreName(pbt.label);
        if (core.isNotEmpty && (core.contains(loc) || loc.contains(core))) {
          return pbt;
        }
      }
    }

    if (place.stateCode == "MY-07") {
      const mainland = [
        'seberang perai',
        'butterworth',
        'bukit mertajam',
        'nibong tebal',
        'kepala batas',
        'perai',
      ];
      final joined = place.localities.join(' ').toLowerCase();
      return _byValue(mainland.any(joined.contains) ? '41332' : '42371');
    }
    return null;
  }
}
