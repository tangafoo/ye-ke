import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';
import 'account_modal_shell.dart';

Future<void> showSignOutModal(
  BuildContext context, {
  required Future<void> Function() onConfirm,
  bool behindBottomBar = false,
}) => showAccountModal(
  context,
  behindBottomBar: behindBottomBar,
  builder: (onClose) =>
      _SignOutConfirmationCard(onClose: onClose, onConfirm: onConfirm),
);

class _SignOutConfirmationCard extends StatefulWidget {
  const _SignOutConfirmationCard({
    required this.onClose,
    required this.onConfirm,
  });

  final VoidCallback onClose;
  final Future<void> Function() onConfirm;

  @override
  State<_SignOutConfirmationCard> createState() =>
      _SignOutConfirmationCardState();
}

class _SignOutConfirmationCardState extends State<_SignOutConfirmationCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => AccountModalFrame(
    brandLabel: 'YEKE ⸺ SIGN OUT',
    haloColor: YeKe.rotom,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Confirm ?',
          style: TextStyle(
            color: YeKe.night,
            fontFamily: 'Chelsea',
            fontSize: 15,
            decoration: TextDecoration.none,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _actionButton(
                label: 'Nope',
                color: YeKe.cement,
                onPressed: _busy ? null : widget.onClose,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _actionButton(
                label: 'Yes',
                color: YeKe.rotom,
                onPressed: _busy ? null : _confirm,
                showShadow: true,
                busy: _busy,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _actionButton({
    required String label,
    required Color color,
    required VoidCallback? onPressed,
    bool showShadow = false,
    bool busy = false,
  }) => Container(
    height: 48,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
      boxShadow: showShadow
          ? const [
              BoxShadow(
                blurRadius: 6,
                offset: Offset(0, 5),
                blurStyle: BlurStyle.inner,
              ),
            ]
          : null,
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

  Future<void> _confirm() async {
    setState(() => _busy = true);
    await widget.onConfirm();
    if (mounted) widget.onClose();
  }
}
