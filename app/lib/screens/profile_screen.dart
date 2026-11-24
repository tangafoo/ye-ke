import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/avatar_client.dart';
import '../config.dart';
import '../services/identity_service.dart';
import '../theme/ye_ke.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _avatar = AvatarClient(baseUrl: apiBaseUrl);
  final _picker = ImagePicker();
  final _identity = IdentityService();

  String? _avatarUrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Retries registration on a launch that was offline, so the avatar row
    // exists by the time someone wants to change their picture.
    await _identity.ensureRegistered();
    final token = await _identity.token();
    if (token == null) return;

    final url = await _avatar.load(token);
    if (mounted && url != null) setState(() => _avatarUrl = url);
  }

  Future<void> _pickAvatar() async {
    if (_busy) return;

    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      // No photo-library prompt, and no EXIF treasure hunt in the answer.
      requestFullMetadata: false,
    );
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      // Bytes, not File(path): on web the path is a blob: URL, not a file.
      final bytes = await picked.readAsBytes();
      final token = await _identity.token();
      if (token == null) return;

      final url = await _avatar.upload(token: token, bytes: bytes);
      if (!mounted) return;
      if (url == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("couldn't save your photo — try again")),
        );
        return;
      }
      setState(() => _avatarUrl = url);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: YeKe.cement,
      body: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                blurRadius: 6,
                offset: Offset(0, 6),
                blurStyle: BlurStyle.inner,
              ),
            ],
            color: YeKe.rotom,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Avatar(url: _avatarUrl, busy: _busy, onTap: _pickAvatar),
              const SizedBox(height: 12),
              Text(
                _avatarUrl == null ? 'add a photo' : 'tap to change',
                style: const TextStyle(color: YeKe.sub, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The empty state is a circle, not "nothing": the first-timer still sees a
/// thing to tap. Either way, one tap opens the picker.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.busy, required this.onTap});

  final String? url;
  final bool busy;
  final VoidCallback onTap;

  static const double _size = 96;

  @override
  Widget build(BuildContext context) {
    // Swap the icon for Image.asset once the placeholder art lands.
    final placeholder = Container(
      width: _size,
      height: _size,
      decoration: const BoxDecoration(color: YeKe.bg1, shape: BoxShape.circle),
      child: const Icon(Icons.image_outlined, size: 40, color: YeKe.sub),
    );

    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (url == null)
            placeholder
          else
            ClipOval(
              child: Image.network(
                url!,
                width: _size,
                height: _size,
                fit: BoxFit.cover,
                // The server's avatar is already 256 px; decode at 2x the
                // circle so it stays sharp without holding a full-size frame.
                cacheWidth: (_size * 2).round(),
                errorBuilder: (_, __, ___) => placeholder,
              ),
            ),
          if (busy)
            const SizedBox(
              width: _size,
              height: _size,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: YeKe.white,
              ),
            ),
        ],
      ),
    );
  }
}
