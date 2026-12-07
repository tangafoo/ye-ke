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
      }
    }
  });
}
