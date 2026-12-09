import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/analytics/profitability.dart';
import 'package:fomra_ls/models/competitor_project.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/screens/land_lead/profitability_tab.dart';
import 'package:fomra_ls/services/auth_service.dart';
import 'package:fomra_ls/services/competitor_service.dart';
import 'package:fomra_ls/services/profitability_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..connectionTimeout = const Duration(milliseconds: 1);
}

CompetitorProject _layout(String id, double price) => CompetitorProject(
      id: id,
      code: 'CMP-$id',
      name: 'Layout $id',
      builder: 'B',
      village: 'Ikkadu',
      negotiatedPrice: price,
    );

final _lead = LandLead(
  leadId: '126',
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
  accessDetails: 'Outright Purchase\nRate per Acre: ₹1.50 Cr',
  notes: '',
  addedOn: DateTime(2026, 11, 1),
  status: LeadStatus.prospectMeetingCompleted,
);

void main() {
  setUpAll(() async {
    HttpOverrides.global = _NoNet();
    SharedPreferences.setMockInitialValues({
      'login_portal': 'management',
      'local_auth_session': 'true',
      'login_display_name': 'Ronak',
    });
    await Supabase.initialize(url: 'https://example.invalid', publishableKey: 'x');
    Supabase.instance.client.auth.stopAutoRefresh();
    await AuthService.instance.restoreSession();
    CompetitorService.instance.debugSeed([
      _layout('1', 2400),
      _layout('2', 2600),
      _layout('3', 3000),
      _layout('4', 3200),
    ]);
  });

  setUp(() => ProfitabilityService.debugSheets = {});

  testWidgets('works the sheet out from the terms and nearby prices, '
      'recalculates on edit, saves stage 1 and starts stage 2', (t) async {
    t.view.physicalSize = const Size(1200, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: ProfitabilityTab(lead: _lead)),
      ),
    ));
    await t.pump();
    await t.pump();

    // Low (25%) / high (75%) of 2,400 · 2,600 · 3,000 · 3,200.
    expect(find.text('₹2,550'), findsWidgets);
    expect(find.text('₹3,050'), findsWidgets);
    expect(find.textContaining('Low (25%) of 4 nearby layouts'), findsOneWidget);
    expect(find.byKey(const ValueKey('profit-verdict')), findsOneWidget);
    final before = t
        .widget<Text>(find.byKey(const ValueKey('profit-suggestion')))
        .data!;
    expect(before, startsWith('These terms are viable'));

    // Land at ₹6 Cr/acre instead: no longer viable.
    await t.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('profit-landRatePerAcre-1')),
            matching: find.byType(TextField)),
        '60000000');
    await t.pump();
    final after = t
        .widget<Text>(find.byKey(const ValueKey('profit-suggestion')))
        .data!;
    expect(after, isNot(before));
    expect(after, startsWith('Not viable'));
    expect(find.text('Changed by hand'), findsOneWidget);

    // Add a cost line, then save.
    await t.tap(find.byKey(const ValueKey('profit-add-cost')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('profit-save')));
    await t.pump();
    final saved = ProfitabilityService.debugSheets![1]!;
    expect(saved.overrides[ProfitField.landRatePerAcre], 60000000);
    expect(saved.extras, hasLength(1));
    expect(find.textContaining('Saved by'), findsOneWidget);

    // Stage 2 starts as a copy of stage 1.
    await t.tap(find.text('Stage 2 · Owner confirmed'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('profit-start-stage2')));
    await t.pump();
    expect(find.textContaining('Stage 1 (site visit terms): Not viable'),
        findsOneWidget);
    expect(find.text('Not saved yet'), findsOneWidget);
  });
}
