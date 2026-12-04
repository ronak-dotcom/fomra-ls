import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/land_lead_meeting.dart';
import 'package:fomra_ls/models/land_lead_site_visit.dart';
import 'package:fomra_ls/models/lead_review.dart';
import 'package:fomra_ls/models/monthly_target_submission.dart';
import 'package:fomra_ls/services/insight_reports.dart';
import 'package:fomra_ls/services/report_catalog_service.dart';
import 'package:fomra_ls/services/stage_history_service.dart';

// Wednesday 2 Dec 2026, noon.
final _now = DateTime(2026, 12, 2, 12);

LandLead _lead(
  String id, {
  String exec = 'Devaraj',
  LeadStatus status = LeadStatus.prospectMeetingPending,
  DateTime? added,
  String terms = 'Outright Purchase\nRate per Acre: ₹4 Cr',
  String extent = '2 Acre',
  String village = 'Mappedu',
  String dropReason = '',
}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: village,
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: id,
      landExtent: extent,
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: terms,
      notes: '',
      addedOn: added ?? DateTime(2026, 10, 1),
      createdByName: exec,
      status: status,
      dropReason: dropReason,
    );

LeadReview _review(String lead, {DateTime? at, DateTime? next, String by = 'Devaraj'}) =>
    LeadReview(
      id: 'r$lead${at?.day}',
      leadId: lead,
      reviewedAt: at ?? DateTime(2026, 11, 20),
      reviewedBy: by,
      nextReviewDate: next,
    );

StageChange _move(String lead, LeadStatus? from, LeadStatus to, DateTime at,
        {String reason = ''}) =>
    StageChange(leadId: lead, from: from, to: to, at: at, reason: reason);

LandLeadMeeting _meeting(String lead, DateTime at,
        {bool mgmt = false, String by = 'Devaraj'}) =>
    LandLeadMeeting(
      id: 'm$lead$mgmt',
      leadId: lead,
      metAt: at,
      duration: '',
      notes: '',
      loggedByName: by,
      createdAt: at,
      managementPresent: mgmt,
    );

void main() {
  test('stage values from the audit log', () {
    expect(StageChange.readValue('prospectMeetingCompleted').$1,
        LeadStatus.prospectMeetingCompleted);
    expect(StageChange.readValue('dropped:Price / Budget Mismatch'),
        (LeadStatus.dropped, 'Price / Budget Mismatch'));
    expect(StageChange.readValue('negotiation (reopen #1: Dropped by mistake)').$1,
        LeadStatus.negotiation);
    expect(StageChange.readValue('').$1, isNull);
  });

  test('Follow-ups due: overdue, due this week, never reviewed, per executive',
      () {
    final leads = [
      _lead('1'),
      _lead('2'),
      _lead('3', exec: 'Saurabh'),
      _lead('4', exec: 'Saurabh'),
      _lead('5', status: LeadStatus.dropped),
    ];
    final data = InsightReports.followUps(
      leads,
      InsightInputs(now: _now, latestReviews: {
        '1': _review('1', next: DateTime(2026, 11, 22)), // 10 days late
        '2': _review('2', next: DateTime(2026, 12, 4)), // due Friday
        '3': _review('3', next: DateTime(2026, 11, 30)), // 2 days late
      }),
    );
    expect(data.summary.map((s) => s.value).toList(), ['2', '1', '1']);
    final byExec = data.sections.first;
    expect(byExec.rows, [
      ['Devaraj', '2', '1', '1', '0', '0', '10'],
      ['Saurabh', '2', '1', '0', '1', '0', '2'],
    ]);
    final overdue = data.sections[1];
    expect([for (final r in overdue.rows) r.last], ['10', '2']);
  });

  test('Stuck leads: days since the lead entered its current stage', () {
    final leads = [
      _lead('1', added: DateTime(2026, 11, 25)),
      _lead('2', status: LeadStatus.prospectMeetingCompleted, added: DateTime(2026, 8, 1)),
    ];
    final data = InsightReports.stuck(
      leads,
      InsightInputs(
        now: _now,
        timeline: LeadStageTimeline([
          _move('2', LeadStatus.prospectMeetingPending,
              LeadStatus.prospectMeetingCompleted, DateTime(2026, 9, 2)),
        ]),
      ),
    );
    final longest = data.sections[1];
    expect(longest.rows.first[0], '2');
    expect(longest.rows.first[5], '91');
    expect(longest.rows.last[5], '7');
    expect(data.summary[1].value, '1'); // 30+ days
  });

  test('Activity vs target: this month against approved targets', () {
    final leads = [
      _lead('1', added: DateTime(2026, 12, 1)),
      _lead('2', added: DateTime(2026, 12, 2)),
      _lead('3', added: DateTime(2026, 11, 2)),
    ];
    final data = InsightReports.activity(
      leads,
      ReportPeriod.of(ReportPeriodKind.month, now: _now),
      InsightInputs(
        now: _now,
        meetings: [
          _meeting('1', DateTime(2026, 12, 1, 15)),
          _meeting('3', DateTime(2026, 12, 2, 10), mgmt: true),
          _meeting('3', DateTime(2026, 11, 3)), // first owner meeting: last month
        ],
        reviews: [
          _review('1', at: DateTime(2026, 12, 1)),
          _review('3', at: DateTime(2026, 11, 1)),
        ],
        targets: [
          MonthlyTargetSubmission(
            id: 't',
            period: '2026-12',
            employeeEmail: 'd@x.in',
            employeeName: 'Devaraj',
            submittedValues: const {
              'site_visits': 25,
              'self_meetings': 10,
              'management_meetings': 8,
            },
            status: TargetSubmissionStatus.approved,
            submittedAt: DateTime(2026, 11, 30),
          ),
        ],
      ),
    );
    // Productivity: 2/25 (8%), 1/10 (10%), 1/8 (12.5%) → average 10%.
    expect(data.sections.first.headers[1], 'Productivity');
    expect(data.sections.first.rows, [
      ['Devaraj', '10%', '2 / 25', '1 / 10', '1 / 8', '1', '0'],
    ]);
    expect(data.sections.first.title, endsWith('team productivity 10%'));
  });

  test('Land bank value: acres and rupees at each stage', () {
    final leads = [
      _lead('1', extent: '2 Acre'), // 4 Cr x 2 = 8 Cr
      _lead('2', extent: '3 Acre', terms: 'Outright Purchase\nRate per Acre: 5'),
      _lead('3', status: LeadStatus.negotiation, extent: '50 Cent'),
      _lead('4', terms: 'Outright Purchase'), // no rate
      _lead('5', status: LeadStatus.dropped),
    ];
    final data = InsightReports.landBank(leads, InsightInputs(now: _now));
    final stage = data.sections.first;
    expect(stage.rows.first, ['Meeting pending', '3', '7.0', '₹23 Cr', '₹4.6 Cr', '1']);
    expect(stage.rows[1], ['Negotiation', '1', '0.5', '₹2 Cr', '₹4 Cr', '0']);
    expect(data.summary[1].value, '≈ ₹25 Cr');
    expect(data.sections[3].rows.single.first, '4'); // without a rate
  });

  test('Conversion & speed: stage to stage, with average days', () {
    final leads = [
      _lead('1', status: LeadStatus.managementMeetingCompleted, added: DateTime(2026, 9, 1)),
      _lead('2', status: LeadStatus.prospectMeetingCompleted, added: DateTime(2026, 9, 1)),
      _lead('3', status: LeadStatus.dropped, added: DateTime(2026, 9, 1), dropReason: 'Price'),
      _lead('4', added: DateTime(2026, 9, 1)),
    ];
    final data = InsightReports.conversion(
      leads,
      ReportPeriod.all,
      InsightInputs(
        now: _now,
        timeline: LeadStageTimeline([
          _move('1', LeadStatus.prospectMeetingPending,
              LeadStatus.prospectMeetingCompleted, DateTime(2026, 9, 11)),
          _move('1', LeadStatus.prospectMeetingCompleted,
              LeadStatus.managementMeetingCompleted, DateTime(2026, 9, 21)),
          _move('2', LeadStatus.prospectMeetingPending,
              LeadStatus.prospectMeetingCompleted, DateTime(2026, 9, 21)),
          _move('3', null, LeadStatus.dropped, DateTime(2026, 9, 5), reason: 'Price'),
        ]),
      ),
    );
    final steps = data.sections.first.rows;
    expect(steps[0].sublist(0, 5), ['Added → Owner met', '4', '2', '50%', '15']);
    expect(steps[1].sublist(0, 5), ['Owner met → Mgmt meeting', '2', '1', '50%', '10']);
    expect(data.sections[1].rows.single, ['Meeting pending', '1', '100%', 'Price (1)']);
  });

  test('Weekly summary compares this week with last week', () {
    final leads = [
      _lead('1', added: DateTime(2026, 12, 1)),
      _lead('2', added: DateTime(2026, 11, 25)),
      _lead('3', added: DateTime(2026, 11, 24), status: LeadStatus.prospectMeetingCompleted),
    ];
    final data = InsightReports.weekly(
      leads,
      InsightInputs(
        now: _now,
        timeline: LeadStageTimeline([
          _move('3', LeadStatus.prospectMeetingPending,
              LeadStatus.prospectMeetingCompleted, DateTime(2026, 12, 2, 9)),
        ]),
        siteVisits: [
          LandLeadSiteVisit(
            id: 'v',
            leadId: '2',
            visitedAt: DateTime(2026, 11, 26),
            loggedByName: 'Ronak',
            createdAt: DateTime(2026, 11, 26),
            visitType: LandLeadSiteVisitType.management,
          ),
        ],
      ),
    );
    final rows = data.sections.first.rows;
    expect(rows[0], ['New leads', '1', '2', '−1']);
    expect(rows[3], ['Management site visits', '0', '1', '−1']);
    expect(rows[5], ['Moved a stage forward', '1', '0', '+1']);
    expect(data.sections[2].rows.single[0], '3');
  });

  test('Review discipline: on track, overdue, unvisited, per executive', () {
    final leads = [_lead('1'), _lead('2'), _lead('3', status: LeadStatus.legal)];
    final data = InsightReports.discipline(
      leads,
      InsightInputs(
        now: _now,
        latestReviews: {
          '1': _review('1', next: DateTime(2026, 12, 10)),
          '2': _review('2', next: DateTime(2026, 11, 1)),
        },
        siteVisits: [
          LandLeadSiteVisit(
            id: 'v',
            leadId: '1',
            visitedAt: DateTime(2026, 11, 26),
            loggedByName: 'Ronak',
            createdAt: DateTime(2026, 11, 26),
            visitType: LandLeadSiteVisitType.management,
          ),
        ],
      ),
    );
    expect(data.sections.first.rows.single, ['Devaraj', '3', '33%', '1', '1', '0', '2']);
    // Furthest along first.
    expect([for (final r in data.sections[1].rows) r.first], ['3', '2']);
  });

  test('report kinds sit in their groups with their own scope', () {
    final month = ReportPeriod.of(ReportPeriodKind.month, now: _now);
    expect(ReportKind.followUps.group, ReportGroup.followUp);
    expect(ReportKind.landBank.group, ReportGroup.management);
    expect(ReportKind.followUps.titleFor(month), 'Follow-ups due · Today');
    expect(ReportKind.weekly.titleFor(month), 'Weekly summary · This week');
    expect(ReportKind.activity.titleFor(month), 'Activity vs target · This month');
  });
}
