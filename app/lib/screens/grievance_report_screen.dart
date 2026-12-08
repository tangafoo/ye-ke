import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/grievance_client.dart';
import '../api/personal_data_client.dart';
import '../config.dart';
import '../models/agency.dart';
import '../models/grievance.dart';
import '../services/yeke_toast.dart';
import '../services/geo.dart';
import '../services/identity_service.dart';
import '../theme/breakpoints.dart';
import '../theme/filters.dart';
import '../theme/sway.dart';
import '../theme/ye_ke.dart';
import '../widgets/anchored_dropdown.dart';
import '../widgets/discard_confirmation_modal.dart';
import '../widgets/link_account_modal.dart';
import '../widgets/live_pulse_dot.dart';
import '../widgets/personal_data_chip.dart';

/// The grievance wizard: subject/evidence → personal details → reporting agency
/// → ticket receipt. Sending from section C opens the brain/OTP overlay; a
/// successful submission advances to section D without replacing the static
/// page header or footer.
class GrievanceReportScreen extends StatefulWidget {
  const GrievanceReportScreen({
    super.key,
    required this.subject,
    required this.location,
    required this.latLng,
    required this.agencies,
  });

  final GrievanceSubject subject;
  final String location;
  final String latLng;
  final List<GrievanceAgency> agencies;

  @override
  State<GrievanceReportScreen> createState() => _GrievanceReportScreenState();
}

enum _Stage { idle, sending, otp }

enum _ReportField { subject, details, name, document, phone, email, agency }

void _resetTextFieldToStart(TextEditingController controller) {
  controller.selection = const TextSelection.collapsed(offset: 0);
}

class _GrievanceReportScreenState extends State<GrievanceReportScreen> {
  static const _maxImages = 5;
  static const _maxImageBytes = 10 << 20; // 10 MB

  final _identity = IdentityService();
  final _client = GrievanceClient(baseUrl: apiBaseUrl);
  final _pdClient = PersonalDataClient(baseUrl: apiBaseUrl);

  bool _inMalaysia = true;
  String _locationLabel = '';

  final _subject = TextEditingController();
  final _detail = TextEditingController();
  final _name = TextEditingController();
  final _docNo = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _subjectFocus = FocusNode();
  final _detailsFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _documentFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();
  Map<_ReportField, String> _fieldErrors = {};

  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _malaysianMobilePattern = RegExp(r'^01\d{8,9}$');

  final List<Uint8List> _images = [];
  String _docTyp = 'NRIC';
  bool _savePersonal = false;
  bool _personalSaved = false;
  bool _personalLoaded = false;
  bool _savingPersonal = false;
  int _selectedAgency = 0;
  int _sectionIndex = 0;

  GrievanceAgency get _agency => widget.agencies[_selectedAgency];

  _Stage _stage = _Stage.idle;
  bool _verifying = false;
  String? _sessionId;
  String? _ticket;
  String? _overlayError;

  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _subject.text = widget.subject.subject;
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
    final pd = token == null ? null : await _pdClient.load(token);
    if (!mounted) return;
    setState(() {
      if (pd != null) {
        final d = pd.doc;
        _docTyp = d.docTyp;
        if (_name.text.trim().isEmpty && pd.fullName != null) {
          _name.text = pd.fullName!;
        }
        if (d.docNo.isNotEmpty) _docNo.text = d.docNo;
        if (pd.phone != null) _phone.text = pd.phone!;
        if (pd.email != null) _email.text = pd.email!;

        // Lock the section only when the saved block passes the same rules as
        // the form; a partial or invalid save must stay editable.
        final savedDocOk = d.docTyp == 'NRIC'
            ? RegExp(r'^\d{12}$').hasMatch(d.docNo)
            : d.docNo.isNotEmpty;
        _personalSaved =
            (pd.fullName?.trim().isNotEmpty ?? false) &&
            savedDocOk &&
            _malaysianMobilePattern.hasMatch(
              _normalizeMobile(pd.phone ?? ''),
            ) &&
            _emailPattern.hasMatch((pd.email ?? '').trim());
        if (_personalSaved) _savePersonal = true;
      }
      // Even a failed load must release the checkbox; otherwise it stays
      // disabled for the rest of the session.
      _personalLoaded = true;
    });
  }

  /// All personal fields are required before the checkbox can save them.
  Map<_ReportField, String> _validatePersonalData() {
    final errors = <_ReportField, String>{};

    if (_name.text.trim().isEmpty) {
      errors[_ReportField.name] = 'Enter your full name.';
    }

    final document = _docNo.text.trim();
    if (document.isEmpty) {
      errors[_ReportField.document] = _docTyp == 'PASS'
          ? 'Enter your passport number.'
          : 'Enter your MyKad number.';
    } else if (_docTyp == 'NRIC' && !RegExp(r'^\d{12}$').hasMatch(document)) {
      errors[_ReportField.document] = 'MyKad number must be 12 digits.';
    }

    if (!_malaysianMobilePattern.hasMatch(_normalizeMobile(_phone.text))) {
      errors[_ReportField.phone] = 'Enter your mobile number.';
    }

    final email = _email.text.trim();
    if (email.isEmpty) {
      errors[_ReportField.email] = 'Enter your email address.';
    } else if (!_emailPattern.hasMatch(email)) {
      errors[_ReportField.email] = 'Enter a valid email address.';
    }

    return errors;
  }

  bool _showPersonalErrors(Map<_ReportField, String> errors) {
    if (errors.isEmpty) return false;
    final firstField = errors.keys.first;
    setState(() {
      _fieldErrors = {..._fieldErrors, ...errors};
      _sectionIndex = 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final focus = _focusFor(firstField);
      if (focus != null) FocusScope.of(context).requestFocus(focus);
    });
    return true;
  }

  /// Saves the current Section B values to the profile. The checkbox is the
  /// trigger, so this always reflects what is on screen.
  Future<bool> _savePersonalData() async {
    final token = await _identity.token();
    if (token == null) {
      _toast('Link your account to save personal data');
      return false;
    }
    setState(() => _savingPersonal = true);
    final saved = await _pdClient.save(
      token,
      PersonalData(
        fullName: _name.text.trim(),
        ic: _docTyp == 'NRIC' ? _docNo.text.trim() : null,
        passportNo: _docTyp == 'PASS' ? _docNo.text.trim() : null,
        phone: _normalizeMobile(_phone.text),
        email: _email.text.trim(),
      ),
    );
    if (!mounted) return saved;
    setState(() {
      _savingPersonal = false;
      if (saved) {
        _personalSaved = true;
        _savePersonal = true;
      }
    });
    if (!saved) _toast('Could not save personal datas - try again later!');
    return saved;
  }

  void _setSavePersonal(bool value) {
    if (_savingPersonal || !_personalLoaded) return;
    if (!value) {
      setState(() => _savePersonal = false);
      return;
    }
    if (_showPersonalErrors(_validatePersonalData())) return;
    setState(() => _savePersonal = true);
    unawaited(
      _savePersonalData().then((saved) {
        if (!saved && mounted) setState(() => _savePersonal = false);
      }),
    );
  }

  /// Editing a personal field invalidates the "Saved" badge: the on-screen
  /// values no longer match what the profile holds. Recheck to save them.
  void _onPersonalEdited() {
    if (!_savePersonal) return;
    setState(() => _savePersonal = false);
  }

  @override
  void dispose() {
    for (final c in [_subject, _detail, _name, _docNo, _phone, _email]) {
      c.dispose();
    }
    for (final node in [
      _subjectFocus,
      _detailsFocus,
      _nameFocus,
      _documentFocus,
      _phoneFocus,
      _emailFocus,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final remaining = _maxImages - _images.length;
    if (remaining <= 0) return;

    try {
      if (source == ImageSource.gallery) {
        final files = await _picker.pickMultiImage(
          maxWidth: 1600,
          limit: remaining,
        );
        if (!mounted || files.isEmpty) return;

        final selected = <Uint8List>[];
        for (final file in files.take(remaining)) {
          try {
            final bytes = await file.readAsBytes();
            if (bytes.length > _maxImageBytes) {
              _toast('Image too large (max 10MB)');
              continue;
            }
            selected.add(Uint8List.fromList(bytes));
          } catch (_) {
            _toast('Could not read one of the selected photos');
          }
        }
        if (selected.isNotEmpty && mounted) {
          setState(() => _images.addAll(selected));
        }
        return;
      }

      final x = await _picker.pickImage(source: source, maxWidth: 1600);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > _maxImageBytes) {
        _toast('Image too large (max 10MB)');
        return;
      }
      setState(() => _images.add(Uint8List.fromList(bytes)));
    } catch (_) {
      if (mounted) _toast('Could not open gallery / camera');
    }
  }

  void _showImageSourceSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: YeKe.cream,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library, color: YeKe.night),
              title: const Text(
                'Add from library',
                style: TextStyle(color: YeKe.night),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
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
                Navigator.of(sheetContext).pop();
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

  String _normalizeMobile(String raw) {
    var value = raw.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('+60')) {
      value = '0${value.substring(3)}';
    } else if (value.startsWith('60')) {
      value = '0${value.substring(2)}';
    }
    return value;
  }

  Map<_ReportField, String> _validateDraft() {
    final errors = <_ReportField, String>{};

    final subject = _subject.text.trim();
    if (subject.length < 4) {
      errors[_ReportField.subject] = 'Subject must be at least 4 characters.';
    } else if (subject.length > 200) {
      errors[_ReportField.subject] = 'Subject must be 200 characters or fewer.';
    }

    final details = _detail.text.trim();
    if (details.isEmpty) {
      errors[_ReportField.details] = 'Enter the grievance details.';
    } else if (details.length >= 500) {
      errors[_ReportField.details] = 'Details must be under 500 characters.';
    }

    if (_name.text.trim().isEmpty) {
      errors[_ReportField.name] = 'Enter your full name.';
    }

    final document = _docNo.text.trim();
    if (document.isEmpty) {
      errors[_ReportField.document] = _docTyp == 'PASS'
          ? 'Enter your passport number.'
          : 'Enter your MyKad number.';
    } else if (_docTyp == 'NRIC' && !RegExp(r'^\d{12}$').hasMatch(document)) {
      errors[_ReportField.document] = 'MyKad number must be 12 digits.';
    }

    if (!_malaysianMobilePattern.hasMatch(_normalizeMobile(_phone.text))) {
      errors[_ReportField.phone] = 'Enter your mobile number.';
    }

    final email = _email.text.trim();
    if (email.isEmpty) {
      errors[_ReportField.email] = 'Enter your email address.';
    } else if (!_emailPattern.hasMatch(email)) {
      errors[_ReportField.email] = 'Enter a valid email address.';
    }

    if (widget.agencies.isEmpty ||
        _selectedAgency < 0 ||
        _selectedAgency >= widget.agencies.length) {
      errors[_ReportField.agency] = 'Select an agency.';
    }

    return errors;
  }

  int _sectionFor(_ReportField field) => switch (field) {
    _ReportField.subject || _ReportField.details => 0,
    _ReportField.name ||
    _ReportField.document ||
    _ReportField.phone ||
    _ReportField.email => 1,
    _ReportField.agency => 2,
  };

  FocusNode? _focusFor(_ReportField field) => switch (field) {
    _ReportField.subject => _subjectFocus,
    _ReportField.details => _detailsFocus,
    _ReportField.name => _nameFocus,
    _ReportField.document => _documentFocus,
    _ReportField.phone => _phoneFocus,
    _ReportField.email => _emailFocus,
    _ReportField.agency => null,
  };

  void _unfocusFormFields() {
    if (_subjectFocus.hasFocus) {
      _resetTextFieldToStart(_subject);
    } else if (_detailsFocus.hasFocus) {
      _resetTextFieldToStart(_detail);
    } else if (_nameFocus.hasFocus) {
      _resetTextFieldToStart(_name);
    } else if (_documentFocus.hasFocus) {
      _resetTextFieldToStart(_docNo);
    } else if (_phoneFocus.hasFocus) {
      _resetTextFieldToStart(_phone);
    } else if (_emailFocus.hasFocus) {
      _resetTextFieldToStart(_email);
    }
    FocusScope.of(context).unfocus();
  }

  void _clearFieldError(_ReportField field) {
    if (!_fieldErrors.containsKey(field)) return;
    setState(() {
      _fieldErrors = Map.of(_fieldErrors)..remove(field);
    });
  }

  void _selectAgency(int index) {
    setState(() {
      _selectedAgency = index;
      _fieldErrors = Map.of(_fieldErrors)..remove(_ReportField.agency);
    });
  }

  void _changeDocType(String value) {
    setState(() {
      _docTyp = value;
      _fieldErrors = Map.of(_fieldErrors)..remove(_ReportField.document);
    });
  }

  Future<void> _send() async {
    if (_stage != _Stage.idle) return;
    _unfocusFormFields();

    final errors = _validateDraft();
    if (errors.isNotEmpty) {
      final firstField = errors.keys.first;
      setState(() {
        _fieldErrors = errors;
        _sectionIndex = _sectionFor(firstField);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final focus = _focusFor(firstField);
        if (focus != null) FocusScope.of(context).requestFocus(focus);
      });
      return;
    }

    if (_fieldErrors.isNotEmpty) {
      setState(() => _fieldErrors = {});
    }

    final token = await _identity.token();
    if (token == null) {
      YekeToast.show(
        'Link your account to submit a grievance',
        actionLabel: 'Link',
        onAction: () => showLinkAccountModal(context, behindBottomBar: true),
      );
      return;
    }

    // The personal-data checkbox saves immediately; nothing to write here.
    if (!mounted) return;

    setState(() {
      _stage = _Stage.sending;
      _overlayError = null;
    });

    final draft = GrievanceDraft(
      subject: widget.subject,
      subjectText: _subject.text.trim(),
      detail: _detail.text.trim(),
      location: widget.location,
      latLng: widget.latLng,
      municipal: _agency.municipal,
      targetId: _agency.targetId,
      targetOri: _agency.targetOri,
      cascade: _agency.cascade,
      personal: PersonalDetails(
        name: _name.text.trim(),
        docTyp: _docTyp,
        docNo: _docNo.text.trim(),
        phone: _normalizeMobile(_phone.text),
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

    final res = await _client.finish(token, sessionId: _sessionId!, code: code);
    if (!mounted) return;
    if (!res.ok || res.ticketId == null || res.ticketId!.isEmpty) {
      setState(() => _verifying = false);
      _toast(
        res.message.isEmpty
            ? 'Wrong OTP / session expired. Try again.'
            : res.message,
      );
      return;
    }
    setState(() {
      _ticket = res.ticketId;
      _stage = _Stage.idle;
      _verifying = false;
      _sectionIndex = 3;
    });
  }

  void _dismiss() {
    Navigator.of(context).pop();
  }

  void _backSection() {
    _unfocusFormFields();
    unawaited(_confirmDiscard());
  }

  void _previousSection() {
    _unfocusFormFields();
    if (_sectionIndex > 0) setState(() => _sectionIndex--);
  }

  Future<void> _confirmDiscard() async {
    var discard = false;
    await showDiscardConfirmationModal(
      context,
      onConfirm: () async => discard = true,
    );
    if (!mounted || !discard) return;
    Navigator.of(context).pop();
  }

  void _advanceSection() {
    _unfocusFormFields();
    if (_ticket != null) {
      if (_sectionIndex < 3) {
        setState(() => _sectionIndex++);
      } else {
        _dismiss();
      }
      return;
    }
    if (_sectionIndex < 2) {
      setState(() => _sectionIndex++);
    } else if (_sectionIndex == 2) {
      _send();
    } else {
      _dismiss();
    }
  }

  void _selectSection(int index) {
    if (index < 0 || index > 3) return;
    // The ticket-receipt section isn't available until submission succeeds.
    if (index == 3 && _ticket == null) return;
    _unfocusFormFields();
    setState(() => _sectionIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final systemInsets = MediaQuery.viewPaddingOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: YeKe.night,
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarColor: YeKe.cream,
        systemNavigationBarDividerColor: YeKe.cream,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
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
            if (systemInsets.bottom > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: systemInsets.bottom,
                child: ColoredBox(color: YeKe.cream.withValues(alpha: 0.95)),
              ),
            Positioned.fill(
              child: SafeArea(
                child: _ReportForm(
                  subject: _subject,
                  subjectLabel: widget.subject.label.toUpperCase(),
                  reportTitle:
                      kAppraisalSubjects.any(
                        (option) => option.id == widget.subject.id,
                      )
                      ? 'A Report'
                      : 'G Report',
                  subjectAccent: switch (widget.subject.cpTyp) {
                    GrievanceSubject.complaint => YeKe.door,
                    GrievanceSubject.appreciation => YeKe.oddish,
                    GrievanceSubject.suggestion => YeKe.glow,
                    _ => YeKe.door,
                  },
                  imageAsset: widget.subject.imageAsset,
                  municipal: _agency.displayName,
                  agencies: widget.agencies,
                  selectedAgency: _selectedAgency,
                  onSelectAgency: _selectAgency,
                  detail: _detail,
                  name: _name,
                  docNo: _docNo,
                  phone: _phone,
                  email: _email,
                  docTyp: _docTyp,
                  onDocTyp: _changeDocType,
                  images: _images,
                  onAddImage: _showImageSourceSheet,
                  onRemoveImage: (i) => setState(() => _images.removeAt(i)),
                  savePersonal: _savePersonal,
                  personalSaved: _personalSaved,
                  savingPersonal: _savingPersonal,
                  personalLoaded: _personalLoaded,
                  onSavePersonal: _setSavePersonal,
                  fieldErrors: _fieldErrors,
                  subjectFocus: _subjectFocus,
                  detailsFocus: _detailsFocus,
                  nameFocus: _nameFocus,
                  documentFocus: _documentFocus,
                  phoneFocus: _phoneFocus,
                  emailFocus: _emailFocus,
                  onFieldEdited: _clearFieldError,
                  onPersonalEdited: _onPersonalEdited,
                  inMalaysia: _inMalaysia,
                  locationLabel: _locationLabel,
                  sectionIndex: _sectionIndex,
                  ticket: _ticket,
                  onBack: _backSection,
                  onPreviousSection: _previousSection,
                  onSectionSelect: _selectSection,
                  onStepAction: _advanceSection,
                  onCopyTicket: () {
                    final ticket = _ticket;
                    if (ticket == null) return;
                    Clipboard.setData(ClipboardData(text: ticket));
                    _toast('Ticket ID copied');
                  },
                  onOpenSispaa: _openSispaa,
                ),
              ),
            ),

            // Personal-data save in flight: a centred spinner, no scrim and no
            // input blocking.
            if (_savingPersonal)
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: YeKe.stand,
                      ),
                    ),
                  ),
                ),
              ),

            // The send/OTP overlay — black during send, tinting to oddish once
            // the OTP modal is up.
            if (_stage != _Stage.idle)
              Positioned.fill(
                child: _SendOverlay(
                  showOtp: _stage == _Stage.otp,
                  verifying: _verifying,
                  email: _email.text.trim(),
                  onVerify: _verify,
                ),
              ),
          ],
        ),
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
    required this.subjectLabel,
    required this.reportTitle,
    required this.subjectAccent,
    this.imageAsset,
    required this.municipal,
    required this.agencies,
    required this.selectedAgency,
    required this.onSelectAgency,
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
    required this.personalSaved,
    required this.savingPersonal,
    required this.personalLoaded,
    required this.onSavePersonal,
    required this.fieldErrors,
    required this.subjectFocus,
    required this.detailsFocus,
    required this.nameFocus,
    required this.documentFocus,
    required this.phoneFocus,
    required this.emailFocus,
    required this.onFieldEdited,
    required this.onPersonalEdited,
    required this.inMalaysia,
    required this.locationLabel,
    required this.sectionIndex,
    required this.ticket,
    required this.onBack,
    required this.onPreviousSection,
    required this.onSectionSelect,
    required this.onStepAction,
    required this.onCopyTicket,
    required this.onOpenSispaa,
  });

  final TextEditingController subject;
  final String subjectLabel;
  final String reportTitle;
  final Color subjectAccent;
  final String? imageAsset;
  final String municipal;
  final List<GrievanceAgency> agencies;
  final int selectedAgency;
  final ValueChanged<int> onSelectAgency;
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
  final bool personalSaved;
  final bool savingPersonal;
  final bool personalLoaded;
  final ValueChanged<bool> onSavePersonal;
  final Map<_ReportField, String> fieldErrors;
  final FocusNode subjectFocus;
  final FocusNode detailsFocus;
  final FocusNode nameFocus;
  final FocusNode documentFocus;
  final FocusNode phoneFocus;
  final FocusNode emailFocus;
  final ValueChanged<_ReportField> onFieldEdited;
  final VoidCallback onPersonalEdited;
  final bool inMalaysia;
  final String locationLabel;
  final int sectionIndex;
  final String? ticket;
  final VoidCallback onBack;
  final VoidCallback onPreviousSection;
  final ValueChanged<int> onSectionSelect;
  final VoidCallback onStepAction;
  final VoidCallback onCopyTicket;
  final VoidCallback onOpenSispaa;

  static const _sectionCount = 4;

  @override
  Widget build(BuildContext context) {
    final gutter = Breakpoints.isDesktop(context)
        ? ContentWidth.gutterDesktop
        : ContentWidth.gutterMobile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A000000),
                offset: Offset(0, 10),
                blurRadius: 15,
                spreadRadius: -3,
              ),
              BoxShadow(
                color: Color(0x1A000000),
                offset: Offset(0, 4),
                blurRadius: 6,
                spreadRadius: -4,
              ),
            ],
          ),
          child: _staticHeader(gutter),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
              child: SizedBox.expand(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.02),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey(sectionIndex),
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      24,
                      sectionIndex == 0 ? 0 : gutter,
                      12,
                    ),
                    child: _sectionContent(gutter),
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: images.isEmpty
                ? const SizedBox.shrink(key: ValueKey('empty-photo-preview'))
                : _PhotoPreviewCarousel(
                    key: const ValueKey('photo-preview'),
                    images: images,
                    gutter: gutter,
                  ),
          ),
        ),
        _footer(gutter),
      ],
    );
  }

  /// Fixed page header: only the report section beneath it is switched.
  Widget _staticHeader(double gutter) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        color: YeKe.cream.withValues(alpha: 0.95),
        padding: EdgeInsets.fromLTRB(
          gutter,
          10,
          gutter,
          imageAsset == null ? 8 : 4,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.chevron_left,
                    color: YeKe.night,
                    size: 28,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  onPressed: onBack,
                  tooltip: 'Back',
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reportTitle,
                        style: const TextStyle(
                          color: YeKe.dusky,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'Faculty',
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subjectLabel,
                        style: const TextStyle(
                          fontSize: 10,
                          letterSpacing: 2,
                          fontFamily: 'Faculty',
                          color: YeKe.leather,
                        ),
                      ),
                    ],
                  ),
                ),
                if (imageAsset != null) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 64,
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: subjectAccent.withValues(alpha: 0.8),
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox(width: 30, height: 30),
                        ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(imageAsset!, height: 64),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      Container(
        color: YeKe.dusky,
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!inMalaysia) ...[
                  const Text(
                    "You're outside of Malaysia",
                    style: TextStyle(color: YeKe.door, fontSize: 10),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    locationLabel,
                    style: const TextStyle(color: YeKe.white, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 4, right: 10),
                      child: LivePulseDot(color: YeKe.stand),
                    ),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Reporting to:',
                            style: TextStyle(color: YeKe.stand, fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeIn,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: AlignmentDirectional.centerStart,
                              children: [
                                ...previous,
                                if (current != null) current,
                              ],
                            ),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.12),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: Text(
                              municipal,
                              key: ValueKey(municipal),
                              style: const TextStyle(
                                color: YeKe.astroboy,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      Container(height: 4, color: YeKe.rotom),
    ],
  );

  Widget _sectionContent(double gutter) {
    final section = switch (sectionIndex) {
      0 => _subjectPhotosDetailsSection(gutter),
      1 => _personalDetailsSection(),
      2 => _reportingSection(),
      _ => _TicketView(
        ticket: ticket ?? '',
        onCopy: onCopyTicket,
        onOpenSispaa: onOpenSispaa,
      ),
    };

    // Let the progress dots navigate back after submission for review, but
    // don't allow editing/resending a report that already has a ticket.
    if (ticket != null && sectionIndex < 3) {
      return IgnorePointer(child: section);
    }
    return section;
  }

  /// A — subject, images, and report details.
  Widget _subjectPhotosDetailsSection(double gutter) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsetsDirectional.only(end: gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label('SUBJECT'),
            const SizedBox(height: 8),
            _field(
              controller: subject,
              hint: 'Subject',
              maxLength: 200,
              height: 44,
              focusNode: subjectFocus,
              errorText: fieldErrors[_ReportField.subject],
              onChanged: (_) => onFieldEdited(_ReportField.subject),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Padding(
        padding: EdgeInsetsDirectional.only(end: gutter),
        child: Row(
          children: [
            _label('PHOTOS'),
            const SizedBox(width: 8),
            Text(
              '${images.length}/5',
              style: const TextStyle(
                color: YeKe.astroboy,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                fontFamily: 'Faculty',
              ),
            ),
            const Spacer(),
            _label('(max. 5)'),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _PhotoStrip(
        images: images,
        rightInset: gutter,
        onAdd: onAddImage,
        onRemove: onRemoveImage,
      ),
      const SizedBox(height: 20),
      Padding(
        padding: EdgeInsetsDirectional.only(end: gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label('DETAILS'),
            const SizedBox(height: 8),
            _box(
              hasError: fieldErrors.containsKey(_ReportField.details),
              child: TextField(
                controller: detail,
                focusNode: detailsFocus,
                minLines: 4,
                maxLines: 8,
                inputFormatters: [LengthLimitingTextInputFormatter(499)],
                onTapOutside: (_) {
                  _resetTextFieldToStart(detail);
                  FocusManager.instance.primaryFocus?.unfocus();
                },
                onChanged: (_) => onFieldEdited(_ReportField.details),
                style: const TextStyle(
                  color: YeKe.night,
                  fontSize: 15,
                  fontFamily: 'Faculty',
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  hintText: 'Describe your grievance…',
                  hintStyle: TextStyle(color: YeKe.leather),
                ),
              ),
            ),
            if (fieldErrors[_ReportField.details] case final error?) ...[
              const SizedBox(height: 4),
              _errorText(error),
            ],
          ],
        ),
      ),
    ],
  );

  /// B — complainant identity and optional prefill saving.
  Widget _personalDetailsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisAlignment: MainAxisAlignment.start,
    children: [
      Row(
        children: [
          _label('PERSONAL DETAILS'),
          const Spacer(),
          const PersonalDataChip(),
        ],
      ),
      const SizedBox(height: 16),
      _field(
        controller: name,
        hint: 'Full name',
        keyboardType: TextInputType.name,
        height: 44,
        prefixIcon: const Padding(
          padding: EdgeInsetsDirectional.only(end: 2),
          child: Icon(Icons.person_4, color: YeKe.cement, size: 18),
        ),
        padding: EdgeInsets.symmetric(horizontal: 8),
        focusNode: nameFocus,
        errorText: fieldErrors[_ReportField.name],
        onChanged: (_) {
          onFieldEdited(_ReportField.name);
          onPersonalEdited();
        },
      ),
      const SizedBox(height: 20),
      Row(
        children: [
          _DocTypeField(
            value: docTyp,
            onChanged: (v) {
              onDocTyp(v);
              onPersonalEdited();
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _field(
              controller: docNo,
              hint: docTyp == 'PASS' ? 'Passport No.' : 'IC No.',
              keyboardType: docTyp == 'PASS'
                  ? TextInputType.text
                  : TextInputType.number,
              height: 44,
              focusNode: documentFocus,
              errorText: fieldErrors[_ReportField.document],
              showErrorText: false,
              onChanged: (_) {
                onFieldEdited(_ReportField.document);
                onPersonalEdited();
              },
            ),
          ),
        ],
      ),
      if (fieldErrors[_ReportField.document] case final error?) ...[
        const SizedBox(height: 4),
        _errorText(error),
      ],
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: _field(
              controller: phone,
              hint: 'Phone number',
              keyboardType: TextInputType.phone,
              height: 44,
              focusNode: phoneFocus,
              errorText: fieldErrors[_ReportField.phone],
              onChanged: (_) {
                onFieldEdited(_ReportField.phone);
                onPersonalEdited();
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _field(
              controller: email,
              hint: 'Email',
              keyboardType: TextInputType.emailAddress,
              height: 44,
              focusNode: emailFocus,
              errorText: fieldErrors[_ReportField.email],
              onChanged: (_) {
                onFieldEdited(_ReportField.email);
                onPersonalEdited();
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Checkbox(
            value: savePersonal,
            onChanged: (savingPersonal || !personalLoaded)
                ? null
                : (v) => onSavePersonal(v ?? false),
            activeColor: YeKe.rotom,
            checkColor: YeKe.white,
          ),
          Expanded(
            child: InkWell(
              onTap: (savingPersonal || !personalLoaded)
                  ? null
                  : () => onSavePersonal(!savePersonal),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  (savePersonal && personalSaved)
                      ? 'Saved'
                      : 'Save personal data for future use',
                  style: const TextStyle(color: YeKe.white, fontSize: 13),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '* This will really send an official government form.',
              style: TextStyle(color: YeKe.sub, fontSize: 12),
            ),
            SizedBox(height: 5),
            Text(
              '* Updates sent via email / phone',
              style: TextStyle(color: YeKe.sub, fontSize: 12),
            ),
          ],
        ),
      ),
    ],
  );

  /// C — one selected receiving agency; switching it updates the static header.
  Widget _reportingSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _label('REPORTING TO'),
      const SizedBox(height: 6),
      const Text(
        'Choose one agency for this report.',
        style: TextStyle(color: YeKe.sub, fontSize: 12),
      ),
      if (fieldErrors[_ReportField.agency] case final error?) ...[
        const SizedBox(height: 4),
        _errorText(error),
      ],
      const SizedBox(height: 10),
      for (var i = 0; i < agencies.length; i++)
        InkWell(
          onTap: () => onSelectAgency(i),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: [
              Checkbox(
                value: i == selectedAgency,
                onChanged: (_) => onSelectAgency(i),
                activeColor: YeKe.rotom,
                checkColor: YeKe.white,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      agencies[i].displayName,
                      style: TextStyle(
                        color: i == selectedAgency ? YeKe.white : YeKe.sub,
                        fontSize: 13,
                      ),
                    ),
                    if (agencies[i].english != null)
                      Text(
                        agencies[i].label,
                        style: TextStyle(
                          color: YeKe.sub.withValues(alpha: 0.7),
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _footer(double gutter) => Container(
    decoration: BoxDecoration(
      color: YeKe.cream.withValues(alpha: 0.95),
      border: Border(top: BorderSide(color: YeKe.rotom, width: 4)),
    ),
    padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: YeKe.bg1.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(_sectionCount, (i) {
                  final active = i == sectionIndex;
                  final canSelect = i < 3 || ticket != null;
                  return SizedBox(
                    width: 24,
                    height: 24,
                    child: Tooltip(
                      message: 'Section ${i + 1}',
                      child: Semantics(
                        button: true,
                        enabled: canSelect,
                        label: 'Go to section ${i + 1}',
                        child: InkWell(
                          onTap: canSelect ? () => onSectionSelect(i) : null,
                          customBorder: const CircleBorder(),
                          child: Center(
                            child: i == 3
                                ? Transform.rotate(
                                    angle: 0.7853981633974483,
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      width: active ? 9 : 7,
                                      height: active ? 9 : 7,
                                      decoration: BoxDecoration(
                                        color: YeKe.astroboy.withValues(
                                          alpha: active ? 1 : 0.45,
                                        ),
                                        borderRadius: BorderRadius.circular(1),
                                      ),
                                    ),
                                  )
                                : AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    width: active ? 10 : 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: active
                                          ? YeKe.stand
                                          : YeKe.sub.withValues(alpha: 0.45),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const Spacer(),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.centerEnd,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.12, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: sectionIndex < 2
                  ? Row(
                      key: const ValueKey('footer-arrows'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton.filled(
                          onPressed: sectionIndex == 0
                              ? null
                              : onPreviousSection,
                          tooltip: 'Previous section',
                          style: IconButton.styleFrom(
                            fixedSize: const Size(44, 44),
                            padding: EdgeInsets.zero,
                            backgroundColor: YeKe.dusky,
                            disabledBackgroundColor: YeKe.dusky.withValues(
                              alpha: 0.5,
                            ),
                            foregroundColor: YeKe.white,
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: onStepAction,
                          tooltip: 'Next section',
                          style: IconButton.styleFrom(
                            fixedSize: const Size(44, 44),
                            padding: EdgeInsets.zero,
                            backgroundColor: YeKe.rotom,
                            foregroundColor: YeKe.white,
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    )
                  : KeyedSubtree(
                      key: ValueKey('footer-action-$sectionIndex'),
                      child: _footerActionButton(
                        sectionIndex == 2
                            ? (ticket == null ? 'Send' : 'View ticket')
                            : 'Done',
                      ),
                    ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _footerActionButton(String label) => GestureDetector(
    onTap: onStepAction,
    child: Container(
      width: 112,
      height: 44,
      decoration: BoxDecoration(
        color: YeKe.rotom,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(
          color: YeKe.white,
          fontFamily: 'Faculty',
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  Widget _label(String t) => Text(
    t,
    style: const TextStyle(
      color: YeKe.white,
      fontSize: 11,
      letterSpacing: 1.5,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _box({required Widget child, bool hasError = false}) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: YeKe.white,
      borderRadius: BorderRadius.circular(8),
      border: hasError ? Border.all(color: YeKe.rotom, width: 1.5) : null,
    ),
    child: child,
  );

  Widget _field({
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    int? maxLength,
    double? height,
    Widget? prefixIcon,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 12),
    FocusNode? focusNode,
    String? errorText,
    bool showErrorText = true,
    ValueChanged<String>? onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        height: height,
        alignment: height != null ? AlignmentDirectional.centerStart : null,
        padding: padding,
        decoration: BoxDecoration(
          color: YeKe.white,
          borderRadius: BorderRadius.circular(7),
          border: errorText == null
              ? null
              : Border.all(color: YeKe.rotom, width: 1.5),
        ),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          onTapOutside: (_) {
            _resetTextFieldToStart(controller);
            FocusManager.instance.primaryFocus?.unfocus();
          },
          onChanged: onChanged,
          inputFormatters: [
            if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
          ],
          style: const TextStyle(
            color: YeKe.night,
            fontSize: 15,
            fontFamily: 'Faculty',
          ),
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: true,
            prefixIcon: prefixIcon,
            prefixIconConstraints: prefixIcon == null
                ? null
                : const BoxConstraints(minWidth: 0, minHeight: 0),
            hintText: hint,
            hintStyle: const TextStyle(color: YeKe.leather, fontSize: 14),
          ),
        ),
      ),
      if (errorText != null && showErrorText) ...[
        const SizedBox(height: 4),
        _errorText(errorText),
      ],
    ],
  );

  Widget _errorText(String message) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 8),
    child: Text(
      message,
      style: const TextStyle(color: YeKe.rotom, fontSize: 11),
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
        // Stretch so every option spans the menu and its label starts flush
        // left — the default center alignment indented "MyKad".
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_opt('NRIC', 'MyKad'), _opt('PASS', 'Passport')],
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

  static const _labelStyle = TextStyle(
    color: YeKe.night,
    fontSize: 12,
    fontFamily: 'Faculty',
  );

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: GestureDetector(
        key: _key,
        onTap: _open,
        child: Container(
          height: 44,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: YeKe.white,
            borderRadius: BorderRadius.circular(8),
          ),
          // w-fit: hugs the label so it never wraps. The invisible longest
          // label locks the width — MyKad ↔ Passport doesn't nudge the field.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  const Opacity(
                    opacity: 0,
                    child: Text('Passport', style: _labelStyle),
                  ),
                  Text(
                    widget.value == 'NRIC' ? 'MyKad' : 'Passport',
                    style: _labelStyle,
                  ),
                ],
              ),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_drop_down, color: YeKe.leather),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoStrip extends StatefulWidget {
  const _PhotoStrip({
    required this.images,
    required this.rightInset,
    required this.onAdd,
    required this.onRemove,
  });

  final List<Uint8List> images;
  final double rightInset;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  State<_PhotoStrip> createState() => _PhotoStripState();
}

class _PhotoStripState extends State<_PhotoStrip> {
  final _scrollController = ScrollController();
  late int _lastImageCount;

  @override
  void initState() {
    super.initState();
    _lastImageCount = widget.images.length;
  }

  @override
  void didUpdateWidget(covariant _PhotoStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final imageCount = widget.images.length;
    final addedImage = imageCount > _lastImageCount;
    _lastImageCount = imageCount;
    if (addedImage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Match the square tile size from the former three-column grid.
      final tileSize = (constraints.maxWidth - widget.rightInset - 16) / 3;
      return SizedBox(
        height: tileSize,
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (widget.images.length < 5) _addButton(tileSize),
              if (widget.images.isNotEmpty && widget.images.length < 5)
                const SizedBox(width: 8),
              for (var i = 0; i < widget.images.length; i++) ...[
                _PhotoThumbnail(
                  key: ObjectKey(widget.images[i]),
                  image: widget.images[i],
                  onRemove: () => widget.onRemove(i),
                  size: tileSize,
                ),
                if (i < widget.images.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _addButton(double size) => GestureDetector(
    onTap: widget.onAdd,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: YeKe.glass,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: YeKe.stroke),
      ),
      child: const Icon(Icons.add_a_photo, color: YeKe.sub, size: 28),
    ),
  );
}

class _PhotoPreviewCarousel extends StatelessWidget {
  const _PhotoPreviewCarousel({
    super.key,
    required this.images,
    required this.gutter,
  });

  final List<Uint8List> images;
  final double gutter;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    height: 64,
    color: Colors.black,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 8),
      child: Row(
        children: [
          for (var i = 0; i < images.length; i++) ...[
            _PhotoThumbnail(
              key: ObjectKey(images[i]),
              image: images[i],
              size: 48,
            ),
            if (i < images.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    ),
  );
}

class _PhotoThumbnail extends StatefulWidget {
  const _PhotoThumbnail({
    super.key,
    required this.image,
    required this.size,
    this.onRemove,
  });

  final Uint8List image;
  final double size;
  final VoidCallback? onRemove;

  @override
  State<_PhotoThumbnail> createState() => _PhotoThumbnailState();
}

class _PhotoThumbnailState extends State<_PhotoThumbnail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _removing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _fade = curve;
    _slide = Tween<Offset>(
      begin: const Offset(-0.5, 0),
      end: Offset.zero,
    ).animate(curve);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    if (_removing) return;
    setState(() => _removing = true);
    await _controller.reverse();
    if (mounted) widget.onRemove?.call();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade,
    child: SlideTransition(
      position: _slide,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(widget.image, fit: BoxFit.cover),
              if (widget.onRemove != null)
                Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: _removing ? null : _remove,
                    child: const CircleAvatar(
                      radius: 12,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.close, size: 14, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ── Send + OTP overlay ───────────────────────────────────────────────────

class _SendOverlay extends StatelessWidget {
  const _SendOverlay({
    required this.showOtp,
    required this.verifying,
    required this.email,
    required this.onVerify,
  });

  final bool showOtp;
  final bool verifying;
  final String email;
  final ValueChanged<String> onVerify;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: YeKeFilters.blurSm,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
          // Tint: black while sending → oddish once the OTP modal is up.
          color: showOtp
              ? YeKe.oddish.withValues(alpha: 0.42)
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
                            border: Border.all(
                              color: YeKe.cream.withValues(alpha: 0.5),
                              width: 1,
                            ),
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
                        email: email,
                        onVerify: onVerify,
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
}

// ── OTP modal ────────────────────────────────────────────────────────────

class _OtpModal extends StatefulWidget {
  const _OtpModal({
    required this.verifying,
    required this.email,
    required this.onVerify,
  });

  final bool verifying;
  final String email;
  final ValueChanged<String> onVerify;

  @override
  State<_OtpModal> createState() => _OtpModalState();
}

class _OtpModalState extends State<_OtpModal> {
  static const _emptyCell = '\u200B';

  static final _digitFormatter = TextInputFormatter.withFunction((
    oldValue,
    newValue,
  ) {
    final digits = newValue.text
        .replaceAll(_emptyCell, '')
        .replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      // Let deletion through so onChanged can handle backspace on an empty
      // sentinel cell; reject other non-digit edits.
      return newValue.text.isEmpty && oldValue.text.isNotEmpty
          ? newValue
          : oldValue;
    }
    return TextEditingValue(
      text: digits[0],
      selection: const TextSelection.collapsed(offset: 1),
    );
  });

  final _boxes = List.generate(
    6,
    (_) => TextEditingController(text: _emptyCell),
  );
  final _nodes = List.generate(6, (_) => FocusNode());
  final _digits = List<String?>.filled(6, null);

  @override
  void initState() {
    super.initState();
    for (final controller in _boxes) {
      controller.selection = const TextSelection.collapsed(offset: 1);
    }
  }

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
    if (v.isNotEmpty) {
      setState(() => _digits[i] = v);
      _boxes[i].value = TextEditingValue(
        text: v,
        selection: const TextSelection.collapsed(offset: 1),
      );
      if (i < _boxes.length - 1) _nodes[i + 1].requestFocus();
      return;
    }

    // If this cell held a digit, this backspace removes exactly that digit.
    if (_digits[i] != null) {
      setState(() => _digits[i] = null);
      _setEmpty(i);
      return;
    }

    // Empty cells contain an invisible sentinel so deleting from an empty
    // focused cell still changes text and works with mobile soft keyboards.
    _setEmpty(i);
    if (i > 0) {
      setState(() => _digits[i - 1] = null);
      _setEmpty(i - 1);
      _nodes[i - 1].requestFocus();
    }
  }

  void _setEmpty(int i) {
    _boxes[i].value = const TextEditingValue(
      text: _emptyCell,
      selection: TextSelection.collapsed(offset: 1),
    );
  }

  String get _code => _digits.map((digit) => digit ?? '').join();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: YeKe.cream.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'OTP sent to your email',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 15),
          ),
          const SizedBox(height: 2),
          Text(
            widget.email,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 12,
            ),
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
                  style: const TextStyle(color: YeKe.night, fontSize: 20),
                  inputFormatters: [_digitFormatter],
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: YeKe.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 0,
                      vertical: 12,
                    ),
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
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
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
  });

  final String ticket;
  final VoidCallback onCopy;
  final VoidCallback onOpenSispaa;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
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
        textAlign: TextAlign.center,
        style: TextStyle(color: YeKe.sub, fontSize: 14),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              ticket,
              style: const TextStyle(
                color: YeKe.stand,
                fontSize: 32,
                fontWeight: FontWeight.w900,
                fontFamily: 'Faculty',
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: onCopy,
            icon: const Icon(Icons.copy, color: YeKe.sub, size: 20),
            tooltip: 'Copy ticket ID',
          ),
        ],
      ),
      const SizedBox(height: 24),
      const Text(
        'Your grievance is saved in Profile.',
        textAlign: TextAlign.center,
        style: TextStyle(color: YeKe.sub, fontSize: 13),
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: onOpenSispaa,
        child: const Text(
          'Go to SISPAA',
          style: TextStyle(
            color: YeKe.glow,
            fontSize: 15,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    ],
  );
}
