import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/mgmt_visit_plan.dart';
import 'package:fomra_ls/screens/management_visits/management_visits_screen.dart';
import 'package:fomra_ls/services/app_store.dart';
import 'package:fomra_ls/services/auth_service.dart';
import 'package:fomra_ls/services/mgmt_visit_service.dart';
import 'package:fomra_ls/services/notification_hub.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)
        ..connectionTimeout = const Duration(milliseconds: 1);
}

LandLead _lead(String id, String village, LeadStatus s) => LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '12.9,80.0$id',
      village: village,
      taluk: '',
      district: 'D',
      pincode: '',
      surveyNumber: '',
      landExtent: '2 Acre',
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 11, 1),
      createdByName: 'Saurabh',
      status: s,
    );

MgmtVisitStop _stop(String id, {String? outcome}) => MgmtVisitStop(
      planId: 'p',
      leadId: id,
      leadLabel: 'Site $id',
      village: 'Mappedu',
      executiveName: 'Saurabh',
      lat: 12.9,
      lng: 80.0,
      outcome: outcome,
    );

Future<void> _pump(WidgetTester t) async {
  // Wide like review_list_rows_test: the shared app bar fits the test font.
  t.view.physicalSize = const Size(1400, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const MaterialApp(
      home: ManagementVisitsScreen(refreshOnOpen: false)));
  await t.pump(const Duration(milliseconds: 200));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  NotificationHub.instance.stop();
  // The app shell's first data calls retry with back-off; let them run out.
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(seconds: 10));
  }
}

void main() {
  setUpAll(() async {
    HttpOverrides.global = _NoNet();
    SharedPreferences.setMockInitialValues(
        {'login_portal': 'management', 'local_auth_session': 'true'});
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'x',
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    Supabase.instance.client.auth.stopAutoRefresh();
    await AuthService.instance.restoreSession();
    AppStore.instance.setLeads([
      _lead('1', 'Mappedu', LeadStatus.legal),
      _lead('2', 'Mappedu', LeadStatus.dropped),
      _lead('3', 'Nemili', LeadStatus.negotiation),
      _lead('4', 'Nemili', LeadStatus.prospectMeetingPending),
    ]);
  });

  testWidgets('due list leaves out dropped and visited sites', (t) async {
    MgmtVisitService.instance.debugSeed(visited: {'4'});
    await _pump(t);
    expect(find.text('Not yet visited by management · 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('due-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('due-2')), findsNothing);
    expect(find.byKey(const ValueKey('due-4')), findsNothing);
    expect(find.textContaining('No visit planned'), findsOneWidget);
    await _done(t);
  });

  testWidgets('management: draft can be confirmed', (t) async {
    MgmtVisitService.instance.debugSeed(
      open: MgmtVisitPlan(id: 'p', stops: [_stop('1'), _stop('3')]),
    );
    await _pump(t);
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Ask management to confirm'), findsNothing);
    final box = t.widget<Checkbox>(find.descendant(
        of: find.byKey(const ValueKey('due-1')),
        matching: find.byType(Checkbox)));
    expect(box.value, isTrue);
    await _done(t);
  });

  testWidgets('on the day: Visited / Skip per open site, Finish', (t) async {
    MgmtVisitService.instance.debugSeed(
      open: MgmtVisitPlan(
        id: 'p',
        status: MgmtVisitPlanStatus.confirmed,
        visitDate: DateTime(2026, 12, 3),
        stops: [_stop('1', outcome: 'visited'), _stop('3')],
      ),
    );
    await _pump(t);
    expect(find.text('Visited'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Finish visit day'), findsOneWidget);
    expect(find.text('Visited 1 · Skipped 0 · Left 1'), findsOneWidget);
    await _done(t);
  });
}
