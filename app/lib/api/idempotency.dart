import 'dart:math';

/// Matches the server's idemKeyRE: ^[A-Za-z0-9_-]{8,64}$
///
/// Call ONCE per logical upload and save the result with the queued job.
/// Reusing it on retry is what makes POST /photos an upsert, not a second pin.
String newUploadKey() {
  final r = Random.secure();
  return List<int>.generate(
    16,
    (_) => r.nextInt(256),
  ).map((n) => n.toRadixString(16).padLeft(2, '0')).join(); // 32 hex chars
}
