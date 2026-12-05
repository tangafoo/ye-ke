/// The curated grievance subjects — the one-tap dropdown on the grievance card.
///
/// Each subject pre-fills the SISPAA form: [subject] becomes `cpSubject`,
/// [cpTyp] becomes `cpTyp`, and [detail] seeds the `cpDetail` textarea. The
/// labels read Malay-first (the people filing these are Malaysian) with the
/// English subject kept for the official `cpSubject` field.
///
/// These nine are reconstructed from the founder's shortlist (flood, illegal
/// parking, fallen trees, …) and are meant to be edited freely — the whole set
/// lives here so adding or renaming one is a one-line change. `cpTyp` is almost
/// always `Complaint`; see `server/internal/sispaa/CP_TYP_NOTES.md` for the
/// routing nuance (praise / suggestion / private-sector) before adding a
/// non-complaint category.
class GrievanceSubject {
  const GrievanceSubject({
    required this.id,
    required this.label,
    required this.subject,
    required this.cpTyp,
    required this.detail,
  });

  /// Stable key — used for prefs / analytics, never shown.
  final String id;

  /// What the dropdown row shows (Malay, human).
  final String label;

  /// Pre-filled into `cpSubject` (the official English subject line).
  final String subject;

  /// Pre-filled into `cpTyp`. One of: Complaint / Cadangan / Penghargaan /
  /// Pertanyaan / Private Sector Complaint.
  final String cpTyp;

  /// Seed text for the `cpDetail` textarea — a starting nudge, not the answer.
  final String detail;

  /// SISPAA `cpTyp` option *value* (a code, not the label): Complaint=15,
  /// Cadangan=22, Penghargaan=23, Pertanyaan=21, Private Sector=2021.
  static const complaint = '15';
}

const List<GrievanceSubject> kGrievanceSubjects = [
  GrievanceSubject(
    id: 'flooding',
    label: 'Flooding',
    subject: 'Flooding',
    cpTyp: GrievanceSubject.complaint,
    detail: 'This area is flooded / frequently floods.',
  ),
  GrievanceSubject(
    id: 'illegal_parking',
    label: 'Illegal Parking',
    subject: 'Illegal Parking',
    cpTyp: GrievanceSubject.complaint,
    detail: 'Vehicles are parked illegally and blocking traffic.',
  ),
  GrievanceSubject(
    id: 'fallen_tree',
    label: 'Fallen Tree',
    subject: 'Fallen Tree',
    cpTyp: GrievanceSubject.complaint,
    detail: 'A fallen tree / broken branch is blocking the road or is dangerous.',
  ),
  GrievanceSubject(
    id: 'pothole',
    label: 'Pothole',
    subject: 'Pothole',
    cpTyp: GrievanceSubject.complaint,
    detail: 'The road is damaged / has potholes and endangers road users.',
  ),
  GrievanceSubject(
    id: 'uncollected_rubbish',
    label: 'Uncollected Rubbish',
    subject: 'Uncollected Rubbish',
    cpTyp: GrievanceSubject.complaint,
    detail: 'Rubbish is not collected / piling up and not cleared.',
  ),
  GrievanceSubject(
    id: 'streetlight',
    label: 'Broken Streetlight',
    subject: 'Broken Streetlight',
    cpTyp: GrievanceSubject.complaint,
    detail: 'The streetlight is not working and the area is dark / unsafe.',
  ),
  GrievanceSubject(
    id: 'blocked_drain',
    label: 'Blocked Drain',
    subject: 'Blocked Drain',
    cpTyp: GrievanceSubject.complaint,
    detail: 'The drain is blocked, causing water to pool.',
  ),
  GrievanceSubject(
    id: 'illegal_dumping',
    label: 'Illegal Dumping',
    subject: 'Illegal Dumping',
    cpTyp: GrievanceSubject.complaint,
    detail: 'Rubbish is being illegally dumped in this area.',
  ),
  GrievanceSubject(
    id: 'noise',
    label: 'Noise Nuisance',
    subject: 'Noise Nuisance',
    cpTyp: GrievanceSubject.complaint,
    detail: 'Persistent noise or nuisance in this area.',
  ),
];

/// The complainant's identity block. Maps to the SISPAA `rq*` fields. The app
/// only sends these after the user taps Send — never on load.
class PersonalDetails {
  const PersonalDetails({
    this.name = '',
    this.docTyp = 'NRIC',
    this.docNo = '',
    this.phone = '',
    this.email = '',
  });

  final String name;

  /// `rqDocTyp` — the form offers NRIC / Passport / others. Default NRIC.
  final String docTyp;
  final String docNo;
  final String phone;
  final String email;

  Map<String, String> toForm() => {
    'Name': name,
    'DocTyp': docTyp,
    'DocNo': docNo,
    'Mobile': phone,
    'Email': email,
    'Phone': '',
  };
}

/// The full payload the report screen assembles before calling
/// `GrievanceClient.begin`. Split from the widgets so the client contract is
/// readable and testable on its own.
class GrievanceDraft {
  const GrievanceDraft({
    required this.subject,
    required this.detail,
    required this.location,
    required this.latLng,
    required this.municipal,
    required this.targetId,
    required this.targetOri,
    required this.cascade,
    required this.personal,
  });

  final GrievanceSubject subject;
  final String detail;
  final String location;
  final String latLng;
  final String municipal;
  final String targetId;
  final String targetOri;
  final Map<String, String> cascade;
  final PersonalDetails personal;

  /// Key names match the Go `sispaa.Submission` fields (decoded case-insensitively).
  Map<String, dynamic> toJson() => {
    'Type': subject.cpTyp,
    'Subject': subject.subject,
    'Detail': detail,
    'Location': location,
    'LatLng': latLng,
    'Municipal': municipal,
    'TargetID': targetId,
    'TargetOri': targetOri,
    'Cascade': cascade,
    ...personal.toForm(),
  };
}
