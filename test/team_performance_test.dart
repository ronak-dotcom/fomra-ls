import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/analytics/monthly_target_progress.dart';
import 'package:fomra_ls/analytics/team_performance.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/land_lead_meeting.dart';
import 'package:fomra_ls/models/monthly_target_submission.dart';
import 'package:fomra_ls/widgets/team_performance_card.dart';

LandLead _lead(String id, String by, DateTime on,
        {LeadStatus status = LeadStatus.prospectMeetingPending,
        String extent = '',
        String broker = '',
        String brokerPhone = ''}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'V',
      taluk: '',
      district: 'D',
      pincode: '',
      surveyNumber: '',
      landExtent: extent,
      ownerName: '',
      contactDetails: '',
      landType: LandType.other,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: on,
      createdByName: by,
      status: status,
      brokerName: broker,
      brokerContact: brokerPhone,
    );

LandLeadMeeting _meet(String id, String lead, String by, DateTime at,
        {bool mgmt = false, bool broker = false}) =>
    LandLeadMeeting(
      id: id,
      leadId: lead,
      metAt: at,
      duration: '',
      notes: '',
      loggedByName: by,
      createdAt: at,
      managementPresent: mgmt,
      attendeeTypes: broker ? const [MeetingAttendeeTypes.broker] : const [],
    );

MonthlyTargetSubmission _target(String name, Map<String, int> v,
        {TargetSubmissionStatus status = TargetSubmissionStatus.approved,
        String period = '2026-11'}) =>
    MonthlyTargetSubmission(
      id: '$name$period',
      period: period,
      employeeEmail: '$name@x',
      employeeName: name,
      submittedValues: v,
      status: status,
      submittedAt: DateTime(2026, 11, 1),
    );

// Thursday 12 Nov 2026, 3 pm (day 12 of 30). Week starts Monday 9 Nov.
final _now = DateTime(2026, 11, 12, 15);
final _leads = [
  _lead('1', 'Saurabh', DateTime(2026, 11, 12, 10)),
  _lead('2', 'Saurabh', DateTime(2026, 11, 9)),
  _lead('3', 'Saurabh', DateTime(2026, 11, 2)),
  _lead('4', 'Devaraj', DateTime(2026, 11, 3), status: LeadStatus.legal),
  _lead('5', 'Devaraj', DateTime(2026, 10, 1),
      status: LeadStatus.signed, extent: '2 acre'),
  _lead('6', 'Management', DateTime(2026, 11, 5)),
];
final _meetings = [
  _meet('a', '5', 'Devaraj', DateTime(2026, 10, 2)), // Oct: first self on 5
  _meet('b', '5', 'Devaraj', DateTime(2026, 11, 4)), // repeat: not counted
  _meet('c', '4', 'Devaraj', DateTime(2026, 11, 5)), // first self on 4
  _meet('d', '4', 'Devaraj', DateTime(2026, 11, 6), mgmt: true),
];
final _targets = [
  _target('Saurabh', {'site_visits': 10, 'self_meetings': 4}),
  _target('Devaraj', {'site_visits': 10, 'management_meetings': 2}),
  _target('Ravi', {'site_visits': 8}, status: TargetSubmissionStatus.pending),
];

void main() {
  final rows = TeamPerformanceRow.build(
      leads: _leads, meetings: _meetings, targets: _targets, now: _now);

  test('ranked by site visits this month; Management left out', () {
    expect(rows.map((r) => (r.executive, r.rank)),
        [('Saurabh', 1), ('Devaraj', 2)]);
  });

  test('today / week / month against the approved target', () {
    final s = rows.first;
    expect([s.today.length, s.week.length, s.siteVisits.achieved], [1, 2, 3]);
    expect(s.siteVisits.target, 10);
    // Day 12 of 30 on 10 expects 4; 3 is behind, not far behind.
    expect(paceOf(s.siteVisits.progress), TargetPace.behind);
    expect(paceOf(s.managementMeetings.progress), TargetPace.none);
  });

  test('meetings count the first per land; pipeline is all time', () {
    final d = rows.last;
    expect(d.selfMeetings.achieved, 1);
    expect(d.selfMeetings.leadIds, ['4']);
    expect(d.managementMeetings.achieved, 1);
    expect(paceOf(d.managementMeetings.progress), TargetPace.onPace);
    expect([d.leads.length, d.legal.length, d.closed.length], [2, 1, 1]);
    expect(d.closedAcres, closeTo(2, 0.01));
    // Open sites by age: lead 4 (legal, 9 days) is open; 5 is closed.
    expect([for (final b in d.openByAge) b.length], [1, 0, 0, 0]);
  });

  test('a pending target does not count', () {
    expect(rows.any((r) => r.executive == 'Ravi'), isFalse);
  });

  test('productivity: average of each target set, against the month gone', () {
    final s = rows.first; // 3/10 site visits (30%), 0/4 self meetings (0%)
    final d = rows.last; // 1/10 site visits (10%), 1/2 mgmt meetings (50%)
    expect(s.productivity.percent, closeTo(15, 0.01));
    expect(d.productivity.percent, closeTo(30, 0.01));
    expect(d.productivity.parts.map((p) => p.$1),
        ['Site visits', 'Management meetings']);
    // Day 12 of 30: 40% of the month gone. 30 is behind (≥ 24), 15 far.
    expect(d.productivity.expectedPercent, closeTo(40, 0.01));
    expect(d.productivity.pace, TargetPace.behind);
    expect(s.productivity.pace, TargetPace.farBehind);
    final team = TargetProductivity.team([s.productivity, d.productivity]);
    expect(team.label, '23%');
    expect(team.people, 2);
  });

  test('productivity: a target beaten counts 100%, not more', () {
    final over = TeamPerformanceRow.build(
      leads: [
        for (var i = 0; i < 5; i++) _lead('x$i', 'Asha', DateTime(2026, 11, 2)),
      ],
      meetings: const [],
      targets: [
        _target('Asha', {'site_visits': 2, 'self_meetings': 2}),
      ],
      now: _now,
    ).single;
    expect(over.siteVisits.achieved, 5);
    expect(over.productivity.percent, closeTo(50, 0.01)); // (100 + 0) / 2
    expect(
        TargetProductivity.team([over.productivity, TargetProductivity.none])
            .people,
        1);
  });

  test('broker targets count toward productivity when set', () {
    final r = TeamPerformanceRow.build(
      leads: [
        // Same broker typed two ways (one number): one new broker.
        _lead('b1', 'Asha', DateTime(2026, 11, 3),
            broker: 'Kumar', brokerPhone: '9840012345'),
        _lead('b2', 'Asha', DateTime(2026, 11, 4),
            broker: 'Kumar R', brokerPhone: '+91 98400 12345'),
        // First seen in October: not new this month.
        _lead('b3', 'Asha', DateTime(2026, 10, 4),
            broker: 'Mani', brokerPhone: '9940011111'),
        _lead('b4', 'Asha', DateTime(2026, 11, 5),
            broker: 'Mani', brokerPhone: '9940011111'),
      ],
      meetings: [
        _meet('m1', 'b1', 'Asha', DateTime(2026, 11, 6), broker: true),
        _meet('m2', 'b1', 'Asha', DateTime(2026, 11, 7), broker: true),
      ],
      targets: [
        _target('Asha', {
          'site_visits': 6,
          'broker_meetings': 4,
          'new_brokers': 2,
        }),
      ],
      now: _now,
    ).single;
    expect(r.newBrokers.achieved, 1);
    expect(r.newBrokers.leadIds, ['b1']);
    expect(r.brokerMeetings.achieved, 1); // first per land
    expect(
        r.brokerTargets.map((t) => t.$1), ['Broker meetings', 'New brokers']);
    // 3/6 (50%), 1/4 (25%), 1/2 (50%) → 41.7%.
    expect(r.productivity.percent, closeTo(41.67, 0.01));
  });

  test('a past month: counted to its end against its own targets', () {
    final oct = TeamPerformanceRow.build(
      leads: _leads,
      meetings: _meetings,
      targets: [
        _target('Devaraj', {'site_visits': 2, 'self_meetings': 1},
            period: '2026-10'),
        ..._targets, // November's targets are ignored for October
      ],
      now: DateTime(2026, 11).subtract(const Duration(milliseconds: 1)),
    ).firstWhere((r) => r.executive == 'Devaraj');
    expect(oct.siteVisits.achieved, 1); // lead 5, 1 Oct
    expect(oct.selfMeetings.achieved, 1); // first self on 5, 2 Oct
    expect(oct.productivity.percent, closeTo(75, 0.01)); // (50 + 100) / 2
    expect(oct.productivity.expectedPercent, closeTo(100, 0.01));
    expect(oct.productivity.pace, TargetPace.behind);
  });

  testWidgets('phone: tap a name to show the pipeline', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TeamPerformanceCard(
              leads: _leads, meetings: _meetings, targets: _targets, now: _now),
        ),
      ),
    ));
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('PIPELINE · ALL TIME'), findsNothing);
    await t.tap(find.text('Devaraj'));
    await t.pump();
    expect(find.text('PIPELINE · ALL TIME'), findsOneWidget);
    expect(find.text('2.0 ac'), findsOneWidget);
  });

  testWidgets('an executive sees only their own row, no rank', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TeamPerformanceCard(
            leads: _leads,
            meetings: _meetings,
            targets: _targets,
            now: _now,
            onlyExecutive: 'Devaraj'),
      ),
    ));
    expect(find.text('Devaraj'), findsOneWidget);
    expect(find.text('Saurabh'), findsNothing);
    expect(find.textContaining('#'), findsNothing);
  });

  testWidgets('team on a phone: compact block with targets', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TeamPerformanceCard(
              leads: _leads, meetings: _meetings, targets: _targets, now: _now),
        ),
      ),
    ));
    // Three numbers side by side per person, not one line each.
    expect(find.text('Self mtgs'), findsWidgets);
    expect(find.text('Self meetings'), findsNothing);
    // Productivity next to each name, the team's at the top.
    expect(find.text('15%'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.textContaining('Team productivity'), findsOneWidget);
    expect(find.textContaining('40% of the month gone'), findsOneWidget);
  });

  testWidgets('step back a month: final numbers, no today / week', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TeamPerformanceCard(
              leads: _leads,
              meetings: _meetings,
              targets: [
                ..._targets,
                _target('Devaraj', {'site_visits': 2}, period: '2026-10'),
              ],
              now: _now),
        ),
      ),
    ));
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('TODAY'), findsWidgets);
    await t.tap(find.byTooltip('Previous month'));
    await t.pump();
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('TODAY'), findsNothing);
    expect(find.textContaining('final'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget); // Devaraj: 1 of 2
    expect(find.text('No target'), findsOneWidget); // Saurabh
    await t.tap(find.byTooltip('Next month'));
    await t.pump();
    expect(find.text('November 2026'), findsOneWidget);
  });

  testWidgets('wide: productivity and broker columns', (t) async {
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TeamPerformanceCard(
              leads: _leads,
              meetings: _meetings,
              targets: [
                _target('Saurabh', {'site_visits': 10, 'new_brokers': 5}),
                _target('Devaraj', {'site_visits': 10}),
              ],
              now: _now),
        ),
      ),
    ));
    expect(find.text('PRODUCTIVITY'), findsOneWidget);
    expect(find.text('NEW BROKERS'), findsOneWidget);
    expect(find.text('BROKER MTGS'), findsNothing); // nobody set it
    expect(find.text('0 / 5', findRichText: true), findsOneWidget);
    expect(find.text('15%'), findsOneWidget); // Saurabh (30 + 0) / 2
    expect(find.text('10%'), findsOneWidget); // Devaraj 1 / 10
  });

  testWidgets('My month: productivity line, broker targets, a note', (t) async {
    t.view.physicalSize = const Size(400, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TeamPerformanceCard(
            leads: _leads,
            meetings: _meetings,
            targets: [
              ..._targets.where((x) => x.employeeName != 'Devaraj'),
              _target('Devaraj', {
                'site_visits': 10,
                'management_meetings': 2,
                'broker_meetings': 20,
              }),
            ],
            now: _now,
            onlyExecutive: 'Devaraj',
            extraLines: [
              (
                'Sites added',
                TargetLine(
                    MonthlyTargetProgress.forMonth(
                        target: 20, now: _now, completedOn: [_now]),
                    const []),
              ),
            ],
            note: const Text('No target set for November.'),
          ),
        ),
      ),
    ));
    expect(find.text('Self meetings'), findsOneWidget); // full lines
    expect(find.text('Productivity'), findsOneWidget);
    expect(find.text('Broker meetings'), findsOneWidget);
    expect(find.text('0 / 20', findRichText: true), findsOneWidget);
    expect(find.text('Sites added'), findsOneWidget);
    expect(find.text('1 / 20', findRichText: true), findsOneWidget);
    // (10 + 50 + 0) / 3.
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('No target set for November.'), findsOneWidget);
    // A past month drops this month's extra lines and note.
    await t.tap(find.byTooltip('Previous month'));
    await t.pump();
    expect(find.text('Sites added'), findsNothing);
    expect(find.text('No target set for November.'), findsNothing);
  });
}
