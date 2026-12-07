import 'package:flutter/material.dart';

import '../services/account_link_state.dart';
import '../services/identity_service.dart';
import '../services/yeke_toast.dart';
import '../theme/ye_ke.dart';
import 'account_modal_shell.dart';

Future<void> showSignInModal(
  BuildContext context, {
  bool behindBottomBar = false,
  Future<void> Function()? onSignedIn,
}) => showAccountModal(
  context,
  behindBottomBar: behindBottomBar,
  builder: (onClose) => _SignInCard(onClose: onClose, onSignedIn: onSignedIn),
);

class _SignInCard extends StatefulWidget {
  const _SignInCard({required this.onClose, this.onSignedIn});

  final VoidCallback onClose;
  final Future<void> Function()? onSignedIn;

  @override
  State<_SignInCard> createState() => _SignInCardState();
}

class _SignInCardState extends State<_SignInCard> {
  final _handle = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _handle.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AccountModalFrame(
    brandLabel: 'YEKE ⸺ SIGN IN',
    haloColor: YeKe.road,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('HANDLE'),
        _field(_handle, hint: '@someone'),
        const SizedBox(height: 16),
        _label('PASSWORD'),
        _field(_password, hint: '6+ characters', obscure: true),
        const SizedBox(height: 18),
        _signInButton(),
      ],
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(
        color: YeKe.night,
        fontSize: 10,
        letterSpacing: 1.8,
        decoration: TextDecoration.none,
      ),
    ),
  );

  Widget _field(
    TextEditingController controller, {
    required String hint,
    bool obscure = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: YeKe.white,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: YeKe.astroboy),
    ),
    child: TextField(
      controller: controller,
      obscureText: obscure,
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
      ),
    ),
  );

  Widget _signInButton() => GestureDetector(
    onTap: _busy ? null : _submit,
    child: Container(
      height: 48,
      decoration: BoxDecoration(
        color: YeKe.rotom,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            blurRadius: 6,
            offset: Offset(0, 5),
            blurStyle: BlurStyle.inner,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: _busy
            ? const SizedBox(
                key: ValueKey('busy'),
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: YeKe.white,
                ),
              )
            : const Text(
                'Sign In',
                key: ValueKey('sign-in'),
                style: TextStyle(
                  color: YeKe.white,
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

  Future<void> _submit() async {
    final handle = _handle.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,20}$').hasMatch(handle)) {
      YekeToast.show('Handle: 3-20 chars, letters/numbers/._-');
      return;
    }
    if (_password.text.length < 6 || _password.text.length > 101) {
      YekeToast.show('Password: 6-101 characters');
      return;
    }

    setState(() => _busy = true);
    final error = await IdentityService().signIn(handle, _password.text);
    if (!mounted) return;

    if (error != null) {
      setState(() => _busy = false);
      YekeToast.show(error);
      return;
    }

    final onSignedIn = widget.onSignedIn;
    widget.onClose();
    if (onSignedIn != null) {
      await onSignedIn();
    } else {
      await AccountLinkState.refresh();
    }
    YekeToast.show('Woohoo ⸺ Signed in');
  }
}
