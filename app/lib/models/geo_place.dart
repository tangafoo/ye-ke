class GeoPlace {
  const GeoPlace({
    this.street,
    this.stateCode = '',
    this.state = '',
    this.area = '',
    this.localities = const [],
  });

  final String? street;
  final String stateCode;
  final String state;
  final String area;
  final List<String> localities;

  factory GeoPlace.fromJson(Map<String, dynamic> j) => GeoPlace(
    street: j['street'] as String?,
    stateCode: (j['state_code'] as String?) ?? '',
    state: (j['state'] as String?) ?? '',
    area: (j['area'] as String?) ?? '',
    localities:
        (j['localities'] as List?)?.whereType<String>().toList() ?? const [],
  );
}
