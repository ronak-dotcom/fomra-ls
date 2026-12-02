import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/services/report_catalog_service.dart';

LandLead _lead(
  String id, {
  required DateTime on,
  String by = 'Saurabh',
  String village = 'Pulipakkam',
  LeadStatus status = LeadStatus.prospectMeetingPending,
  DateTime? met,
  DateTime? agreement,
  String dropReason = '',
}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: village,
      taluk: '',
      district: 'Chengalpattu',
      pincode: '',
      surveyNumber: '',
      landExtent: '',
      ownerName: 'Owner $id',
      contactDetails: '',
      landType: LandType.other,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: on,
      createdByName: by,
      status: status,
      landownerMeetingCompletedAt: met,
      agreementDate: agreement,
      dropReason: dropReason,
    );

final _now = DateTime(2026, 12, 1, 11);

final _leads = [
  _lead('1', on: DateTime(2026, 12, 1, 9)), // today
  _lead('2',
      on: DateTime(2026, 10, 2),
      met: DateTime(2026, 12, 1, 10),
      status: LeadStatus.prospectMeetingCompleted),
  _lead('3',
      on: DateTime(2026, 6, 1),
      by: 'Devaraj',
      village: 'Thiruporur',
      status: LeadStatus.signed,
      agreement: DateTime(2026, 11, 20)),
  _lead('4',
      on: DateTime(2026, 11, 5),
      status: LeadStatus.dropped,
      dropReason: 'Price / Budget Mismatch'),
  _lead('5',
      on: DateTime(2026, 11, 6),
      by: 'Devaraj',
      status: LeadStatus.dropped,
      dropReason: 'Price / Budget Mismatch'),
  _lead('6', on: DateTime(2026, 11, 7), status: LeadStatus.dropped),
];

void main() {
  group('ReportPeriod', () {
    test('today, this week from Monday, this month, last month, all', () {
      final today = ReportPeriod.of(ReportPeriodKind.today, now: _now);
      expect(today.contains(DateTime(2026, 12, 1, 0, 1)), isTrue);
      expect(today.contains(DateTime(2026, 11, 30, 23)), isFalse);
      // 1 Dec 2026 is a Tuesday: the week started Monday 30 Nov.
      final week = ReportPeriod.of(ReportPeriodKind.week, now: _now);
      expect(week.contains(DateTime(2026, 11, 30, 8)), isTrue);
      expect(week.contains(DateTime(2026, 11, 29, 20)), isFalse);
      final last = ReportPeriod.of(ReportPeriodKind.lastMonth, now: _now);
      expect(last.contains(DateTime(2026, 11, 30)), isTrue);
      expect(last.contains(DateTime(2026, 12, 1)), isFalse);
      expect(ReportPeriod.all.contains(DateTime(2001)), isTrue);
      expect(ReportPeriod.all.label, 'All time');
    });

    test('custom range includes both days and reads as dates', () {
      final p = ReportPeriod.custom(DateTime(2026, 11, 1), DateTime(2026, 11, 15));
      expect(p.contains(DateTime(2026, 11, 15, 22)), isTrue);
      expect(p.contains(DateTime(2026, 11, 16)), isFalse);
      expect(p.label, '1 Nov – 15 Nov 2026');
    });
  });

  test('top numbers: new leads, owner meetings and signed in the period', () {
    final month = ReportPeriod.of(ReportPeriodKind.month, now: _now);
    var h = ReportCatalogService.headline(_leads, month);
    expect(h.added.map((l) => l.leadId), ['1']);
    expect(h.ownerMet.map((l) => l.leadId), ['2']);
    expect(h.signed, isEmpty); // signed on 20 Nov (agreement date)

    final last = ReportPeriod.of(ReportPeriodKind.lastMonth, now: _now);
    h = ReportCatalogService.headline(_leads, last);
    expect(h.added.map((l) => l.leadId), ['4', '5', '6']);
    expect(h.signed.map((l) => l.leadId), ['3']);

    // The approved Signed request's date wins over the agreement date.
    h = ReportCatalogService.headline(_leads, month,
        signedDates: {'3': DateTime(2026, 12, 1, 10)});
    expect(h.signed.map((l) => l.leadId), ['3']);
  });

  test('Leads added: newest first, five columns on screen, all in file', () {
    final data = ReportCatalogService.buildPreview(
      kind: ReportKind.leadsAdded,
      leads: _leads,
      period: ReportPeriod.of(ReportPeriodKind.lastMonth, now: _now),
    );
    final sec = data.sections.single;
    expect(sec.rows.map((r) => r.first), ['6', '5', '4']);
    expect([for (final c in sec.shownColumns) sec.headers[c]],
        ['Lead ID', 'Owner', 'Village', 'Status', 'Added by']);
    expect(sec.hiddenHeaders, ['Location', 'Type', 'Source', 'Date']);
    expect(sec.headers.length, sec.rows.first.length);
  });

  test('Pipeline: every lead (all time); three tables on screen', () {
    final data = ReportCatalogService.buildPreview(
      kind: ReportKind.pipeline,
      leads: _leads,
      now: _now,
    );
    expect(data.summary.take(3).map((s) => s.label),
        ['Active leads', 'Active acres', 'Signed']);
    expect(data.summary[0].value, '2');
    expect(data.summary[2].value, '1');
    final onScreen = data.sections.where((s) => !s.fileOnly).toList();
    expect(onScreen.map((s) => s.title),
        ['By stage', 'After the owner meeting', 'Active leads by age']);
    final stages = onScreen.first;
    expect(stages.rows.last, ['Dropped', '3', '0.0']);
    expect(onScreen[1].rows.single.sublist(0, 2),
        [LeadStatus.prospectMeetingCompleted.label, '1']);
  });

  test('Areas follow the period; Lost deals count every dropped lead', () {
    final areas = ReportCatalogService.buildPreview(
      kind: ReportKind.areas,
      leads: _leads,
      period: ReportPeriod.of(ReportPeriodKind.lastMonth, now: _now),
    );
    expect(areas.sections.first.rows.single.sublist(0, 3),
        ['Pulipakkam', 'Chengalpattu', '3']);
    expect(areas.sections.last.fileOnly, isTrue);

    final lost = ReportCatalogService.buildPreview(
        kind: ReportKind.lostDeals, leads: _leads);
    expect(lost.summary.first.value, '3');
    expect(lost.summary[1].value, '50%');
    expect(lost.summary[2].value, 'Price / Budget Mismatch');
    final reasons = lost.sections.first;
    expect(reasons.rows, [
      ['Price / Budget Mismatch', '2', '67%'],
      ['Not given', '1', '33%'],
    ]);
    expect(lost.sections.last.fileOnly, isTrue);
  });

  test('which reports follow the period', () {
    expect([for (final k in ReportKind.values) if (k.followsPeriod) k.label],
        ['Leads added', 'Team', 'Areas', 'Activity vs target', 'Conversion & speed']);
    final month = ReportPeriod.of(ReportPeriodKind.month, now: _now);
    expect(ReportKind.brokers.titleFor(month), 'Brokers · All time');
    expect(ReportKind.areas.titleFor(month), 'Areas · This month');
  });
}
