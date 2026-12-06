import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/widgets/land_workspace_ui.dart';

LandLead _lead(
  String id, {
  LeadStatus status = LeadStatus.prospectMeetingPending,
  LandType type = LandType.agricultural,
  String district = 'Tiruvallur',
  String taluk = 'Ponneri',
  String village = 'Minjur',
  String extent = '2 acre',
  DateTime? added,
}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: village,
      taluk: taluk,
      district: district,
      pincode: '',
      surveyNumber: '12',
      landExtent: extent,
      ownerName: '',
      contactDetails: '',
      landType: type,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: added ?? DateTime(2026, 12, 2),
      createdByName: 'Devaraj',
      status: status,
    );

final _leads = [
  _lead('1', added: DateTime(2026, 10, 1)), // open well over 14 days
  _lead('2', status: LeadStatus.negotiation, extent: '6 acre'),
  _lead('3', status: LeadStatus.negotiation, district: 'Kanchipuram',
      taluk: 'Sriperumbudur', village: 'Mappedu', extent: '12 acre'),
  _lead('4', status: LeadStatus.dropped, type: LandType.residential,
      added: DateTime(2026, 9, 1)),
];

Future<LandWorkspaceFilters?> _open(
  WidgetTester t, {
  LandWorkspaceFilters? initial,
  List<LandLead>? leads,
  Set<FilterSection> hide = const {},
  Size size = const Size(1200, 2600),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  LandWorkspaceFilters? applied;
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async => applied = await showLandWorkspaceFilterPanel(
              context: context,
              initial: initial ?? LandWorkspaceFilters(),
              leads: leads,
              hide: hide,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return applied;
}

void main() {
  testWidgets('repeats are gone: no Priority, Stage-only pending choices',
      (t) async {
    await _open(t);
    expect(find.text('Priority'), findsNothing);
    expect(find.text('High'), findsNothing);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text('Survey number missing'), findsOneWidget);
    expect(find.text('Open 14+ days'), findsOneWidget);
    // Meeting / Negotiation / Legal pending repeated a Stage.
    expect(find.text('Meeting pending'), findsNothing);
    expect(find.text('Legal pending'), findsNothing);
    // One Reset, at the bottom (the header had a second "Clear All").
    expect(find.text('Clear All'), findsNothing);
    expect(find.text('Reset'), findsOneWidget);
    // Without a list there are no counts and the button just applies.
    expect(find.text('Apply filters'), findsOneWidget);
  });

  testWidgets('with the list: counts on options and "Show N leads"',
      (t) async {
    await _open(t, leads: _leads);
    expect(find.text('4 of 4 leads'), findsOneWidget);
    expect(find.text('Show 4 leads'), findsOneWidget);
    // Stage chips carry counts; a stage no lead has is left out.
    expect(find.widgetWithText(FilterChip, 'Negotiation'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Legal'), findsNothing);

    await t.tap(find.widgetWithText(FilterChip, 'Negotiation'));
    await t.pumpAndSettle();
    expect(find.text('Show 2 leads'), findsOneWidget);
    expect(find.text('2 of 4 leads · 1 selected'), findsOneWidget);

    // Acre ranges: 10+ keeps lead 3 only.
    await t.tap(find.widgetWithText(ChoiceChip, '10+ ac'));
    await t.pumpAndSettle();
    expect(find.text('Show 1 lead'), findsOneWidget);
  });

  testWidgets('a section already on the screen is not repeated', (t) async {
    await _open(t, leads: _leads, hide: {
      FilterSection.stage,
      FilterSection.broker,
      FilterSection.review,
      FilterSection.dates,
    });
    expect(find.text('Stage'), findsNothing);
    expect(find.text('Date added'), findsNothing);
    expect(find.text('Meetings'), findsOneWidget); // review hidden, meetings kept
    expect(find.text('Location'), findsOneWidget);
  });

  testWidgets('Apply returns the picks', (t) async {
    late Future<LandWorkspaceFilters?> result;
    t.view.physicalSize = const Size(1200, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => result = showLandWorkspaceFilterPanel(
              context: context,
              initial: LandWorkspaceFilters(),
              leads: _leads,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // No lead lacks a survey number after a meeting, so that choice is
    // left out; "Open 14+ days" has lead 1.
    expect(find.widgetWithText(ChoiceChip, 'Survey number missing'),
        findsNothing);
    await t.tap(find.widgetWithText(ChoiceChip, 'Open 14+ days'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Show '));
    await t.pumpAndSettle();
    final f = await result;
    expect(f?.pendingStatus, 'overdue');
  });

  test('every pick shows as a removable chip above the list', () {
    final f = LandWorkspaceFilters(
      statuses: {LeadStatus.negotiation},
      districts: {'Tiruvallur'},
      taluks: {'Ponneri'},
      villages: {'Minjur'},
      assignedEmployees: {'Devaraj'},
    )..pendingStatus = 'overdue';
    var changed = 0;
    final chips = f.activeChips(() => changed++);
    expect(chips.map((c) => c.label), containsAll([
      'Stage: Negotiation',
      'District: Tiruvallur',
      'Taluk: Ponneri',
      'Village: Minjur',
      'Executive: Devaraj',
      'Open 14+ days',
    ]));
    chips.first.onRemove();
    expect(f.statuses, isEmpty);
    expect(changed, 1);
  });
}
