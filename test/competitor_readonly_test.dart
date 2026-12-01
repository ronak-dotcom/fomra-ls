import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/competitor_project.dart';
import 'package:fomra_ls/screens/competitors/competitor_detail_screen.dart';
import 'package:fomra_ls/services/auth_service.dart';
import 'package:fomra_ls/services/competitor_service.dart';
import 'package:fomra_ls/services/notification_hub.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..connectionTimeout = const Duration(milliseconds: 1);
}

void main() {
  setUpAll(() async {
    HttpOverrides.global = _NoNet();
    SharedPreferences.setMockInitialValues({
      'login_portal': 'employee',
      'local_auth_session': 'true',
      'login_email': 'saurabh@fomrahousing.in',
      'login_display_name': 'Saurabh',
    });
    await Supabase.initialize(url: 'https://example.invalid', publishableKey: 'x');
    Supabase.instance.client.auth.stopAutoRefresh();
    await AuthService.instance.restoreSession();
    CompetitorService.instance.debugSeed([
      CompetitorProject(
        id: 'p1', code: 'CMP-007', name: 'Canvas Green Acres', builder: 'Canvas',
        village: 'Pulipakkam', ownerName: 'Devaraj', ownerEmail: 'devaraj@fomrahousing.in',
        quotedPrice: 3500, negotiatedPrice: 3200,
        contacts: const [CompetitorContact(name: 'Ravi', phone: '9840012345', isMain: true)],
      ),
    ]);
  });

  testWidgets('a non-owner sees the project read-only, price check still on', (t) async {
    t.view.physicalSize = const Size(390, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: CompetitorDetailScreen(projectId: 'p1'),
    ));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Edit'), findsNothing);
    expect(find.textContaining('can edit this project'), findsOneWidget);
    expect(find.text('Price check'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    NotificationHub.instance.stop();
    await t.pump(const Duration(seconds: 11));
  });
}
