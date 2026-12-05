import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/grievance_client.dart';
import '../api/personal_data_client.dart';
import '../config.dart';
import '../models/grievance.dart';
import '../services/yeke_toast.dart';
import '../services/geo.dart';
import '../services/identity_service.dart';
import '../theme/breakpoints.dart';
import '../theme/filters.dart';
import '../theme/sway.dart';
import '../theme/ye_ke.dart';
import '../widgets/anchored_dropdown.dart';
import '../widgets/link_account_modal.dart';

/// The grievance form: details + photos + personal block, then Send. Send opens
/// the brain overlay, fires the SISPAA OTP, and swaps to the ticket screen once
/// a real ID Tiket comes back. The OTP + ticket live in this file as private
/// widgets — one feature, one file.
class GrievanceReportScreen extends StatefulWidget {
  const GrievanceReportScreen({
    super.key,
    required this.subject,
    required this.location,
    required this.latLng,
    required this.municipal,
    required this.targetId,
    required this.targetOri,
    required this.cascade,
  });

  final GrievanceSubject subject;
  final String location;
  final String latLng;
  final String municipal;
  final String targetId;
  final String targetOri;
  final Map<String, String> cascade;

  @override
  State<GrievanceReportScreen> createState() => _GrievanceReportScreenState();
}

enum _Stage { idle, sending, otp }

class _GrievanceReportScreenState extends State<GrievanceReportScreen> {
  static const _maxImages = 5;
  static const _maxImageBytes = 10 << 20; // 10 MB

  final _identity = IdentityService();
  final _client = GrievanceClient(baseUrl: apiBaseUrl);
  final _pdClient = PersonalDataClient(baseUrl: apiBaseUrl);

  bool _inMalaysia = true;
  String _locationLabel = '';

  final _detail = TextEditingController();
  final _name = TextEditingController();
  final _docNo = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();

  final List<Uint8List> _images = [];
  String _docTyp = 'NRIC';
  bool _savePersonal = false;

  _Stage _stage = _Stage.idle;
  bool _verifying = false;
  String? _sessionId;
  String? _ticket;
  String? _overlayError;

  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _detail.text = widget.subject.detail;
    _resolveLocation();
    _prefillPersonal();
  }

  void _resolveLocation() {
    final parts = widget.latLng.split(',');
    final lat = parts.length == 2 ? double.tryParse(parts[0].trim()) : null;
    final lng = parts.length == 2 ? double.tryParse(parts[1].trim()) : null;
    if (lat == null || lng == null) {
      _inMalaysia = false;
      _locationLabel = MyGeo.suriaKlccLabel;
      return;
    }
    _inMalaysia = MyGeo.inMalaysia(lat, lng);
    if (!_inMalaysia) {
      _locationLabel = MyGeo.suriaKlccLabel;
      return;
    }
    _locationLabel = widget.location; // fallback until the geocode lands
    MyGeo.streetName(lat, lng).then((s) {
      if (mounted && s != null && s.isNotEmpty) {
        setState(() => _locationLabel = s);
      }
    });
  }

  Future<void> _prefillPersonal() async {
    final token = await _identity.token();
    if (token == null) return;
    final pd = await _pdClient.load(token);
    if (pd == null || !mounted) return;
    setState(() {
      final d = pd.doc;
      _docTyp = d.docTyp;
      if (d.docNo.isNotEmpty) _docNo.text = d.docNo;
      if (pd.phone != null) _phone.text = pd.phone!;
      if (pd.email != null) _email.text = pd.email!;
    });
  }

  @override
  void dispose() {
    for (final c in [_detail, _name, _docNo, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_images.length >= _maxImages) return;
    try {
      final x = await _picker.pickImage(source: source, maxWidth: 1600);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > _maxImageBytes) {
        _toast('Image too large (max 10MB)');
        return;
      }
      setState(() => _images.add(Uint8List.fromList(bytes)));
    } catch (_) {
      _toast('Could not open gallery / camera');
    }
  }

  void _showImageSourceSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: YeKe.cream,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.3,
        minChildSize: 0.2,
        maxChildSize: 0.5,
        builder: (_, scroll) => ListView(
          controller: scroll,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library, color: YeKe.night),
              title: const Text(
                'Add from library',
                style: TextStyle(color: YeKe.night),
              ),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera, color: YeKe.night),
              title: const Text(
                'Take photo',
                style: TextStyle(color: YeKe.night),
              ),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _toast(String msg) {
    YekeToast.show(msg);
  }

  Future<void> _send() async {
    if (_stage != _Stage.idle) return;
    FocusScope.of(context).unfocus();

    final token = await _identity.token();
    if (token == null) {
      YekeToast.show(
        'Link your account to submit a grievance',
        actionLabel: 'Link',
        onAction: () =>
            showLinkAccountModal(context, behindBottomBar: true),
      );
      return;
    }

    setState(() {
      _stage = _Stage.sending;
      _overlayError = null;
    });

    final draft = GrievanceDraft(
      subject: widget.subject,
      detail: _detail.text.trim(),
      location: widget.location,
      latLng: widget.latLng,
      municipal: widget.municipal,
      targetId: widget.targetId,
      targetOri: widget.targetOri,
      cascade: widget.cascade,
      personal: PersonalDetails(
        name: _name.text.trim(),
        docTyp: _docTyp,
        docNo: _docNo.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim(),
      ),
    );

    final res = await _client.begin(token, draft);
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _stage = _Stage.idle;
        _overlayError = res.message.isEmpty ? 'Failed to send' : res.message;
      });
      _toast(_overlayError!);
      return;
    }
    // Save photos to our R2 (grievances/<user>). Fail-soft: not required for
    // the SISPAA ticket, so a failed upload never blocks the OTP.
    for (var i = 0; i < _images.length; i++) {
      await _client.uploadPhoto(
        token: token,
        sessionId: res.sessionId!,
        bytes: _images[i],
        filename: 'grievance_$i.jpg',
      );
    }
    if (!mounted) return;
    setState(() {
      _sessionId = res.sessionId;
      _stage = _Stage.otp;
    });
  }

  Future<void> _verify(String code) async {
    if (_sessionId == null || _verifying) return;
    setState(() => _verifying = true);

    final token = await _identity.token();
    if (token == null) {
      setState(() => _verifying = false);
      _toast('Session expired. Please sign in again.');
      return;
    }

    final res = await _client.finish(
      token,
      sessionId: _sessionId!,
      code: code,
    );
    if (!mounted) return;
    if (!res.ok || res.ticketId == null || res.ticketId!.isEmpty) {
      setState(() => _verifying = false);
      _toast(
        res.message.isEmpty ? 'Wrong OTP / session expired. Try again.' : res.message,
      );
      return;
    }
    setState(() {
      _ticket = res.ticketId;
      _stage = _Stage.idle;
      _verifying = false;
    });
    // First grievance with the checkbox ON persists the identity block for
    // pre-fill next time. Fail-soft: a failed save never hides the ticket.
    if (_savePersonal) {
      await _pdClient.save(
        token,
        PersonalData(
          ic: _docTyp == 'NRIC' ? _docNo.text.trim() : null,
          passportNo: _docTyp == 'PASS' ? _docNo.text.trim() : null,
          phone: _phone.text.trim(),
          email: _email.text.trim(),
        ),
      );
    }
  }

  void _dismiss() {
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Once a ticket lands, the form is gone — only the success view remains.
    final ticket = _ticket;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [YeKe.night, YeKe.bg1],
              ),
            ),
          ),
          const Positioned.fill(child: GrainOverlay()),
          SafeArea(
            child: ticket != null
                ? _TicketView(
                    ticket: ticket,
                    onCopy: () {
                      Clipboard.setData(ClipboardData(text: ticket));
                      _toast('Ticket ID copied');
                    },
                    onOpenSispaa: _openSispaa,
                    onDismiss: _dismiss,
                  )
                : _ReportForm(
                    subject: widget.subject,
                    detail: _detail,
                    name: _name,
                    docNo: _docNo,
                    phone: _phone,
                    email: _email,
                    docTyp: _docTyp,
                    onDocTyp: (v) => setState(() => _docTyp = v),
                    images: _images,
                    onAddImage: _showImageSourceSheet,
                    onRemoveImage: (i) => setState(() => _images.removeAt(i)),
                    savePersonal: _savePersonal,
                    onSavePersonal: (v) => setState(() => _savePersonal = v),
                    onSend: _send,
                    inMalaysia: _inMalaysia,
                    locationLabel: _locationLabel,
                  ),
          ),

          // The send/OTP overlay — black during send, tinting to oddish once
          // the OTP modal is up.
          if (_stage != _Stage.idle)
            Positioned.fill(
              child: _SendOverlay(
                showOtp: _stage == _Stage.otp,
                verifying: _verifying,
                phone: _phone.text,
                onVerify: _verify,
              ),
            ),

        ],
      ),
    );
  }

  Future<void> _openSispaa() async {
    // check.do is a POST form keyed on `cpId` (the ID Tiket) + the NRIC you
    // filed with (`rqDocTyp` / `rqDocNo`). Verified against the live render:
    // `cpId` is server-rendered empty and bound to no GET param, so there is no
    // reliable URL pre-fill — the copy button + paste into `cpId` is the path.
    final uri = Uri.parse(
      'https://pcb.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/check.do',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

// ── Report form ──────────────────────────────────────────────────────────

class _ReportForm extends StatelessWidget {
  const _ReportForm({
    required this.subject,
    required this.detail,
    required this.name,
    required this.docNo,
    required this.phone,
    required this.email,
    required this.docTyp,
    required this.onDocTyp,
    required this.images,
    required this.onAddImage,
    required this.onRemoveImage,
    required this.savePersonal,
    required this.onSavePersonal,
    required this.onSend,
    required this.inMalaysia,
    required this.locationLabel,
  });

  final GrievanceSubject subject;
  final TextEditingController detail;
  final TextEditingController name;
  final TextEditingController docNo;
  final TextEditingController phone;
  final TextEditingController email;
  final String docTyp;
  final ValueChanged<String> onDocTyp;
  final List<Uint8List> images;
  final VoidCallback onAddImage;
  final ValueChanged<int> onRemoveImage;
  final bool savePersonal;
  final ValueChanged<bool> onSavePersonal;
  final VoidCallback onSend;
  final bool inMalaysia;
  final String locationLabel;

  @override
  Widget build(BuildContext context) {
    final gutter = Breakpoints.isDesktop(context)
        ? ContentWidth.gutterDesktop
        : ContentWidth.gutterMobile;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 32),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: YeKe.sub),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Grievance Report',
                    style: TextStyle(
                      color: YeKe.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'Faculty',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                inMalaysia
                    ? "You're in Malaysia"
                    : "You're outside of Malaysia",
                style: TextStyle(
                  color: inMalaysia ? YeKe.oddish : YeKe.door,
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                locationLabel,
                style: const TextStyle(color: YeKe.white, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                subject.subject,
                style: const TextStyle(color: YeKe.stand, fontSize: 14),
              ),
              const SizedBox(height: 16),

              _label('Details'),
              _box(
                child: TextField(
                  controller: detail,
                  minLines: 4,
                  maxLines: 8,
                  style: const TextStyle(color: YeKe.night, fontSize: 15),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    hintText: 'Describe your grievance…',
                    hintStyle: TextStyle(color: YeKe.leather),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              _label('Photos (max 5)'),
              _ImageGrid(
                images: images,
                onAdd: onAddImage,
                onRemove: onRemoveImage,
              ),
              const SizedBox(height: 24),

              const Divider(color: YeKe.stroke, thickness: 1),
              const SizedBox(height: 20),

              _label('Personal details'),
              const SizedBox(height: 8),
              // Max 4 columns: name (4) | id-type (1) + id-no (3) | phone (2) + email (2).
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: _field(
                      controller: name,
                      hint: 'Full name',
                      keyboardType: TextInputType.name,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: _DocTypeField(value: docTyp, onChanged: onDocTyp),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _field(
                      controller: docNo,
                      hint: 'ID number',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _field(
                      controller: phone,
                      hint: 'Phone number',
                      keyboardType: TextInputType.phone,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _field(
                      controller: email,
                      hint: 'Email',
                      keyboardType: TextInputType.emailAddress,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Checkbox(
                    value: savePersonal,
                    onChanged: (v) => onSavePersonal(v ?? false),
                    activeColor: YeKe.rotom,
                    checkColor: YeKe.white,
                  ),
                  const Expanded(
                    child: Text(
                      'Save personal data for future grievances?',
                      style: TextStyle(color: YeKe.sub, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              GestureDetector(
                onTap: onSend,
                child: Container(
                  height: 52,
                  decoration: BoxDecoration(
                    color: YeKe.rotom,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Send',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFamily: 'Faculty',
                      color: YeKe.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'This is not legal advice. You are responsible for the '
                'accuracy of this grievance.',
                textAlign: TextAlign.center,
                style: TextStyle(color: YeKe.sub, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String t) => Text(
    t,
    style: const TextStyle(
      color: YeKe.white,
      fontSize: 13,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _box({required Widget child}) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: YeKe.white,
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );

  Widget _field({
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: YeKe.white,
      borderRadius: BorderRadius.circular(8),
    ),
    child: TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(color: YeKe.night, fontSize: 15),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(color: YeKe.leather, fontSize: 14),
      ),
    ),
  );
}

class _DocTypeField extends StatefulWidget {
  const _DocTypeField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_DocTypeField> createState() => _DocTypeFieldState();
}

class _DocTypeFieldState extends State<_DocTypeField> {
  final LayerLink _link = LayerLink();
  final GlobalKey _key = GlobalKey();

  Future<void> _open() async {
    final v = await showAnchoredDropdown<String>(
      context: context,
      link: _link,
      anchorKey: _key,
      width: 150,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _opt('NRIC', 'MyKad'),
          _opt('PASS', 'Passport'),
        ],
      ),
    );
    if (v != null) widget.onChanged(v);
  }

  Widget _opt(String v, String label) => InkWell(
    onTap: () => Navigator.of(context).pop(v),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Text(
        label,
        style: const TextStyle(color: YeKe.white, fontSize: 14),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: GestureDetector(
        key: _key,
        onTap: _open,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: YeKe.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.value == 'NRIC' ? 'MyKad' : 'Passport',
                  style: const TextStyle(color: YeKe.night, fontSize: 14),
                ),
              ),
              const Icon(Icons.arrow_drop_down, color: YeKe.leather),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({
    required this.images,
    required this.onAdd,
    required this.onRemove,
  });

  final List<Uint8List> images;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[];
    for (var i = 0; i < images.length; i++) {
      tiles.add(
        Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(images[i], fit: BoxFit.cover),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: GestureDetector(
                onTap: () => onRemove(i),
                child: const CircleAvatar(
                  radius: 12,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (images.length < 5) {
      tiles.add(
        GestureDetector(
          onTap: onAdd,
          child: Container(
            decoration: BoxDecoration(
              color: YeKe.glass,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: YeKe.stroke),
            ),
            child: const Icon(Icons.add_a_photo, color: YeKe.sub, size: 28),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: tiles,
    );
  }
}

// ── Send + OTP overlay ───────────────────────────────────────────────────

class _SendOverlay extends StatelessWidget {
  const _SendOverlay({
    required this.showOtp,
    required this.verifying,
    required this.phone,
    required this.onVerify,
  });

  final bool showOtp;
  final bool verifying;
  final String phone;
  final ValueChanged<String> onVerify;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
      // Tint: black while sending → oddish once the OTP modal is up.
      color: showOtp
          ? YeKe.oddish.withValues(alpha: 0.92)
          : Colors.black.withValues(alpha: 0.92),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: BackdropFilter(
                    filter: YeKeFilters.blurMd,
                    child: Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const YeKeBrain(width: 96),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (!showOtp)
                  const Text(
                    'Sending grievance…',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  )
                else
                  _OtpModal(
                    verifying: verifying,
                    phone: phone,
                    onVerify: onVerify,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── OTP modal ────────────────────────────────────────────────────────────

class _OtpModal extends StatefulWidget {
  const _OtpModal({
    required this.verifying,
    required this.phone,
    required this.onVerify,
  });

  final bool verifying;
  final String phone;
  final ValueChanged<String> onVerify;

  @override
  State<_OtpModal> createState() => _OtpModalState();
}

class _OtpModalState extends State<_OtpModal> {
  final _boxes = List.generate(6, (_) => TextEditingController());
  final _nodes = List.generate(6, (_) => FocusNode());

  @override
  void dispose() {
    for (final c in _boxes) {
      c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _changed(int i, String v) {
    if (v.isNotEmpty && i < 5) {
      _nodes[i + 1].requestFocus();
    }
    if (v.isEmpty && i > 0) {
      _nodes[i - 1].requestFocus();
    }
  }

  String get _code => _boxes.map((c) => c.text).join();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'OTP sent to ${widget.phone}',
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(6, (i) {
              return Container(
                width: 42,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                child: TextField(
                  controller: _boxes[i],
                  focusNode: _nodes[i],
                  autofocus: i == 0,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  maxLength: 1,
                  style: const TextStyle(color: YeKe.night, fontSize: 20),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: YeKe.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => _changed(i, v),
                ),
              );
            }),
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _code.length == 6 && !widget.verifying
                ? () => widget.onVerify(_code)
                : null,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: YeKe.rotom.withValues(
                  alpha: _code.length == 6 && !widget.verifying ? 1 : 0.5,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: widget.verifying
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Verify OTP',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'Faculty',
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Ticket screen ────────────────────────────────────────────────────────

class _TicketView extends StatelessWidget {
  const _TicketView({
    required this.ticket,
    required this.onCopy,
    required this.onOpenSispaa,
    required this.onDismiss,
  });

  final String ticket;
  final VoidCallback onCopy;
  final VoidCallback onOpenSispaa;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Congratulations. Your grievance has been submitted.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: YeKe.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Your ticket ID:',
                style: TextStyle(color: YeKe.sub, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ticket,
                    style: const TextStyle(
                      color: YeKe.stand,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      fontFamily: 'Faculty',
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: onCopy,
                    icon: const Icon(Icons.copy, color: YeKe.sub, size: 20),
                    tooltip: 'Salin ID',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Your grievance is saved in profile.',
                style: TextStyle(color: YeKe.sub, fontSize: 13),
              ),
              const SizedBox(height: 20),
              TextButton(
                onPressed: onOpenSispaa,
                child: const Text(
                  'go to SISPAA',
                  style: TextStyle(
                    color: YeKe.glow,
                    fontSize: 15,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: onDismiss,
                child: const Text(
                  'Dismiss',
                  style: TextStyle(color: YeKe.sub, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
