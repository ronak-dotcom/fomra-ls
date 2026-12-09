import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/widgets/management_home_cards.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

LandLead _lead(String id, LeadStatus s, int daysAgo, {String extent = '1 acre'}) =>
    LandLead(
      leadId: id, inputSource: InputSource.broker, location: '',
      gpsCoordinates: '', village: 'V', taluk: '', district: 'D', pincode: '',
      surveyNumber: '', landExtent: extent, ownerName: '', contactDetails: '',
      landType: LandType.other, roadWidth: '', accessDetails: '', notes: '',
      addedOn: DateTime(2026, 11, 12).subtract(Duration(days: daysAgo)),
      createdByName: 'Saurabh', status: s,
    );

final _leads = [
  _lead('1', LeadStatus.prospectMeetingPending, 5),
  _lead('2', LeadStatus.prospectMeetingPending, 120),
  _lead('3', LeadStatus.legal, 100),
  _lead('4', LeadStatus.signed, 200, extent: '2 acre'),
  _lead('5', LeadStatus.dropped, 300),
  _lead('6', LeadStatus.prospectMeetingCompleted, 10),
  _lead('7', LeadStatus.managementMeetingCompleted, 10),
  _lead('8', LeadStatus.onHold, 10),
];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'https://example.invalid', anonKey: 'x');
  });

  testWidgets('Needs attention counts and "All clear"', (t) async {
    t.view.physicalSize = const Size(1000, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NeedsAttentionCard(
          leads: _leads,
          approvalCount: 0,
          now: DateTime(2026, 11, 12),
        ),
      ),
    ));
    // Zero lines share one "All clear" line instead of a box each.
    expect(find.text('Approvals waiting on you'), findsNothing);
    expect(
        find.text(
            'All clear: top priority sites · approvals · competitor checks'),
        findsOneWidget);
    Text countOf(String title) => t.widget<Text>(find.descendant(
        of: find.ancestor(of: find.text(title), matching: find.byType(Row)).first,
        matching: find.byWidgetPredicate(
            (w) => w is Text && int.tryParse(w.data ?? '') != null)));
    expect(countOf('Owner not met yet').data, '2');
    // Open (not closed / dropped) and added over 90 days ago: 2 and 3.
    expect(countOf('Open over 90 days').data, '2');
    expect(countOf('In legal').data, '1');
    // Removed: reviews have their own card; "no next step" was unreliable.
    expect(find.text('Reviews overdue'), findsNothing);
    expect(find.text('No next step planned'), findsNothing);
  });

  testWidgets('All clear when nothing is waiting', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: AttentionList(items: [
          AttentionItem(
            icon: Icons.gavel_rounded,
            color: Colors.purple,
            title: 'In legal',
            subtitle: '',
            count: 0,
            clearLabel: 'legal',
          ),
        ]),
      ),
    ));
    expect(find.text('In legal'), findsNothing);
    expect(find.text('All clear — nothing is waiting right now'), findsOneWidget);
  });

  testWidgets('Property pipeline: stages with acres, on hold / dropped',
      (t) async {
    t.view.physicalSize = const Size(1000, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: PropertyPipelineCard(leads: _leads)),
    ));
    expect(find.text('Owner meeting pending'), findsOneWidget);
    // Owner met = completed + management meeting completed.
    final met = find.ancestor(
        of: find.text('Owner met'), matching: find.byType(Column)).first;
    expect(find.descendant(of: met, matching: find.text('2')), findsOneWidget);
    expect(find.text('2.0 ac'), findsWidgets); // closed: one 2-acre site
    expect(find.text('1 on hold'), findsOneWidget);
    expect(find.text('1 dropped'), findsOneWidget);
  });
}
