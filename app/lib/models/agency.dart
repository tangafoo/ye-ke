import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../services/geo.dart';
import 'grievance.dart';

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
    this.english,
  });

  /// Raw option value, e.g. `44261:N`. The `:N`/`:S` suffix is stripped for the
  /// resolved id but kept in the path (the browser sends it verbatim).
  final String value;

  /// SISPAA's own label, verbatim — mostly Malay. Sent as `cpTargetDisp`.
  final String label;

  /// English name for display; null when unknown (falls back to [label]).
  final String? english;

  /// What the UI shows as the primary name — English first, never Malay when
  /// a translation is known.
  String get displayName => english ?? label;

  /// Ancestor values from root down to and including this node.
  final List<String> pathValues;
  final List<String> pathLabels;
  final int level;

  GrievanceAgency withEnglish(String name) => GrievanceAgency(
    value: value,
    label: label,
    pathValues: pathValues,
    pathLabels: pathLabels,
    level: level,
    english: name,
  );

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
/// location. `infer` returns null when it can't resolve a real match — callers
/// fail soft rather than route a complaint to the wrong agency. There is no
/// agency picker by design: the tree is an internal lookup, never a list to
/// hand the user.
class AgencyResolver {
  AgencyResolver._();

  static List<GrievanceAgency> _all = [];
  static bool _loaded = false;

  static const _asset = 'assets/data/sispaa_targets.json';

  /// Every selectable node, flattened — for internal lookups, not display.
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
      // Asset not bundled yet (or malformed) — leave empty so inference
      // resolves nothing and the caller fails soft.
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

  static const _stateNameByIso = <String, String>{
    'MY-01': 'johor',
    'MY-02': 'kedah',
    'MY-03': 'kelantan',
    'MY-04': 'melaka',
    'MY-05': 'negeri sembilan',
    'MY-06': 'pahang',
    'MY-07': 'pulau pinang',
    'MY-08': 'perak',
    'MY-09': 'perlis',
    'MY-10': 'selangor',
    'MY-11': 'terengganu',
    'MY-12': 'sabah',
    'MY-13': 'sarawak',
    'MY-14': 'kuala lumpur',
    'MY-15': 'labuan',
    'MY-16': 'putrajaya',
  };

  static const _pdtParentByIso = <String, String>{
    'MY-02': '48545', // Kedah
    'MY-04': '44534', // Melaka
    'MY-05': '28736', // Negeri Sembilan
    'MY-06': '28748:N', // Pahang
    'MY-08': '46366', // Perak
    'MY-10': '28823:N', // Selangor
    'MY-11': '28805', // Terengganu
  };

  static const _sukByIso = <String, String>{
    'MY-01': '48175', // Pejabat Setiausaha Kerajaan Johor
    'MY-02': '28681', // Pejabat Setiausaha Kerajaan Negeri (Kedah)
    'MY-03': '28694', // Pejabat Setiausaha Kerajaan Negeri (Kelantan)
    'MY-04': '44288', // Pejabat Setiausaha Kerajaan Negeri Melaka
    'MY-05': '28738', // Negeri Sembilan State Secretariat Office
    'MY-06': '28750', // Pejabat Setiausaha Kerajaan Negeri Pahang
    'MY-07': '28768', // Setiausaha Kerajaan Negeri (Pulau Pinang)
    'MY-08': '28305', // Pentadbiran Setiausaha Kerajaan Negeri Perak
    'MY-09': '28793', // Pejabat Setiausaha Kerajaan Negeri Perlis
    'MY-10': '28814', // SELANGOR STATE GOVERMENT ADMINISTRATION
    'MY-11': '47617', // Pejabat Setiausaha Kerajaan Terengganu
    'MY-12': '28947', // Pejabat Setiausaha Kerajaan Negeri (Sabah)
    'MY-13': '28830', // Setiausaha Kerajaan Negeri Sarawak
  };

  /// Sabah and Sarawak run their own state public works (under the state
  /// government), not a branch of the federal JKR — so the federal "Negeri"
  /// container omits them. Point straight at the state JKR instead of falling
  /// back to federal headquarters.
  static const _jkrSabahSarawak = <String, String>{
    'MY-12': '41317', // Jabatan Kerja Raya Sabah
    'MY-13': '44749', // Jabatan Kerja Raya Sarawak
  };

  static GrievanceAgency? _stateBranch(
    String parentVal,
    String iso,
    String fallbackVal,
  ) {
    final stateName = _stateNameByIso[iso];
    if (stateName != null) {
      for (final a in _all) {
        if (a.pathValues.length >= 2 &&
            a.pathValues[a.pathValues.length - 2] == parentVal &&
            a.label.toLowerCase().contains(stateName)) {
          return a;
        }
      }
    }
    return _byValue(fallbackVal);
  }

  static GrievanceAgency? _pdtInState(String iso, List<String> localities) {
    final parent = _pdtParentByIso[iso];
    if (parent == null) return null;
    final pdts = _all.where(
      (a) =>
          a.pathValues.length >= 2 &&
          a.pathValues[a.pathValues.length - 2] == parent,
    );
    for (final loc in localities) {
      final l = loc.toLowerCase();
      for (final p in pdts) {
        if (p.label.toLowerCase().contains(l)) return p;
      }
    }
    return pdts.isNotEmpty ? pdts.first : null;
  }

  static GrievanceAgency? _resolveRole(
    AgencyRole role,
    String iso,
    List<String> localities,
    GrievanceAgency? pbt,
  ) {
    switch (role) {
      case AgencyRole.pbt:
        return pbt;
      case AgencyRole.jkr:
        final jkrOverride = _jkrSabahSarawak[iso];
        if (jkrOverride != null) return _byValue(jkrOverride);
        return _stateBranch('50396', iso, '28245');
      case AgencyRole.jps:
        return _stateBranch('28518', iso, '46317');
      case AgencyRole.llm:
        return _byValue('28246');
      case AgencyRole.jas:
        return _stateBranch('57303', iso, '56013');
      case AgencyRole.swcorp:
        return _byValue('43162');
      case AgencyRole.apad:
        return _byValue('28507');
      case AgencyRole.rac:
        return _byValue('28413');
      case AgencyRole.motLand:
        return _byValue('43232');
      case AgencyRole.jpj:
        return _stateBranch('28406', iso, '28406');
      case AgencyRole.bkkm:
        return _byValue('43401');
      case AgencyRole.jkn:
        return _stateBranch('28487', iso, '28487');
      case AgencyRole.moe:
        return _byValue('28316');
      case AgencyRole.pos:
        return _byValue('28269');
      case AgencyRole.jbpm:
        return _stateBranch('28235', iso, '28235');
      case AgencyRole.rela:
        return _byValue('44958');
      case AgencyRole.jim:
        return _byValue('28230');
      case AgencyRole.prasarana:
        return _byValue('50421');
      case AgencyRole.pdt:
        return _pdtInState(iso, localities);
      case AgencyRole.stateSuk:
        final id = _sukByIso[iso];
        return id != null ? _byValue(id) : (pbt ?? _byValue('28325'));
    }
  }

  static GrievanceAgency? _inferFromPlace(
    bool inMy,
    String iso,
    List<String> localities,
  ) {
    if (!inMy) return _byValue(_directPbtByIso['MY-14']!);
    if (iso.isEmpty) return null;

    final direct = _directPbtByIso[iso];
    if (direct != null) return _byValue(direct);

    final candidates = _pbtsInState(iso);
    if (candidates.isEmpty) return null;

    for (final raw in localities) {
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

    if (iso == 'MY-07') {
      const mainland = [
        'seberang perai',
        'butterworth',
        'bukit mertajam',
        'nibong tebal',
        'kepala batas',
        'perai',
      ];
      final joined = localities.join(' ').toLowerCase();
      return _byValue(mainland.any(joined.contains) ? '41332' : '42371');
    }

    return null;
  }

  /// English names for fixed SISPAA ids that can't be derived from their
  /// Malay label (also the headquarters fallbacks of the state-scoped bodies).
  static const _englishByValue = <String, String>{
    '28493': 'Kuala Lumpur City Hall (DBKL)',
    '42427': 'Labuan Corporation',
    '28496': 'Putrajaya Corporation',
    '42341': 'Kangar Municipal Council',
    '42371': 'Penang Island City Council (MBPP)',
    '41332': 'Seberang Perai City Council (MBSP)',
    '28637': 'Langkawi Tourism City Council (MPLBP)',
    '28245': 'Public Works Department (JKR) — headquarters',
    '46317': 'Department of Irrigation and Drainage (JPS) — headquarters',
    '56013': 'Department of Environment (JAS) — headquarters',
    '28406': 'Road Transport Department (JPJ) — headquarters',
    '28487': 'State Health Department (JKN) — headquarters',
    '28235': 'Fire and Rescue Department of Malaysia (JBPM) — headquarters',
    '28325': 'Federal Territories Department',
  };

  static const _roleEnglish = <AgencyRole, String>{
    AgencyRole.pbt: 'Local Council',
    AgencyRole.jkr: 'Public Works Department (JKR)',
    AgencyRole.jps: 'Department of Irrigation and Drainage (JPS)',
    AgencyRole.llm: 'Malaysian Highway Authority (LLM)',
    AgencyRole.jas: 'Department of Environment (JAS)',
    AgencyRole.swcorp:
        'Solid Waste Management and Public Cleansing Corporation (SWCorp)',
    AgencyRole.apad: 'Land Public Transport Agency (APAD)',
    AgencyRole.rac: 'Railway Assets Corporation (RAC)',
    AgencyRole.motLand: 'Ministry of Transport — Land Transport Division',
    AgencyRole.jpj: 'Road Transport Department (JPJ)',
    AgencyRole.bkkm:
        'Ministry of Health — Food Safety and Quality Programme (BKKM)',
    AgencyRole.jkn: 'State Health Department (JKN)',
    AgencyRole.moe: 'Ministry of Education',
    AgencyRole.pos: 'Pos Malaysia',
    AgencyRole.jbpm: 'Fire and Rescue Department of Malaysia (JBPM)',
    AgencyRole.rela: "People's Volunteer Corps (RELA)",
    AgencyRole.jim: 'Immigration Department of Malaysia (JIM)',
    AgencyRole.pdt: 'District and Land Office (PDT)',
    AgencyRole.stateSuk: 'State Secretariat Office (SUK)',
    AgencyRole.prasarana: 'Rapid KL / Bus Berhad',
  };

  /// Bodies we resolve to the user's state branch — the English name carries it.
  static const _stateScopedRoles = <AgencyRole>{
    AgencyRole.jkr,
    AgencyRole.jps,
    AgencyRole.jas,
    AgencyRole.jpj,
    AgencyRole.jkn,
    AgencyRole.jbpm,
  };

  static const _stateEnglishByIso = <String, String>{
    'MY-01': 'Johor',
    'MY-02': 'Kedah',
    'MY-03': 'Kelantan',
    'MY-04': 'Melaka',
    'MY-05': 'Negeri Sembilan',
    'MY-06': 'Pahang',
    'MY-07': 'Penang',
    'MY-08': 'Perak',
    'MY-09': 'Perlis',
    'MY-10': 'Selangor',
    'MY-11': 'Terengganu',
    'MY-12': 'Sabah',
    'MY-13': 'Sarawak',
    'MY-14': 'Kuala Lumpur',
    'MY-15': 'Labuan',
    'MY-16': 'Putrajaya',
  };

  /// Tidies casing: "Ipoh city Council" → "Ipoh City Council",
  /// "PORT DICKSON MUNICIPAL COUNCIL" → "Port Dickson Municipal Council".
  /// Connectors stay lowercase and acronyms (`MBPP`) are left alone.
  static const _connectors = {'and', 'of', 'dan'};

  static String _titleCase(String s) {
    final shouty = s.toUpperCase() == s;
    return s
        .split(RegExp(r'\s+'))
        .map((w) {
          if (w.isEmpty) return w;
          final lower = w.toLowerCase();
          if (_connectors.contains(lower)) return lower;
          final cap = '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
          if (shouty) return w.startsWith('(') ? w : cap;
          final isLower = w == lower;
          return isLower ? cap : w; // acronyms & already-cased words stay
        })
        .join(' ');
  }

  /// "Majlis Bandaraya Petaling Jaya" → "Petaling Jaya City Council".
  static String _englishCouncil(String label) {
    final s = label.trim();
    if (RegExp(
      r'council|corporation|city hall',
      caseSensitive: false,
    ).hasMatch(s)) {
      return _titleCase(s);
    }
    final m = RegExp(
      r'^Majlis\s+(Bandaraya|Perbandaran|Perbadaran|Daerah)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(s);
    if (m == null) return s;
    final suffix = switch (m[1]!.toLowerCase()) {
      'bandaraya' => 'City Council',
      'daerah' => 'District Council',
      _ => 'Municipal Council',
    };
    return '${m[2]} $suffix';
  }

  /// "Pejabat Daerah dan Tanah Bera" → "District and Land Office (PDT) — Bera".
  static String _englishPdt(String label) {
    final s = label.trim();
    if (s.toLowerCase().contains('district and land office')) {
      return _titleCase(s);
    }
    final place = s.replaceFirst(
      RegExp(
        r'^Pejabat(-Pejabat)?\s+Daerah\s+(dan|Dan)\s+Tanah\s+',
        caseSensitive: false,
      ),
      '',
    );
    return 'District and Land Office (PDT) — $place';
  }

  /// English display name for a resolved agency in [role] at state [iso].
  static String englishFor(AgencyRole role, GrievanceAgency a, String iso) {
    final fixed = _englishByValue[a.value];
    if (fixed != null) return fixed;

    final base = _roleEnglish[role]!;
    switch (role) {
      case AgencyRole.pbt:
        return _englishCouncil(a.label);
      case AgencyRole.pdt:
        return _englishPdt(a.label);
      case AgencyRole.stateSuk:
        final st = _stateEnglishByIso[iso];
        return st == null ? base : '$base — $st';
      default:
        if (_stateScopedRoles.contains(role)) {
          final st = _stateEnglishByIso[iso];
          if (st != null) return '$base — $st';
        }
        return base;
    }
  }

  static GrievanceAgency? _withEnglish(
    AgencyRole role,
    GrievanceAgency? a,
    String iso,
  ) => a?.withEnglish(englishFor(role, a, iso));

  /// Distiller 1: resolves the local council (PBT) for a coordinate.
  static Future<GrievanceAgency?> infer(double lat, double lng) async {
    await load();
    if (_all.isEmpty) return null;

    final inMy = MyGeo.inMalaysia(lat, lng);
    if (!inMy) {
      return _withEnglish(
        AgencyRole.pbt,
        _byValue(_directPbtByIso['MY-14']!),
        'MY-14',
      );
    }

    final place = await MyGeo.reverse(lat, lng);
    if (place == null) return null;
    return _withEnglish(
      AgencyRole.pbt,
      _inferFromPlace(true, place.stateCode, place.localities),
      place.stateCode,
    );
  }

  /// Distiller 1 + 2: resolves a menu option's ordered agency list (index 0 is
  /// pre-selected by default; the rest populate the report screen checkboxes).
  static Future<List<GrievanceAgency>> resolveForSubject(
    GrievanceSubject subject,
    double lat,
    double lng,
  ) async {
    await load();
    if (_all.isEmpty) return const [];

    final inMy = MyGeo.inMalaysia(lat, lng);
    final place = inMy ? await MyGeo.reverse(lat, lng) : null;
    final iso = inMy ? (place?.stateCode ?? '') : 'MY-14';
    final localities = place?.localities ?? const <String>[];
    return resolveForPlace(
      subject,
      inMalaysia: inMy,
      stateCode: iso,
      localities: localities,
    );
  }

  /// Pure resolution step (no network) — used by [resolveForSubject] and tests.
  static List<GrievanceAgency> resolveForPlace(
    GrievanceSubject subject, {
    required bool inMalaysia,
    required String stateCode,
    List<String> localities = const [],
  }) {
    if (_all.isEmpty) return const [];
    final pbt = _inferFromPlace(inMalaysia, stateCode, localities);

    final out = <GrievanceAgency>[];
    final seen = <String>{};
    for (final role in subject.agencies) {
      final match = _resolveRole(role, stateCode, localities, pbt);
      if (match != null && seen.add(match.value)) {
        out.add(_withEnglish(role, match, stateCode)!);
      }
    }
    return out;
  }
}
