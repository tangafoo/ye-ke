class FriendRequest {
  const FriendRequest({
    required this.id,
    required this.userId,
    required this.handle,
    required this.status,
    required this.avatarUrl,
    required this.otherAccepted,
    required this.area,
    required this.distanceM,
    required this.expiresAt,
  });

  final String id;
  final String userId;
  final String handle;
  final String status;
  final String avatarUrl;
  final bool otherAccepted;
  final String area;
  final double distanceM;
  final DateTime expiresAt;

  factory FriendRequest.fromJson(Map<String, dynamic> json) {
    final other = (json['other'] as Map<String, dynamic>?) ?? const {};
    return FriendRequest(
      id: json['id'] as String? ?? '',
      userId: other['user_id'] as String? ?? '',
      handle: other['handle'] as String? ?? '',
      status: json['status'] as String? ?? 'pending',
      avatarUrl: other['avatar_url'] as String? ?? '',
      otherAccepted: json['other_accepted'] as bool? ?? false,
      area: json['area'] as String? ?? '',
      distanceM: (json['distance_m'] as num?)?.toDouble() ?? 0,
      expiresAt:
          DateTime.tryParse(json['expires_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
