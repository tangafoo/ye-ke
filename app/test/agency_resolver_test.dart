import 'package:byakugan/models/agency.dart';
import 'package:byakugan/models/grievance.dart';
import 'package:flutter_test/flutter_test.dart';

GrievanceSubject _byId(String id) => [
  ...kGrievanceSubjects,
  ...kAppraisalSubjects,
].firstWhere((s) => s.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AgencyResolver.load();
  });

  test('flooding in Seremban puts PBT first, then state JKR, JPS, PDT', () {
    final list = AgencyResolver.resolveForPlace(
      _byId('flooding'),
      inMalaysia: true,
      stateCode: 'MY-05',
      localities: const ['Seremban'],
    );
    expect(list.map((a) => a.value).toList(), [
      '42358', // Seremban City Council
      '50402', // Jabatan Kerja Raya Negeri Sembilan
      '30193', // JPS NEGERI SEMBILAN DARUL KHUSUS
      '40260', // Seremban District and Land Office
    ]);
  });

  test('pothole in Petaling Jaya puts MBPJ first, then JKR Selangor, LLM, PDT', () {
    final list = AgencyResolver.resolveForPlace(
      _byId('pothole'),
      inMalaysia: true,
      stateCode: 'MY-10',
      localities: const ['Petaling Jaya', 'Petaling'],
    );
    expect(list[0].value, '42375'); // Majlis Bandaraya Petaling Jaya
    expect(list[1].value, '50407'); // Jabatan Kerja Raya Negeri Selangor
    expect(list[2].value, '28246'); // Malaysian Highway Authority
    expect(list.length, 4); // includes Selangor PDT
  });

  test('wider complaints route straight to umbrella agency first (Option A)', () {
    final train = AgencyResolver.resolveForPlace(
      _byId('train_service_sucks'),
      inMalaysia: true,
      stateCode: 'MY-14',
      localities: const ['Kuala Lumpur'],
    );
    expect(train.map((a) => a.value).toList(), ['28507', '28413', '43232']);

    final ehailing = AgencyResolver.resolveForPlace(
      _byId('ehailing_creep'),
      inMalaysia: true,
      stateCode: 'MY-05',
      localities: const ['Seremban'],
    );
    expect(ehailing.map((a) => a.value).toList(), ['28507', '30008']);

    final food = AgencyResolver.resolveForPlace(
      _byId('food_poisoning'),
      inMalaysia: true,
      stateCode: 'MY-14',
      localities: const ['Kuala Lumpur'],
    );
    expect(food.map((a) => a.value).toList(), ['43401', '28493']);
  });

  test('every curated grievance & appraisal resolves at least 2 valid agencies', () {
    for (final s in [...kGrievanceSubjects, ...kAppraisalSubjects]) {
      final list = AgencyResolver.resolveForPlace(
        s,
        inMalaysia: true,
        stateCode: 'MY-05',
        localities: const ['Seremban'],
      );
      expect(list.length, greaterThanOrEqualTo(2), reason: '${s.id} agencies');
      for (final a in list) {
        expect(a.targetId, isNotEmpty);
        expect(a.targetOri, isNotEmpty);
        expect(a.cascade, isNotEmpty);
        // Every resolved agency carries an English display name.
        expect(a.english, isNotNull, reason: '${s.id}: ${a.label}');
        expect(a.displayName, isNot(contains('Jabatan')));
        expect(a.displayName, isNot(contains('Majlis')));
      }
    }
  });

  test('English names translate Malay council and state-branch labels', () {
    List<GrievanceAgency> resolve(String id) =>
        AgencyResolver.resolveForPlace(
          _byId(id),
          inMalaysia: true,
          stateCode: 'MY-05',
          localities: const ['Seremban'],
        );

    expect(resolve('flooding').map((a) => a.english).toList(), [
      'Seremban City Council',
      'Public Works Department (JKR) — Negeri Sembilan',
      'Department of Irrigation and Drainage (JPS) — Negeri Sembilan',
      'Seremban District and Land Office',
    ]);

    final pj = AgencyResolver.resolveForPlace(
      _byId('pothole'),
      inMalaysia: true,
      stateCode: 'MY-10',
      localities: const ['Petaling Jaya', 'Petaling'],
    );
    expect(pj.first.english, 'Petaling Jaya City Council');
    expect(pj[2].english, 'Malaysian Highway Authority (LLM)');

    expect(resolve('train_service_sucks')[0].english,
        'Land Public Transport Agency (APAD)');
    expect(resolve('ehailing_creep')[1].english,
        'Road Transport Department (JPJ) — Negeri Sembilan');
    expect(resolve('food_poisoning')[0].english,
        'Ministry of Health — Food Safety and Quality Programme (BKKM)');
    expect(resolve('appraisal')[0].english,
        'State Health Department (JKN) — Negeri Sembilan');
    expect(resolve('appraisal')[2].english, 'Pos Malaysia');
    expect(resolve('new_bus_route')[1].english,
        'State Secretariat Office (SUK) — Negeri Sembilan');
  });

  test('Sabah and Sarawak route to state JKR, not federal headquarters', () {
    List<GrievanceAgency> resolve(String id, String iso, List<String> loc) =>
        AgencyResolver.resolveForPlace(
          _byId(id),
          inMalaysia: true,
          stateCode: iso,
          localities: loc,
        );

    final sabah = resolve('flooding', 'MY-12', const ['Kota Kinabalu']);
    final sabahJkr = sabah.firstWhere((a) => a.value == '41317');
    expect(sabahJkr.label, 'Jabatan Kerja Raya Sabah');
    expect(sabahJkr.english, 'Public Works Department (JKR) — Sabah');
    expect(sabah.map((a) => a.value), isNot(contains('28245')));

    final sarawak = resolve('pothole', 'MY-13', const ['Kuching']);
    final sarawakJkr = sarawak.firstWhere((a) => a.value == '44749');
    expect(sarawakJkr.label, 'Jabatan Kerja Raya Sarawak');
    expect(sarawakJkr.english, 'Public Works Department (JKR) — Sarawak');
    expect(sarawak.map((a) => a.value), isNot(contains('28245')));
  });
}
