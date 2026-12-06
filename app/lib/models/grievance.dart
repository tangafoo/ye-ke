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
    this.imageAsset,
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
  final String? imageAsset;

  /// SISPAA `cpTyp` option *value* (a code, not the label): Complaint=15,
  /// Cadangan=22, Penghargaan=23, Pertanyaan=21, Private Sector=2021.
  static const complaint = '15';
  static const suggestion = '22';
  static const appreciation = '23';
}

const List<GrievanceSubject> kAppraisalSubjects = [
  GrievanceSubject(
    id: 'appraisal',
    label: 'Govt. Compliment',
    subject: 'Super cool stuff',
    cpTyp: GrievanceSubject.appreciation,
    detail: 'Firefighter ... is doing a tremendous job',
    imageAsset: 'assets/images/appraisals.webp',
  ),
  GrievanceSubject(
    id: 'new_bus_route',
    label: 'New Bus Route',
    subject: 'New bus route here...',
    cpTyp: GrievanceSubject.suggestion,
    detail: 'A bus route here would be very helpful.',
    imageAsset: 'assets/images/new-bus-routes.webp',
  ),
  GrievanceSubject(
    id: 'speed_bump',
    label: '+1 Speed Bump',
    subject: 'New speed bump please',
    cpTyp: GrievanceSubject.suggestion,
    detail: 'A speed bump should be installed here.',
  ),
];

const List<GrievanceSubject> kGrievanceSubjects = [
  GrievanceSubject(
    id: 'flooding',
    label: 'Flooding',
    subject: 'Flooding',
    cpTyp: GrievanceSubject.complaint,
    detail: 'This area is flooded / frequently floods.',
    imageAsset: 'assets/images/flooding.webp',
  ),
  GrievanceSubject(
    id: 'river_pollution',
    label: 'River Pollution',
    subject: 'River Pollution',
    cpTyp: GrievanceSubject.complaint,
    detail: 'River is in trouble.',
    imageAsset: 'assets/images/river-pollution.webp',
  ),
  GrievanceSubject(
    id: 'fallen_tree',
    label: 'Fallen Tree',
    subject: 'Fallen Tree',
    cpTyp: GrievanceSubject.complaint,
    detail:
        'A fallen tree / broken branch is blocking the road or is dangerous.',
    imageAsset: 'assets/images/fallen-tree.webp',
  ),
  GrievanceSubject(
    id: 'pothole',
    label: 'Pothole',
    subject: 'Pothole',
    cpTyp: GrievanceSubject.complaint,
    detail: 'The road is damaged / has potholes and endangers road users.',
    imageAsset: 'assets/images/pothole.webp',
  ),
  GrievanceSubject(
    id: 'open_burning',
    label: 'Open Burning',
    subject: 'Open Burning',
    cpTyp: GrievanceSubject.complaint,
    detail: 'Someone is making a fire at a really weird place.',
    imageAsset: 'assets/images/open-burning.webp',
  ),
  GrievanceSubject(
    id: 'train_service_sucks',
    label: 'Train Complaint',
    subject: 'Train Complaint',
    cpTyp: GrievanceSubject.complaint,
    detail: 'The train is running late .. again.',
    imageAsset: 'assets/images/train-disruptions.webp',
  ),
  GrievanceSubject(
    id: 'food_poisoning',
    label: 'Food Poisoning',
    subject: 'Food Poisoning',
    cpTyp: GrievanceSubject.complaint,
    detail: 'This restaurant gave me food poisoning.',
    imageAsset: 'assets/images/climate-corpo.webp',
  ),
  GrievanceSubject(
    id: 'ehailing_creep',
    label: 'eHailing Creep',
    subject: 'eHailing Creep',
    cpTyp: GrievanceSubject.complaint,
    detail: 'eHailing driver is being a creep.',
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
