import 'package:flutter/material.dart';

import '../theme/ye_ke.dart';
import 'account_modal_shell.dart';

Future<void> showDiscardConfirmationModal(
  BuildContext context, {
  required Future<void> Function() onConfirm,
}) => showAccountModal(
  context,
  behindBottomBar: false,
  builder: (onClose) =>
      _DiscardConfirmationCard(onClose: onClose, onConfirm: onConfirm),
);

class _DiscardConfirmationCard extends StatefulWidget {
  const _DiscardConfirmationCard({
    required this.onClose,
    required this.onConfirm,
  });

  final VoidCallback onClose;
  final Future<void> Function() onConfirm;

  @override
  State<_DiscardConfirmationCard> createState() =>
      _DiscardConfirmationCardState();
}

class _DiscardConfirmationCardState extends State<_DiscardConfirmationCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => AccountModalFrame(
    brandLabel: 'YEKE ⸺ DISCARD',
    haloColor: YeKe.rotom,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Leave ?',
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
                label: 'Stay',
                color: YeKe.cement,
                onPressed: _busy ? null : widget.onClose,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _actionButton(
                label: 'Exit',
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
          decoration: TextDecoration.none,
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
          : Text(
              label,
              style: const TextStyle(decoration: TextDecoration.none),
            ),
    ),
  );

  Future<void> _confirm() async {
    setState(() => _busy = true);
    await widget.onConfirm();
    if (mounted) widget.onClose();
  }
}
