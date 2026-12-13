import '../api/friend_client.dart';
import '../config.dart';
import '../models/friend_request.dart';
import '../services/identity_service.dart';
import '../theme/ye_ke.dart';
import '../widgets/account_modal_shell.dart';
import 'package:flutter/material.dart';

final _friendClient = FriendClient(baseUrl: apiBaseUrl);

Future<void> showFriendRequest(
  BuildContext context,
  FriendRequest fr,
  VoidCallback? onChanged,
) => showAccountModal(
  context,
  behindBottomBar: true,
  builder: (onClose) =>
      _FriendCard(request: fr, onChanged: onChanged, onClose: onClose),
);

Future<void> showFriendRequests(
  BuildContext context,
  List<FriendRequest> reqs,
  VoidCallback? onChanged,
) => showAccountModal(
  context,
  behindBottomBar: true,
  builder: (onClose) =>
      _FriendList(requests: reqs, onChanged: onChanged, onClose: onClose),
);

Future<bool> _send(String verb, String id) async {
  final token = await IdentityService().token();
  if (token == null) return false;
  return switch (verb) {
    'accept' => _friendClient.accept(token, id),
    'decline' => _friendClient.decline(token, id),
    'dismiss' => _friendClient.dismiss(token, id),
    _ => false,
  };
}

String _statusLabel(FriendRequest fr) {
  if (fr.otherAccepted) return 'accepted you';
  return switch (fr.status) {
    'waiting' => 'waiting for them',
    'expired' => 'expired',
    _ => 'pinged here',
  };
}

class _FriendCard extends StatefulWidget {
  const _FriendCard({
    required this.request,
    required this.onClose,
    this.onChanged,
  });

  final FriendRequest request;
  final VoidCallback onClose;
  final VoidCallback? onChanged;

  @override
  State<_FriendCard> createState() => _FriendCardState();
}

class _FriendCardState extends State<_FriendCard> {
  bool _busy = false;

  Future<void> _accept() async {
    setState(() => _busy = true);
    final ok = await _send('accept', widget.request.id);
    if (!mounted) return;

    setState(() => _busy = false);
    if (ok) {
      widget.onChanged?.call();
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fr = widget.request;
    final expired = fr.status == 'expired';

    return AccountModalFrame(
      brandLabel: 'YEKE ⸺ FRIENDS',
      haloColor: YeKe.rotom,
      cardColor: YeKe.night,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Avatar(url: fr.avatarUrl, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '@${fr.handle}',
                      maxLines: 1,
                      style: const TextStyle(
                        color: YeKe.white,
                        fontFamily: 'Chelsea',
                        fontSize: 15,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fr.area.isEmpty ? 'somewhere near you' : fr.area,
                      maxLines: 1,
                      style: const TextStyle(
                        color: YeKe.sub,
                        fontFamily: 'Faculty',
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            expired ? 'Expired' : 'You both pinged the same spot',
            style: TextStyle(
              color: expired ? YeKe.cement : YeKe.white,
              fontFamily: 'Faculty',
              fontSize: 13,
              height: 1.35,
            ),
          ),
          if (fr.otherAccepted && !expired) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Pill(label: 'Accepted', color: YeKe.rotom),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'waiting',
                    style: TextStyle(
                      color: YeKe.white.withValues(alpha: 0.75),
                      fontFamily: 'Faculty',
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _FriendButton(
                  label: expired ? 'Close' : 'Not now',
                  color: YeKe.cement,
                  onPressed: _busy ? null : widget.onClose,
                ),
              ),
              if (!expired) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _FriendButton(
                    label: 'Add',
                    color: YeKe.rotom,
                    busy: _busy,
                    onPressed: _busy ? null : _accept,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FriendList extends StatefulWidget {
  const _FriendList({
    required this.requests,
    required this.onClose,
    this.onChanged,
  });

  final List<FriendRequest> requests;
  final VoidCallback onClose;
  final VoidCallback? onChanged;

  @override
  State<_FriendList> createState() => _FriendListState();
}

class _FriendListState extends State<_FriendList> {
  final Set<String> _busy = {};

  Future<void> _run(String verb, FriendRequest fr, {bool close = false}) async {
    if (_busy.contains(fr.id)) return;
    setState(() => _busy.add(fr.id));

    final ok = await _send(verb, fr.id);
    if (!mounted) return;
    setState(() => _busy.remove(fr.id));

    if (ok) {
      widget.onChanged?.call();
      if (close) widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.requests.length;

    return AccountModalFrame(
      brandLabel: 'YEKE ⸺ FRIENDS ($n)',
      haloColor: YeKe.rotom,
      cardColor: YeKe.night,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'You guys pinged at the same spot',
            style: TextStyle(
              color: YeKe.white.withValues(alpha: 0.85),
              fontFamily: 'Faculty',
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          for (final r in widget.requests) ...[
            _FriendRow(
              request: r,
              busy: _busy.contains(r.id),
              onAdd: () => _run('accept', r, close: r.status == 'expired'),
              onDismiss: () => _run('dismiss', r),
            ),
            if (r != widget.requests.last)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: YeKe.stroke),
              ),
          ],
          const SizedBox(height: 16),
          _FriendButton(
            label: 'Close',
            color: YeKe.cement,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}

class _FriendRow extends StatelessWidget {
  const _FriendRow({
    required this.request,
    required this.busy,
    required this.onAdd,
    required this.onDismiss,
  });

  final FriendRequest request;
  final bool busy;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final fr = request;
    final expired = fr.status == 'expired';
    final waiting = fr.status == 'waiting';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _Avatar(url: fr.avatarUrl, size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '@${fr.handle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: YeKe.white,
                  fontFamily: 'Faculty',
                  fontSize: 13,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      fr.area.isEmpty ? 'nearby' : fr.area,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: YeKe.sub,
                        fontFamily: 'Chelsea',
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Pill(
                    label: _statusLabel(fr).toUpperCase(),
                    color: expired
                        ? YeKe.cement
                        : fr.otherAccepted
                        ? YeKe.rotom
                        : YeKe.stand,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (!expired && !waiting)
          _IconAction(
            icon: Icons.person_add_alt_1,
            busy: busy,
            onPressed: busy ? null : onAdd,
            colour: YeKe.rotom,
          ),
        const SizedBox(width: 6),
        _IconAction(
          icon: Icons.close,
          busy: false,
          onPressed: busy ? null : onDismiss,
          colour: YeKe.cement,
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, this.size = 44});

  final String url;
  final double size;

  Widget get _placeholder => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: YeKe.pancham,
      shape: BoxShape.circle,
    ),
    child: ClipOval(
      child: Image.asset(
        'assets/images/user-icon.webp',
        width: size,
        height: size,
        fit: BoxFit.contain,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _placeholder;

    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
        // Never a blank hole while bytes fly, or forever if the URL is dead.
        frameBuilder: (_, child, frame, sync) =>
            sync || frame != null ? child : _placeholder,
        errorBuilder: (_, _, _) => _placeholder,
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: 0.7)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontFamily: 'Faculty',
        fontSize: 9,
        letterSpacing: 1.1,
      ),
    ),
  );
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.busy,
    required this.onPressed,
    required this.colour,
  });

  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;
  final Color colour;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 34,
    height: 34,
    child: Material(
      color: YeKe.white.withValues(alpha: 0.06),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Center(
          child: busy
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colour,
                  ),
                )
              : Icon(icon, size: 17, color: colour),
        ),
      ),
    ),
  );
}

class _FriendButton extends StatelessWidget {
  const _FriendButton({
    required this.label,
    required this.color,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => Container(
    height: 46,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: YeKe.white,
        disabledBackgroundColor: Colors.transparent,
        disabledForegroundColor: YeKe.white.withValues(alpha: 0.7),
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(
          fontFamily: 'Faculty',
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
        ),
      ),
      child: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: YeKe.white,
              ),
            )
          : Text(label),
    ),
  );
}
