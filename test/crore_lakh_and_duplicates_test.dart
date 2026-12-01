import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/analytics/management_intelligence.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/widgets/crore_lakh_field.dart';

LandLead _lead(String id,
        {String village = 'Mappedu',
        String survey = '',
        String sub = '',
        List<SurveyEntry> more = const [],
        String location = 'Thandalam Road',
        String owner = '',
        String phone = ''}) =>
    LandLead(
      leadId: id, inputSource: InputSource.broker, location: location,
      gpsCoordinates: '', village: village, taluk: '', district: 'D',
      pincode: '', surveyNumber: survey, subDivision: sub,
      additionalSurveyNumbers: more, landExtent: '', ownerName: owner,
      contactDetails: phone, landType: LandType.other, roadWidth: '',
      accessDetails: '', notes: '', addedOn: DateTime(2026, 11, 1),
      createdByName: 'Saurabh',
    );

void main() {
  group('Crores + Lakhs', () {
    test('format and total', () {
      expect(CroreLakh.format(7, 50), '₹7.50 Cr');
      expect(CroreLakh.format(5, 0), '₹5 Cr');
      expect(CroreLakh.format(0, 50), '₹50 L');
      expect(CroreLakh.format(7, 5), '₹7.05 Cr');
      expect(CroreLakh.rupees(7, 50), 75000000);
      expect(CroreLakh.grouped(75000000), '7,50,00,000');
    });

    test('reads what it writes and clear older entries', () {
      expect(CroreLakh.parse('₹7.50 Cr'), (7, 50));
      expect(CroreLakh.parse('₹50 L'), (0, 50));
      expect(CroreLakh.parse('3.5 cr per acre'), (3, 50));
      expect(CroreLakh.parse('10 cr per acre'), (10, 0));
      expect(CroreLakh.parse('40000000'), (4, 0));
      expect(CroreLakh.parse('75,00,000'), (0, 75));
    });

    test('leaves unclear entries alone', () {
      expect(CroreLakh.parse('4.5'), isNull);
      expect(CroreLakh.parse('DISCUSS WITH DIRECT'), isNull);
      expect(CroreLakh.parse(''), isNull);
    });
  });

  group('Duplicate check: same village + survey no. + sub-division', () {
    test('same road / location alone is not a duplicate (Lead 133 vs 118)',
        () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', survey: '1254', sub: '2A'), [_lead('118')]);
      expect(hits, isEmpty);
    });

    test('same survey no. and sub-division in the same village is', () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', survey: '1254', sub: '2 a'),
          [_lead('87', survey: '1254', sub: '2A')]);
      expect(hits.single.matchedFields.single,
          'Same survey no. 1254/2 a in Mappedu');
    });

    test('a different sub-division is not', () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', survey: '1254', sub: '2A'),
          [_lead('87', survey: '1254', sub: '2B')]);
      expect(hits, isEmpty);
    });

    test('no sub-division never matches, even with the same survey no.', () {
      expect(
          ManagementIntelligence.findLiveDuplicates(
              _lead('new', survey: '1254'), [_lead('87', survey: '1254')]),
          isEmpty);
      expect(
          ManagementIntelligence.findLiveDuplicates(
              _lead('new', survey: '1254'),
              [_lead('87', survey: '1254', sub: '2A')]),
          isEmpty);
    });

    test('same survey no. and sub-division in another village is not', () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', survey: '12', sub: '1'),
          [_lead('9', survey: '12', sub: '1', village: 'Nemili')]);
      expect(hits, isEmpty);
    });

    test('an extra survey entry on either lead counts', () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', survey: '40', sub: '1',
              more: const [SurveyEntry(surveyNumber: '41', subDivision: '3')]),
          [_lead('9', survey: '41', sub: '3')]);
      expect(hits.single.lead.leadId, '9');
    });

    test('same owner mobile or owner name is no longer a duplicate', () {
      final hits = ManagementIntelligence.findLiveDuplicates(
          _lead('new', phone: '9841309113', owner: 'Ravi'),
          [_lead('9', phone: '9841309113', owner: 'Ravi')]);
      expect(hits, isEmpty);
    });

    test('dashboard groups follow the same rule', () {
      final snap = ManagementIntelligence.build(leads: [
        _lead('1', survey: '7', sub: '2', phone: '9841309113'),
        _lead('2', survey: '7', sub: '2'),
        _lead('3', phone: '9841309113'),
        _lead('4', survey: '7'),
      ]);
      expect(snap.duplicates.single.leads.map((l) => l.leadId).toSet(),
          {'1', '2'});
    });
  });
}
