import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/screens/land_lead/meeting_log_dialog.dart';
import 'package:fomra_ls/widgets/land_workspace_ui.dart';
import 'package:fomra_ls/widgets/management_home_cards.dart';

LandLead _lead(String id,
        {bool top = false,
        DateTime? at,
        LeadStatus status = LeadStatus.prospectMeetingCompleted}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'Ikkadu',
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: '',
      landExtent: '4 acre',
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 11, 1),
      status: status,
      topPriority: top,
      topPriorityAt: at,
    );

void main() {
  test('the Top priority filter keeps only ticked sites', () {
    final f = LandWorkspaceFilters(topPriority: true);
    expect(f.matches(_lead('1', top: true)), isTrue);
    expect(f.matches(_lead('2')), isFalse);
    // The old stage-based "High priority" no longer applies.
    expect(f.matches(_lead('3', status: LeadStatus.prospectMeetingPending)),
        isFalse);
    final chips = f.activeChips(() {});
    expect(chips.map((c) => c.label), contains('★ Top priority'));
  });

  test('Top priority sites: active only, newest first', () {
    final sites = topPrioritySites([
      _lead('old', top: true, at: DateTime(2026, 12, 1)),
      _lead('new', top: true, at: DateTime(2026, 12, 7)),
      _lead('plain'),
      _lead('dropped', top: true, status: LeadStatus.dropped),
    ]);
    expect(sites.map((l) => l.leadId), ['new', 'old']);
  });

  testWidgets('the meeting tick toggles', (t) async {
    var value = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => TopPriorityTick(
            value: value,
            onChanged: (v) => set(() => value = v),
          ),
        ),
      ),
    ));
    expect(find.text('Top priority site'), findsOneWidget);
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(value, isTrue);
  });
}
