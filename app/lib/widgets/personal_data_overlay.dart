import 'package:flutter/material.dart';

import '../api/personal_data_client.dart';
import '../theme/breakpoints.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

/// MyKad-ish blue. Inline hex for now — promote to YeKe once the founder likes it.
const _kMyKadBlueDark = Color(0xFF00308F);
const _kMyKadBlueLight = Color(0xFF1F6FEB);

/// Tap the blue box → this scales up over a dark blurred scrim and STAYS until
/// dismissed (no hold-to-reveal). Shows the four saved details, the privacy
/// line, then Edit | Remove. Edit updates the DB in place; Remove nulls it.
Future<bool?> showPersonalDataOverlay(
  BuildContext context, {
  required PersonalData initial,
  required Future<bool> Function(PersonalData) onSave,
  required Future<bool> Function() onRemove,
}) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 280),
    transitionBuilder: (_, anim, __, child) => ScaleTransition(
      scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
      child: FadeTransition(opacity: anim, child: child),
    ),
    pageBuilder: (_, __, ___) => _PersonalDataLayer(
      initial: initial,
      onSave: onSave,
      onRemove: onRemove,
    ),
  );
}

class _PersonalDataLayer extends StatefulWidget {
  const _PersonalDataLayer({
    required this.initial,
    required this.onSave,
    required this.onRemove,
  });

  final PersonalData initial;
  final Future<bool> Function(PersonalData) onSave;
  final Future<bool> Function() onRemove;

  @override
  State<_PersonalDataLayer> createState() => _PersonalDataLayerState();
}

class _PersonalDataLayerState extends State<_PersonalDataLayer> {
  bool _editing = false;
  bool _busy = false;

  late final _ic = TextEditingController(text: widget.initial.ic ?? '');
  late final _pass = TextEditingController(text: widget.initial.passportNo ?? '');
  late final _phone = TextEditingController(text: widget.initial.phone ?? '');
  late final _email = TextEditingController(text: widget.initial.email ?? '');

  @override
  void dispose() {
    for (final c in [_ic, _pass, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await widget.onSave(
      PersonalData(
        ic: _ic.text.trim(),
        passportNo: _pass.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    final ok = await widget.onRemove();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Dark blurred scrim; tapping it dismisses (the card itself does not).
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: BackdropFilter(
              filter: YeKeFilters.blurMd,
              child: Container(color: Colors.black.withValues(alpha: 0.6)),
            ),
          ),
        ),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ContentWidth.card),
              child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [_kMyKadBlueDark, _kMyKadBlueLight],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Personal data',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'Faculty',
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_editing) ...[
                    _field(_ic, 'IC / MyKad No.'),
                    const SizedBox(height: 8),
                    _field(_pass, 'Passport No.'),
                    const SizedBox(height: 8),
                    _field(_phone, 'Phone', keyboardType: TextInputType.phone),
                    const SizedBox(height: 8),
                    _field(_email, 'Email', keyboardType: TextInputType.emailAddress),
                  ] else ...[
                    _row('IC / MyKad', widget.initial.ic),
                    _row('Passport', widget.initial.passportNo),
                    _row('Phone', widget.initial.phone),
                    _row('Email', widget.initial.email),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'No other Yeke user can see this',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  const SizedBox(height: 12),
                  if (_editing)
                    Row(
                      children: [
                        Expanded(
                          child: _btn('Save', _busy ? null : _save, solid: true),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _btn(
                            'Cancel',
                            _busy ? null : () => setState(() => _editing = false),
                          ),
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: _btn(
                            'Edit',
                            _busy ? null : () => setState(() => _editing = true),
                            solid: true,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _btn('Remove personal data', _busy ? null : _remove),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Expanded(
          child: Text(
            (value == null || value.isEmpty) ? '—' : value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _field(
    TextEditingController c,
    String hint, {
    TextInputType? keyboardType,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(6),
    ),
    child: TextField(
      controller: c,
      keyboardType: keyboardType,
      style: const TextStyle(color: YeKe.night, fontSize: 14),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(color: YeKe.leather, fontSize: 13),
      ),
    ),
  );

  Widget _btn(String label, VoidCallback? onTap, {bool solid = false}) =>
      SizedBox(
        height: 40,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: solid ? Colors.white : Colors.white24,
            foregroundColor: solid ? _kMyKadBlueDark : Colors.white,
            disabledBackgroundColor: Colors.white12,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
      );
}
