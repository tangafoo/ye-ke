import 'dart:async';

import 'package:byakugan/services/account_link_state.dart';
import 'package:byakugan/services/identity_service.dart';
import 'package:byakugan/services/yeke_overlay.dart';
import 'package:byakugan/services/yeke_toast.dart';
import 'package:byakugan/theme/filters.dart';
import 'package:byakugan/theme/sway.dart';
import 'package:byakugan/theme/ye_ke.dart';
import 'package:byakugan/widgets/bottom_bar.dart';
import 'package:flutter/material.dart';

Future<void> showLinkAccountModal(
  BuildContext context, {
  bool behindBottomBar = false,
}) {
  // Shell-body layer: above screens, BELOW the bottom bar / FAB.
  if (behindBottomBar) {
    YekeOverlay.show(LinkAccountCard(onClose: YekeOverlay.dismiss));
    return Future.value();
  }
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 250),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
        child: child,
      ),
    ),
    pageBuilder: (_, _, _) {
      // Keep the shell bottom bar sharp: blur only the area above it; the
      // bar region gets the tint but no BackdropFilter.
      final barH = kBottomBarHeight + MediaQuery.viewPaddingOf(context).bottom;
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    bottom: barH,
                    // ClipRect confines the filter: with no clip ancestor
                    // BackdropFilter blurs the FULL screen (incl. the bar).
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: YeKeFilters.blurSm,
                        child: Container(color: Colors.black45),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: barH,
                    child: Container(color: Colors.black45),
                  ),
                ],
              ),
            ),
          ),
          Center(
            child: LinkAccountCard(onClose: () => Navigator.of(context).pop()),
          ),
        ],
      );
    },
  );
}

class LinkAccountCard extends StatefulWidget {
  const LinkAccountCard({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<LinkAccountCard> createState() => _LinkAccountCardState();
}

class _LinkAccountCardState extends State<LinkAccountCard> {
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
  bool? _handleOk;
  bool _checking = false;
  int _reqId = 0;

  @override
  void dispose() {
    _spinT?.cancel();
    _cycleT?.cancel();
    _debounce?.cancel();
    _handle.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            // Material ancestor: TextField needs it (ink + DefaultTextStyle).
            Material(
              color: YeKe.cream,
              borderRadius: BorderRadius.circular(12),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 56),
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
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              left: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'YEKE',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 2,
                      fontFamily: 'Faculty',
                      color: YeKe.night,
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: YeKe.stand.withValues(alpha: 0.80),
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox(width: 30, height: 30),
                        ),
                        const YeKeBrain(width: 56),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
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
  Widget? _handleSuffix() {
    final Widget child;

    if (_checking) {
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
    } else if (_handleOk == true) {
      child = const Icon(
        key: ValueKey('available'),
        Icons.check_outlined,
        size: 16,
        color: YeKe.oddish,
      );
    } else if (_handleOk == false) {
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
  }

  void _onHandleChanged(String v) {
    _debounce?.cancel();
    final h = v.trim().toLowerCase();
    final id = ++_reqId;
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(h)) {
      setState(() {
        _checking = false;
        _handleOk = null;
      });
      return;
    }
    setState(() {
      _checking = true;
      _handleOk = null;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final ok = await IdentityService().handleAvailable(h);
      if (!mounted || id != _reqId || _handle.text.trim().toLowerCase() != h) {
        return; // Ignore results for a previous handle.
      }
      setState(() {
        _checking = false;
        _handleOk = ok;
      });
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
    // client-side mirror of BE rules, fail fast via YekeToast
    final h = _handle.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(h)) {
      YekeToast.show('Handle: 3-20 chars, letters/numbers/._-');
      return;
    }
    if (_pass.text.length < 6 || _pass.text.length > 101) {
      YekeToast.show('Password: 6-101 characters');
      return;
    }
    if (_handleOk == false) {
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
