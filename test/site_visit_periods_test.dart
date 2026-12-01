import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/analytics/monthly_target_progress.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/land_lead_site_visit.dart';
import 'package:fomra_ls/services/report_catalog_service.dart';

LandLead _lead(String id, String by, DateTime on) => LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'Pulipakkam',
      taluk: '',
      district: 'Chengalpattu',
      pincode: '',
      surveyNumber: '',
      landExtent: '',
      ownerName: '',
      contactDetails: '',
      landType: LandType.other,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: on,
      createdByName: by,
    );

// Thursday 12 Nov 2026, 3 pm. Week starts Monday 9 Nov.
final _now = DateTime(2026, 11, 12, 15);
final _leads = [
  _lead('1', 'Saurabh', DateTime(2026, 11, 12, 10)), // today
  _lead('2', 'Saurabh', DateTime(2026, 11, 9, 9)), // Monday: this week
  _lead('3', 'Saurabh', DateTime(2026, 11, 8, 18)), // Sunday: last week
  _lead('4', 'Devaraj', DateTime(2026, 11, 3)), // this month
  _lead('5', 'Devaraj', DateTime(2026, 10, 31)), // last month
];

void main() {
  test('today / this week (from Monday) / this month per executive', () {
    final rows = SiteVisitPeriods.byExecutive(_leads, now: _now);
    expect(rows.map((r) => r.executive), ['Saurabh', 'Devaraj']);
    final s = rows.first;
    expect([s.today.length, s.week.length, s.month.length], [1, 2, 3]);
    final d = rows.last;
    expect([d.today.length, d.week.length, d.month.length], [0, 0, 1]);
  });

  test('Team report: new leads per person in the period, revisits in file',
      () {
    final data = ReportCatalogService.buildPreview(
      kind: ReportKind.team,
      leads: _leads,
      period: ReportPeriod.of(ReportPeriodKind.month, now: _now),
      siteVisits: [
        LandLeadSiteVisit(
          id: 'v',
          leadId: '4',
          visitedAt: DateTime(2026, 11, 7),
          loggedByName: 'Devaraj',
          createdAt: DateTime(2026, 11, 7),
          visitType: LandLeadSiteVisitType.management,
        ),
        // A visit on a land outside the filtered leads is left out.
        LandLeadSiteVisit(
          id: 'w',
          leadId: '99',
          visitedAt: DateTime(2026, 11, 7),
          loggedByName: 'Devaraj',
          createdAt: DateTime(2026, 11, 7),
        ),
      ],
    );
    // This month: 3 by Saurabh, 1 by Devaraj (lead 5 was last month).
    expect(data.summary.first.value, '4');
    final people = data.sections[0];
    expect(people.rows.first.sublist(0, 2), ['Saurabh', '3']);
    expect(people.rows.last.sublist(0, 2), ['Devaraj', '1']);
    // Screen: name, new leads, owner meetings, signed; the rest in the file.
    expect(people.shownColumns, [0, 1, 2, 3]);
    expect(people.hiddenHeaders, ['Revisits', 'Active now']);
    expect(people.rows.last[4], '1');
    final revisits = data.sections[1];
    expect(revisits.fileOnly, isTrue);
    expect(revisits.rows.single.first, '4');
  });
}
