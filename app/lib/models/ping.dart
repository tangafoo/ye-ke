class Ping {
  final String id;
  final String kind;
  final double lat;
  final double lng;
  final String area;
  final String? friendshipId;
  final String imageUrl;
  final String thumbUrl;
  final DateTime createdAt;
  final bool mine;

  const Ping({
    required this.id,
    required this.kind,
    required this.lat,
    required this.lng,
    this.area = '',
    this.friendshipId,
    this.imageUrl = '',
    this.thumbUrl = '',
    required this.createdAt,
    required this.mine,
  });

  factory Ping.fromJson(Map<String, dynamic> json) => Ping(
    id: json['id'] as String? ?? '',
    kind: json['kind'] as String? ?? '',
    lat: (json['lat'] as num?)?.toDouble() ?? 0,
    lng: (json['lng'] as num?)?.toDouble() ?? 0,
    area: json['area'] as String? ?? '',
    imageUrl: json['image_url'] as String? ?? '',
    thumbUrl: json['thumb_url'] as String? ?? '',
    friendshipId: json['friendship_id'] as String?,
    createdAt:
        DateTime.tryParse(json['created_at'] as String? ?? '') ??
        DateTime.now(),
    mine: json['mine'] as bool? ?? false,
  );
}
