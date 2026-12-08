import 'dart:async';

import 'package:byakugan/services/account_link_state.dart';
import 'package:byakugan/services/identity_service.dart';
import 'package:byakugan/services/yeke_toast.dart';
import 'package:byakugan/theme/ye_ke.dart';
import 'package:flutter/material.dart';

import 'account_modal_shell.dart';

Future<void> showLinkAccountModal(
  BuildContext context, {
  bool behindBottomBar = false,
}) => showAccountModal(
  context,
  behindBottomBar: behindBottomBar,
  builder: (onClose) => _LinkAccountCard(onClose: onClose),
);

class _LinkAccountCard extends StatefulWidget {
  const _LinkAccountCard({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_LinkAccountCard> createState() => _LinkAccountCardState();
}

class _LinkAccountCardState extends State<_LinkAccountCard> {
  static const _busyLabels = [
    'hashing password...',
    'activating YeKe database...',
    'inscribing handle...',
  ];

  final _handle = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  bool _spin = true;
  int _i = 0;
  Timer? _spinT;
  Timer? _cycleT;
  Timer? _debounce;
  final _handleProbe = ValueNotifier<_HandleProbeState>(
    const _HandleProbeState(),
  );
  int _reqId = 0;

  @override
  void dispose() {
    _spinT?.cancel();
    _cycleT?.cancel();
    _debounce?.cancel();
    _handleProbe.dispose();
    _handle.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AccountModalFrame(
      brandLabel: 'YEKE ⸺ LINK',
      haloColor: YeKe.stand,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label('HANDLE'),
          _field(
            _handle,
            hint: '@someone',
            onChanged: _onHandleChanged,
            suffix: _handleSuffix(),
          ),
          const SizedBox(height: 16),
          _label('NEW PASSWORD'),
          _field(_pass, hint: '6+ characters', obscure: true),
          const SizedBox(height: 18),
          _makeButton(),
          const SizedBox(height: 20),
          const Text(
            "No password recovery built (yet). Please don't forget it!",
            style: TextStyle(
              color: YeKe.dusky,
              fontSize: 11,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: const TextStyle(
        color: YeKe.night,
        fontSize: 10,
        letterSpacing: 1.8,
        decoration: TextDecoration.none,
      ),
    ),
  );

  Widget _field(
    TextEditingController c, {
    String hint = '',
    bool obscure = false,
    ValueChanged<String>? onChanged,
    Widget? suffix,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: YeKe.white,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: YeKe.astroboy),
    ),
    child: TextField(
      controller: c,
      obscureText: obscure,
      onChanged: onChanged,
      style: const TextStyle(color: YeKe.night, fontSize: 15),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(
          color: YeKe.cement,
          letterSpacing: 1.5,
          fontSize: 12,
        ),
        suffixIcon: suffix,
        suffixIconConstraints: const BoxConstraints(
          minWidth: 10,
          minHeight: 10,
        ),
      ),
    ),
  );

  /// Right-side postfix: spinner while the debounced probe runs, then a
  /// check (free) or cross (taken).
  Widget _handleSuffix() => ValueListenableBuilder<_HandleProbeState>(
    valueListenable: _handleProbe,
    builder: (_, probe, _) {
      final Widget child;
      if (probe.checking) {
        child = SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(
            constraints: BoxConstraints.tightFor(width: 10, height: 10),
            padding: EdgeInsets.zero,
            strokeWidth: 1.5,
            color: YeKe.oddish,
          ),
        );
      } else if (probe.available == true) {
        child = const Icon(
          key: ValueKey('available'),
          Icons.check_outlined,
          size: 16,
          color: YeKe.oddish,
        );
      } else if (probe.available == false) {
        child = const Icon(
          key: ValueKey('taken'),
          Icons.cancel,
          size: 16,
          color: YeKe.rotom,
        );
      } else {
        child = const SizedBox.shrink(key: ValueKey('empty'));
      }

      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeIn,
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: child,
      );
    },
  );

  void _onHandleChanged(String v) {
    _debounce?.cancel();
    final h = v.trim().toLowerCase();
    final id = ++_reqId;
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(h)) {
      _handleProbe.value = const _HandleProbeState();
      return;
    }

    // Only the suffix listens to this state; don't rebuild the whole modal
    // card for every keypress.
    _handleProbe.value = const _HandleProbeState(checking: true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final available = await IdentityService().handleAvailable(h);
      if (!mounted || id != _reqId || _handle.text.trim().toLowerCase() != h) {
        return; // Ignore results for a previous handle.
      }
      _handleProbe.value = _HandleProbeState(available: available);
    });
  }

  Widget _makeButton() => GestureDetector(
    onTap: _busy ? null : _submit,
    child: Container(
      height: 48,
      decoration: BoxDecoration(
        color: YeKe.astroboy,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            blurRadius: 6,
            offset: Offset(0, 5),
            blurStyle: BlurStyle.inner,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _busy
            ? (_spin
                  ? const SizedBox(
                      key: ValueKey('spin'),
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: YeKe.white,
                      ),
                    )
                  : Text(
                      _busyLabels[_i],
                      key: ValueKey(_i),
                      style: const TextStyle(
                        color: YeKe.white,
                        fontSize: 13,
                        fontFamily: 'Faculty',
                        decoration: TextDecoration.none,
                      ),
                    ))
            : const Text(
                'Make account',
                key: ValueKey('idle'),
                style: TextStyle(
                  color: YeKe.abyss,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Chelsea',
                  letterSpacing: 1,
                  decoration: TextDecoration.none,
                ),
              ),
      ),
    ),
  );

  void _submit() async {
    // Client-side mirror of the account flow rules; fail fast via YekeToast.
    final h = _handle.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(h)) {
      YekeToast.show('Handle: 3-20 chars, letters/numbers/._-');
      return;
    }
    if (_pass.text.length < 6 || _pass.text.length > 101) {
      YekeToast.show('Password: 6-101 characters');
      return;
    }
    if (_handleProbe.value.available == false) {
      YekeToast.show('That handle is taken');
      return;
    }

    setState(() {
      _busy = true;
      _spin = true;
    });
    _spinT = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _spin = false);
    });
    _cycleT = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (mounted) setState(() => _i = (_i + 1) % _busyLabels.length);
    });

    final err = await IdentityService().link(h, _pass.text);
    _spinT?.cancel();
    _cycleT?.cancel();
    if (!mounted) return;
    if (err == null) {
      widget.onClose();
      AccountLinkState.refresh();
      YekeToast.show('Account linked');
    } else {
      setState(() {
        _busy = false;
        _spin = true;
      });
      YekeToast.show(err);
    }
  }
}

class _HandleProbeState {
  const _HandleProbeState({this.checking = false, this.available});

  final bool checking;
  final bool? available;
}
