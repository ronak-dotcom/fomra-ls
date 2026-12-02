import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/services/auth_service.dart';
import 'package:fomra_ls/services/land_lead_service.dart';
import 'package:fomra_ls/services/offline_lead_cache.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

bool _netDown = false;

Map<String, dynamic> _row(String id) => {
      'id': id, 'input_source': 'broker', 'location': 'Near lake', 'gps_coordinates': '',
      'village': 'Mappedu', 'taluk': '', 'district': 'Chengalpattu', 'pincode': '',
      'survey_number': '12', 'sub_division': '1A', 'land_extent': '4 Acre',
      'owner_name': '', 'lead_name': 'Mappedu 4 Acres', 'contact_details': '',
      'land_type': 'agricultural', 'road_width': '', 'notes': '', 'broker_name': 'Ravi',
      'broker_contact': '9840012345', 'access_details': 'Outright Purchase\nRate per Acre: ₹4 Cr',
      'added_on': '2026-11-20T10:00:00Z', 'created_by_name': 'Saurabh',
      'status': 'negotiation',
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'login_portal': 'employee',
      'local_auth_session': 'true',
      'login_email': 'saurabh@x.in',
      'login_display_name': 'Saurabh',
    });
    final client = MockClient((req) async {
      if (_netDown) throw http.ClientException('Failed to fetch');
      final p = req.url.path;
      final body = p.endsWith('/land_leads') ? [_row('20'), _row('21')] : [];
      return http.Response(jsonEncode(body), 200,
          headers: {'content-type': 'application/json'}, request: req);
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'x',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    Supabase.instance.client.auth.stopAutoRefresh();
    await AuthService.instance.restoreSession();
    OfflineLeadCache.debugStore = <String, Uint8List>{};
  });

  test('leads load live, are kept on the phone, and show with no signal',
      () async {
    final live = await LandLeadService.getAllOrSaved();
    expect(live.map((l) => l.leadId), ['20', '21']);
    expect(OfflineLeadCache.instance.showingSavedFrom, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(OfflineLeadCache.debugStore, hasLength(1));
    // The saved copy names the person by a key, not their address.
    expect(OfflineLeadCache.debugStore!.keys.single, isNot(contains('saurabh@x.in')));

    _netDown = true;
    final saved = await LandLeadService.getAllOrSaved();
    expect(saved.map((l) => l.leadId), ['20', '21']);
    expect(saved.first.accessDetails, contains('₹4 Cr'));
    expect(OfflineLeadCache.instance.showingSavedFrom, isNotNull);

    // Back online: live again.
    _netDown = false;
    await LandLeadService.getAllOrSaved();
    expect(OfflineLeadCache.instance.showingSavedFrom, isNull);
  });

  test('signing out removes the saved leads', () async {
    await LandLeadService.getAllOrSaved();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(OfflineLeadCache.debugStore, isNotEmpty);
    await OfflineLeadCache.instance.clear();
    expect(OfflineLeadCache.debugStore, isEmpty);
    _netDown = true;
    await expectLater(LandLeadService.getAllOrSaved(), throwsA(anything));
    _netDown = false;
  });
}
