import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/screens/land_lead/add_lead_screen.dart';
import 'package:fomra_ls/services/broker_directory.dart';
import 'package:fomra_ls/services/notification_hub.dart';
import 'package:fomra_ls/services/report_catalog_service.dart';
import 'package:fomra_ls/widgets/land_workspace_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FailFastNoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionTimeout = const Duration(milliseconds: 1);
}

LandLead _lead(
  String id, {
  InputSource source = InputSource.broker,
  int? chain,
  String broker = 'Mani',
  String phone = '9514813669',
}) =>
    LandLead(
      leadId: id,
      inputSource: source,
      location: 'Pulipakkam',
      gpsCoordinates: '',
      village: 'Pulipakkam',
      taluk: '',
      district: 'Chengalpattu',
      pincode: '',
      surveyNumber: '',
      landExtent: '2 acre',
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 11, 20),
      createdByName: 'Saurabh',
      brokerName: source == InputSource.broker ? broker : '',
      brokerContact: source == InputSource.broker ? phone : '',
      brokerChain: chain,
    );

void main() {
  test('broker chain labels', () {
    expect(BrokerChain.label(null), 'Not recorded');
    expect(BrokerChain.label(0), 'Direct to owner');
    expect(BrokerChain.label(2), '2 in between');
    expect(BrokerChain.label(4), '4+ in between');
  });

  test('filter: broker leads by chain, not-recorded included', () {
    final direct = _lead('1', chain: 0);
    final two = _lead('2', chain: 2);
    final none = _lead('3');
    final owner = _lead('4', source: InputSource.landowner, chain: 0);
    final f = LandWorkspaceFilters(brokerChains: {0});
    expect([direct, two, none, owner].where(f.matches), [direct]);
    f.brokerChains
      ..clear()
      ..addAll({2, LandWorkspaceFilters.notRecordedChain});
    expect([direct, two, none, owner].where(f.matches), [two, none]);
    expect(f.activeCount, 2);
    expect(f.copy().brokerChains, f.brokerChains);
    f.clear();
    expect(f.brokerChains, isEmpty);
  });

  test('Brokers report: direct share of the lands where it was recorded', () {
    final data = ReportCatalogService.buildPreview(
      kind: ReportKind.brokers,
      leads: [
        _lead('1', chain: 0),
        _lead('2', chain: 2),
        _lead('3'),
        _lead('4', broker: 'Ravi', phone: '9840012345'),
      ],
    );
    final sec = data.sections.single;
    expect([for (final c in sec.shownColumns) sec.headers[c]],
        ['Broker', 'Lands', 'Still live', 'Direct share', 'Signed']);
    final mani = sec.rows.firstWhere((r) => r.first == 'Mani');
    expect(mani.sublist(10), ['1', '2', '50%']);
    final ravi = sec.rows.firstWhere((r) => r.first == 'Ravi');
    expect(ravi.last, '-');
    expect(data.summary.last.value, '1 of 2 recorded');
  });

  group('Add Lead form', () {
    setUpAll(() async {
      HttpOverrides.global = _FailFastNoNetwork();
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
          url: 'https://example.invalid', publishableKey: 'x');
      // No session to refresh; its periodic timer would outlive the test.
      Supabase.instance.client.auth.stopAutoRefresh();
      BrokerDirectory.instance.debugSeed(const []);
    });

    // The app shell's notification bell starts a poll; stop it so no timer
    // outlives the test.
    Future<void> done(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      NotificationHub.instance.stop();
      await t.pump(const Duration(seconds: 11));
    }

    Future<void> pump(WidgetTester t, {LandLead? existing}) async {
      t.view.physicalSize = const Size(900, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: AddLeadScreen(existingLead: existing),
      ));
      await t.pump(const Duration(milliseconds: 200));
    }

    testWidgets('new lead: no owner details; broker chain required',
        (t) async {
      await pump(t);
      expect(find.text('Owner Details'), findsNothing);
      expect(find.text('Does the broker know the owner?'), findsNothing);

      await t.tap(find.byType(DropdownButtonFormField<InputSource>));
      await t.pumpAndSettle();
      await t.tap(find.text('Broker').last);
      await t.pumpAndSettle();
      expect(find.text('* Required'), findsWidgets);
      expect(find.byKey(const ValueKey('broker-chain-0')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('broker-chain-2')));
      await t.pump();
      expect(find.text('Broker → 2 people → Owner'), findsOneWidget);
      await done(t);
    });

    testWidgets('edit lead keeps owner details; chain optional', (t) async {
      await pump(t, existing: _lead('7'));
      expect(find.text('Owner Details'), findsWidgets);
      expect(find.text('Not recorded yet'), findsOneWidget);
      await done(t);
    });
  });
}
