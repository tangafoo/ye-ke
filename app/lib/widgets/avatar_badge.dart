import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/avatar_state.dart';

/// The Profile tab icon. With no avatar it's just the purple asset. Once a
/// picture exists, the icon coin-flips to it every 10 s, holds, and flips back.
///
/// No perspective divide on purpose — a plain rotateY reads as a coin squash
/// and, unlike a perspective tilt, never enlarges the edges.
class AvatarBadge extends StatefulWidget {
  const AvatarBadge({super.key});

  static const asset = 'assets/images/user-icon.webp';
  static const hold = Duration(seconds: 10);
  static const flipDuration = Duration(milliseconds: 1000);

  @override
  State<AvatarBadge> createState() => _AvatarBadgeState();
}

class _AvatarBadgeState extends State<AvatarBadge>
    with TickerProviderStateMixin {
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: AvatarBadge.flipDuration,
  );
  // Same feel as the wallpaper tilt: a beat before it moves, then an eased
  // settle so the coin doesn't snap through its halfway point.
  late final Animation<double> _flipCurve = CurvedAnimation(
    parent: _flip,
    curve: const Interval(0.1, 1.0, curve: Curves.easeOut),
  );
  Timer? _timer;
  bool _showAvatar = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(AvatarBadge.hold, (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    final url = AvatarState.url.value;
    if (url == null || url.isEmpty) {
      if (_showAvatar || _flip.isCompleted) {
        setState(() => _showAvatar = false);
        _flip.reset();
      }
      return;
    }
    setState(() => _showAvatar = !_showAvatar);
    if (_showAvatar) {
      _flip.forward();
    } else {
      _flip.reverse();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _flip.dispose();
    super.dispose();
  }

  static const _faceSize = 40.0;

  @override
  Widget build(BuildContext context) {
    // One clip around the whole badge: neither face can escape the circle,
    // whatever the flip transform does underneath it.
    return ClipOval(
      child: SizedBox(
        width: _faceSize,
        height: _faceSize,
        child: ValueListenableBuilder<String?>(
          valueListenable: AvatarState.url,
          builder: (_, url, _) {
            if (url == null || url.isEmpty) return _assetFace();
            return AnimatedBuilder(
              animation: _flipCurve,
              builder: (_, child) {
                final angle = math.pi * _flipCurve.value;
                // Front for the first half of the turn, back for the second.
                // The back is pre-rotated so it lands upright at pi.
                final showFront = math.cos(angle) >= 0;
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()..rotateY(angle),
                  child: showFront
                      ? child!
                      : Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.rotationY(math.pi),
                          child: _avatarFace(url),
                        ),
                );
              },
              child: _assetFace(),
            );
          },
        ),
      ),
    );
  }

  // cover crops rather than stretches — the oval clip above does the shaping.
  Widget _assetFace() => Image.asset(AvatarBadge.asset, fit: BoxFit.cover);

  Widget _avatarFace(String url) => Image.network(
    url,
    fit: BoxFit.cover,
    cacheWidth: 96,
    errorBuilder: (_, __, ___) => _assetFace(),
  );
}
