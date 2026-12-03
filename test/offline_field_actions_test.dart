import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/services/offline_queue_store.dart';
import 'package:fomra_ls/services/offline_sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the fake server saw, and how it should answer.
final _calls = <String>[];
bool _netDown = false;
bool _lockedLead = false;
var _visitInserts = 0;
final _flagRows = <List>[];

String _jwt() {
  String b64(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${b64({'sub': 'u1', 'exp': exp, 'role': 'authenticated', 'email': 'exec@x.in'})}.sig';
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((req) async {
      http.Response j(Object o, [int code = 200]) => http.Response(jsonEncode(o), code,
          headers: {'content-type': 'application/json'}, request: req);
      if (_netDown) throw http.ClientException('Failed to fetch');
      final p = req.url.path;
      _calls.add('${req.method} ${p.split('/').last}');
      if (p.endsWith('/land_lead_site_visits') && req.method == 'POST') {
        _visitInserts++;
        final body = jsonDecode(req.body) as Map;
        // A second insert with the same id: already saved.
        if (_visitInserts > 1) {
          return j({'code': '23505', 'message': 'duplicate key value', 'details': '', 'hint': null}, 409);
        }
        return j({...body, 'logged_by_name': 'Exec', 'created_at': DateTime.now().toIso8601String()});
      }
      if (p.endsWith('/lead_red_flag_answers') && req.method == 'POST') {
        _flagRows.add(jsonDecode(req.body) as List);
        if (_flagRows.length > 1) {
          return j({'code': '23505', 'message': 'duplicate key value', 'details': '', 'hint': null}, 409);
        }
        return j(_flagRows.last, 201);
      }
      if (p.endsWith('/land_leads') && req.method == 'PATCH' && _lockedLead) {
        return j({
          'code': 'P0001',
          'message': 'Lead 20 is dropped and its status is locked.',
          'details': '',
          'hint': null,
        }, 400);
      }
      if (p.endsWith('/land_leads') && req.method == 'GET') {
        return j({'notes': 'Old note', 'status': 'prospectMeetingPending'});
      }
      if (p.endsWith('/notifications')) return j([{'id': 'n1'}], 201);
      return j([]);
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'x',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false, autoRefreshToken: false),
    );
    final exp = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': _jwt(),
      'token_type': 'bearer',
      'expires_in': 7200,
      'expires_at': exp,
      'refresh_token': 'r',
      'user': {
        'id': 'u1',
        'aud': 'authenticated',
        'email': 'exec@x.in',
        'app_metadata': {},
        'user_metadata': {},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
  });

  setUp(() async {
    _calls.clear();
    _netDown = false;
    _lockedLead = false;
    _visitInserts = 0;
    _flagRows.clear();
    for (final o in await OfflineQueueStore.load()) {
      await OfflineQueueStore.remove(o.id);
    }
    await OfflineSyncService.instance.refreshPendingCount();
  });

  final sync = OfflineSyncService.instance;

  test('saved now when the network answers', () async {
    var ran = false;
    final now = await sync.runOrQueue(
      type: OfflineOpType.note,
      label: 'Note · Lead #20',
      payload: {'lead_id': '20', 'entry': 'x'},
      online: () async => ran = true,
    );
    expect(now, isTrue);
    expect(ran, isTrue);
    expect(sync.pendingCount, 0);
  });

  test('no signal: kept on the phone with its label', () async {
    final now = await sync.runOrQueue(
      type: OfflineOpType.siteVisit,
      label: 'Site visit · Lead #20',
      payload: {'lead_id': '20', 'id': 'v1', 'visit_type': 'employee'},
      online: () async => throw http.ClientException('Failed to fetch'),
    );
    expect(now, isFalse);
    expect(sync.pendingCount, 1);
    final op = (await sync.queued()).single;
    expect(op.label, 'Site visit · Lead #20');
    expect(op.leadId, '20');
  });

  test('too slow counts as no signal', () async {
    final now = await sync.runOrQueue(
      type: OfflineOpType.followUp,
      label: 'Follow-up',
      payload: {'lead_id': '20', 'id': 'f1', 'title': 'Call'},
      timeout: const Duration(milliseconds: 20),
      online: () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    expect(now, isFalse);
  });

  test('a refusal is shown at once, not kept', () async {
    await expectLater(
      sync.runOrQueue(
        type: OfflineOpType.stageChange,
        label: 'Stage',
        payload: {'lead_id': '20'},
        online: () async => throw const PostgrestException(
            message: 'locked', code: 'P0001'),
      ),
      throwsA(isA<PostgrestException>()),
    );
    expect(sync.pendingCount, 0);
  });

  test('back online: uploads in order; a site visit saved twice counts once',
      () async {
    for (final id in ['v1', 'v2']) {
      await sync.runOrQueue(
        type: OfflineOpType.siteVisit,
        label: 'Site visit $id',
        payload: {
          'lead_id': '20',
          'id': 'v1', // the same visit, queued twice
          'visited_at': DateTime(2026, 12, 2, 11).toUtc().toIso8601String(),
          'visit_type': 'employee',
        },
        online: () async => throw http.ClientException('Failed to fetch'),
      );
    }
    final synced = await sync.syncNow();
    expect(synced, 2);
    expect(sync.pendingCount, 0);
    expect(_visitInserts, 2);
  });

  test('a site visit kept on the phone uploads what was near the land, once',
      () async {
    final flags = [
      for (final k in ['burial', 'wine', 'waste', 'ht'])
        {
          'id': 'f-$k',
          'lead_id': '20',
          'kind': k,
          'present': k == 'ht',
          if (k == 'ht') 'distance_m': 30,
          'note': '',
          'source': 'site_visit',
          'answered_by_name': 'Exec',
          'answered_at': DateTime(2026, 12, 2, 11).toUtc().toIso8601String(),
        },
    ];
    for (var i = 0; i < 2; i++) {
      await sync.runOrQueue(
        type: OfflineOpType.siteVisit,
        label: 'Site visit',
        payload: {
          'lead_id': '20',
          'id': 'v1',
          'visited_at': DateTime(2026, 12, 2, 11).toUtc().toIso8601String(),
          'visit_type': 'employee',
          'red_flags': flags,
        },
        online: () async => throw http.ClientException('Failed to fetch'),
      );
    }
    expect(await sync.syncNow(), 2);
    expect(sync.pendingCount, 0);
    expect(sync.failedCount, 0);
    expect(_flagRows.first, hasLength(4));
    expect((_flagRows.first.firstWhere((r) => r['kind'] == 'ht') as Map)['distance_m'], 30);
    // The second upload of the same visit was refused as a duplicate and
    // counted as already saved.
    expect(_flagRows, hasLength(2));
  });

  test('refused on upload: set aside with the reason, management told, '
      'the rest carries on', () async {
    await sync.runOrQueue(
      type: OfflineOpType.stageChange,
      label: 'Stage → Negotiation · Lead #20',
      payload: {'lead_id': '20', 'mode': 'status', 'status': 'negotiation'},
      online: () async => throw http.ClientException('Failed to fetch'),
    );
    await sync.runOrQueue(
      type: OfflineOpType.note,
      label: 'Note · Lead #20',
      payload: {'lead_id': '20', 'entry': '[2/12/2026 11:40] Owner abroad'},
      online: () async => throw http.ClientException('Failed to fetch'),
    );
    _lockedLead = true; // dropped meanwhile
    // The note's own update is to land_leads too; let it through.
    final synced = await sync.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(synced, 0, reason: 'both hit the locked lead in this fake');
    final ops = await sync.queued();
    expect(ops.every((o) => o.refused), isTrue);
    expect(ops.first.lastError, contains('locked'));
    expect(sync.failedCount, 2);
    expect(_calls.where((c) => c == 'POST notifications'), hasLength(2));
  });

  test('no signal while uploading: stops and keeps the order', () async {
    for (final n in ['a', 'b']) {
      await sync.runOrQueue(
        type: OfflineOpType.note,
        label: n,
        payload: {'lead_id': '20', 'entry': n},
        online: () async => throw http.ClientException('Failed to fetch'),
      );
    }
    _netDown = true;
    expect(await sync.syncNow(), 0);
    final ops = await sync.queued();
    expect([for (final o in ops) o.label], ['a', 'b']);
    expect(ops.any((o) => o.refused), isFalse);
  });

  test('retry and discard', () async {
    await sync.runOrQueue(
      type: OfflineOpType.note,
      label: 'x',
      payload: {'lead_id': '20', 'entry': 'x'},
      online: () async => throw http.ClientException('Failed to fetch'),
    );
    final op = (await sync.queued()).single
      ..refused = true
      ..lastError = 'locked';
    await OfflineQueueStore.update(op);
    await sync.refreshPendingCount();
    expect(sync.failedCount, 1);
    await sync.discard(op.id);
    expect(await sync.queued(), isEmpty);
  });

  test('a lead added offline: later entries move to its real id', () async {
    await sync.runOrQueue(
      type: OfflineOpType.siteVisit,
      label: 'v',
      payload: {'lead_id': 'offline_1', 'id': 'v9'},
      online: () async => throw http.ClientException('Failed to fetch'),
    );
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_edit',
      type: OfflineOpType.updateLead,
      createdAt: DateTime.now(),
      payload: {
        'lead': {'lead_id': 'offline_1'},
      },
    ));
    await OfflineQueueStore.renameLead('offline_1', '171');
    final ops = await OfflineQueueStore.load();
    expect(ops.first.leadId, '171');
    expect((ops.last.payload['lead'] as Map)['lead_id'], '171');
  });

  test('what counts as a refusal', () {
    expect(OfflineSyncService.isRefusal(const PostgrestException(message: 'x', code: 'P0001')), isTrue);
    expect(OfflineSyncService.isRefusal(const PostgrestException(message: 'x', code: '42501')), isTrue);
    expect(OfflineSyncService.isRefusal(const PostgrestException(message: 'JWT expired', code: 'PGRST301')), isFalse);
    expect(OfflineSyncService.isRefusal(TimeoutException('slow')), isFalse);
    expect(OfflineSyncService.isRefusal(StateError('locked')), isTrue);
  });
}
