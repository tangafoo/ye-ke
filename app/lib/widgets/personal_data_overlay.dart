import 'package:flutter/material.dart';

import '../api/personal_data_client.dart';
import '../services/yeke_toast.dart';
import '../theme/breakpoints.dart';
import '../theme/ye_ke.dart';

/// MyKad-ish blue. Inline hex for now — promote to YeKe once the founder likes it.
const _kMyKadBlueDark = Color(0xFF00308F);
const _kMyKadBlueLight = Color(0xFF1F6FEB);

/// Opens the saved identity block as a height-fit bottom sheet. Edit updates
/// the DB in place; Remove nulls it.
Future<bool?> showPersonalDataOverlay(
  BuildContext context, {
  required PersonalData initial,
  required Future<bool> Function(PersonalData) onSave,
  required Future<bool> Function() onRemove,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _PersonalDataLayer(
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

  late final _fullName = TextEditingController(
    text: widget.initial.fullName ?? '',
  );
  late final _ic = TextEditingController(text: widget.initial.ic ?? '');
  late final _pass = TextEditingController(
    text: widget.initial.passportNo ?? '',
  );
  late final _phone = TextEditingController(text: widget.initial.phone ?? '');
  late final _email = TextEditingController(text: widget.initial.email ?? '');

  @override
  void dispose() {
    for (final c in [_fullName, _ic, _pass, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await widget.onSave(
      PersonalData(
        fullName: _fullName.text.trim(),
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
      YekeToast.show('Could not save personal datas - try again later!');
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [_kMyKadBlueDark, _kMyKadBlueLight],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ContentWidth.card),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const Text(
                      'Personal data',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'Faculty',
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_editing) ...[
                      _field(_fullName, 'Full name'),
                      const SizedBox(height: 8),
                      _field(_ic, 'IC / MyKad No.'),
                      const SizedBox(height: 8),
                      _field(_pass, 'Passport No.'),
                      const SizedBox(height: 8),
                      _field(
                        _phone,
                        'Phone',
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 8),
                      _field(
                        _email,
                        'Email',
                        keyboardType: TextInputType.emailAddress,
                      ),
                    ] else ...[
                      _row('Full name', widget.initial.fullName),
                      if ((widget.initial.ic ?? '').isNotEmpty)
                        _row('IC / MyKad', widget.initial.ic),
                      if ((widget.initial.passportNo ?? '').isNotEmpty)
                        _row('Passport', widget.initial.passportNo),
                      _row('Phone', widget.initial.phone),
                      _row('Email', widget.initial.email),
                    ],
                    const SizedBox(height: 16),
                    const Text(
                      'No other Yeke user can see this',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_editing)
                      Row(
                        children: [
                          Expanded(
                            child: _btn(
                              'Save',
                              _busy ? null : _save,
                              solid: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _btn(
                              'Cancel',
                              _busy
                                  ? null
                                  : () => setState(() => _editing = false),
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
                              _busy
                                  ? null
                                  : () => setState(() => _editing = true),
                              solid: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _btn(
                              'Remove personal data',
                              _busy ? null : _remove,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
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
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              decoration: TextDecoration.none,
            ),
          ),
        ),
        Expanded(
          child: Text(
            (value == null || value.isEmpty) ? '—' : value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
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
      style: const TextStyle(
        color: YeKe.night,
        fontSize: 14,
        decoration: TextDecoration.none,
      ),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(
          color: YeKe.leather,
          fontSize: 13,
          decoration: TextDecoration.none,
        ),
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
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      );
}
