class PingOption {
  const PingOption({
    required this.id,
    required this.label,
    required this.frames,
  });

  final String id;
  final String label;
  final List<String> frames;
}

List<String> _frames(String folder, String prefix) => [
  for (var i = 1; i <= 12; i++)
    'assets/images/$folder/$prefix-${i.toString().padLeft(2, '0')}.webp',
];

final kPingOptions = [
  PingOption(
    id: 'popo-ping',
    label: 'activity',
    frames: _frames('popo-ping', 'popo-flame'),
  ),
  PingOption(
    id: 'graff-ping',
    label: 'graff',
    frames: _frames('graff-ping', 'graff-ping'),
  ),
];
