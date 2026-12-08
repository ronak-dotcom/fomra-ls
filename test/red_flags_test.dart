import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/red_flags.dart';
import 'package:fomra_ls/screens/land_lead/site_visit_dialog.dart';
import 'package:fomra_ls/services/red_flag_service.dart';
import 'package:fomra_ls/theme/app_theme.dart';
import 'package:fomra_ls/widgets/red_flags.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the fake server saw.
final _posts = <String, List<Object?>>{};
Map<String, dynamic>? _savedCheck;
List<Map<String, dynamic>> _answers = [];

const _payload = {
  'v': 1,
  'checkedAt': '2026-12-03T04:30:00.000Z',
  'complete': true,
  'land': {'source': 'records', 'label': '94/1A', 'acres': 1.15},
  'kinds': {
    'burial': 'red',
    'wine': 'amber',
    'waste': 'clear',
    'ht': 'clear',
    // Only a plot with no digitised record: not a red flag.
    'revenue': 'clear',
  },
  'items': [
    {
      'kind': 'burial',
      'what': 'Burial ground',
      'name': 'Sudukaadu',
      'distanceM': 40,
      'level': 'red',
      'source': 'OpenStreetMap',
    },
    {
      'kind': 'wine',
      'what': 'TASMAC liquor shop',
      'name': 'Shop 4016',
      'distanceM': 320,
      'level': 'amber',
      'source': 'TNGIS',
    },
    {
      'kind': 'ht',
      'what': '11 kV line',
      'detail': '11 kV',
      'distanceM': 20,
      'level': 'info',
      'source': 'TNGIS',
    },
    {
      'kind': 'revenue',
      'what': 'No digitised record — check',
      'name': '82 (40 m)',
      'distanceM': 40,
      'level': 'info',
      'check': true,
      'source': 'Revenue records',
    },
    {
      'kind': 'revenue',
      'what': 'Village natham',
      'name': 'Survey 183/4',
      'distanceM': 142,
      'level': 'info',
      'source': 'Revenue records',
    },
  ],
  'surveysNear': [
    {
      'survey': '94/1A',
      'distanceM': 0,
      'isLand': true,
      'classification': 'Wet',
      'recorded': true,
      'districtCode': 3,
      'talukCode': 14,
      'villageCode': '075'
    },
    {
      'survey': '94/2',
      'distanceM': 0,
      'classification': 'Wet',
      'recorded': true,
      'districtCode': 3,
      'talukCode': 14,
      'villageCode': '075'
    },
    {
      'survey': '82',
      'distanceM': 40,
      'recorded': false,
      'districtCode': 3,
      'talukCode': 14,
      'villageCode': '075'
    },
    {
      'survey': '96/2',
      'distanceM': 60,
      'classification': 'Poramboke',
      'government': true,
      'what': 'Road / cart-track',
      'recorded': true,
      'districtCode': 3,
      'talukCode': 14,
      'villageCode': '075'
    },
  ],
};

LandLead _lead({String gps = '12.81456, 80.09391'}) => LandLead(
      leadId: '77',
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: gps,
      village: 'Mappedu',
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: '94',
      landExtent: '4 Acre',
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 11, 1),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((req) async {
      http.Response j(Object? o, [int code = 200]) =>
          http.Response(jsonEncode(o), code,
              headers: {'content-type': 'application/json'}, request: req);
      final table = req.url.path.split('/').last;
      if (req.method == 'POST') {
        final body = jsonDecode(req.body);
        (_posts[table] ??= []).add(body);
        if (table == 'land_lead_site_visits') {
          return j({
            ...(body as Map),
            'logged_by_name': 'Exec',
            'created_at': DateTime.now().toIso8601String(),
          }, 201);
        }
        return j(body is List ? body : [body], 201);
      }
      if (table == 'lead_red_flags' && req.method == 'GET') {
        return _savedCheck == null
            ? http.Response('', 406,
                headers: {'content-type': 'application/json'}, request: req)
            : j(_savedCheck);
      }
      if (table == 'lead_red_flag_answers' && req.method == 'GET') {
        return j(_answers);
      }
      return j([]);
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'x',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  setUp(() {
    _posts.clear();
    _savedCheck = null;
    _answers = [];
    RedFlagStore.instance.debugSet(const {});
  });

  group('LeadRedFlags', () {
    final check = RedFlagCheck.fromPayload(Map<String, dynamic>.from(_payload));
    RedFlagAnswer ans(RedFlagKind k, bool present, int day) => RedFlagAnswer(
          id: '$k$day',
          leadId: '77',
          kind: k,
          present: present,
          answeredAt: DateTime(2026, 12, day),
        );

    test('reads the saved map check', () {
      expect(check.kinds[RedFlagKind.burial], RedFlagLevel.red);
      expect(check.kinds[RedFlagKind.wine], RedFlagLevel.amber);
      expect(check.itemsOf(RedFlagKind.ht).single.isInfo, isTrue);
      // One plot with two records shows once.
      final twice = RedFlagCheck.fromPayload({
        'kinds': {'revenue': 'red'},
        'items': [
          for (var n = 0; n < 2; n++)
            {
              'kind': 'revenue',
              'what': 'Channel (Vaikkal)',
              'name': 'Survey 410/2',
              'distanceM': 16,
              'level': 'red',
            },
        ],
      });
      expect(twice.itemsOf(RedFlagKind.revenue), hasLength(1));
      expect(check.surveysNear.map((s) => s.survey),
          ['94/1A', '94/2', '82', '96/2']);
      expect(check.surveysNear.first.villageCode, '075');
      expect(check.surveysNear.first.isLand, isTrue);
      expect(check.surveysNear.first.surveyNumber, '94');
      expect(check.surveysNear[2].recorded, isFalse);
      expect(check.kinds[RedFlagKind.revenue], RedFlagLevel.clear);
      expect(check.itemsOf(RedFlagKind.revenue).first.isNoRecord, isTrue);
      expect(check.land.label, '94/1A');
      expect(check.land.isPin, isFalse);
    });

    test('the map decides until someone answers', () {
      final f = LeadRedFlags(check: check);
      expect(f.overall, RedFlagLevel.red);
      expect(f.levelOf(RedFlagKind.revenue), RedFlagLevel.clear);
      expect(const LeadRedFlags().levelOf(RedFlagKind.revenue),
          RedFlagLevel.unchecked);
    });

    test('the latest answer overrides the map (No clears, Yes is red)', () {
      final f = LeadRedFlags(check: check, answers: [
        ans(RedFlagKind.burial, false, 2),
        ans(RedFlagKind.burial, true, 1),
        ans(RedFlagKind.wine, false, 2),
      ]);
      expect(f.levelOf(RedFlagKind.burial), RedFlagLevel.clear);
      expect(f.levelOf(RedFlagKind.wine), RedFlagLevel.clear);
      // Plots without a digitised record are not a flag: all clear.
      expect(f.overall, RedFlagLevel.clear);

      final g = LeadRedFlags(answers: [ans(RedFlagKind.revenue, true, 3)]);
      expect(g.overall, RedFlagLevel.red);
      expect(g.kindsAt(RedFlagLevel.red), [RedFlagKind.revenue]);
    });

    test('summary rows from the database', () {
      final s = RedFlagSummary.fromRow({
        'level': 'red',
        'red_kinds': ['burial', 'revenue', 'nonsense'],
        'amber_kinds': ['wine'],
      });
      expect(s.level, RedFlagLevel.red);
      expect(s.redKinds, [RedFlagKind.burial, RedFlagKind.revenue]);
      expect(s.amberKinds, [RedFlagKind.wine]);
    });
  });

  group('answers', () {
    test('site visit answers keep their ids, so a resend adds nothing twice',
        () {
      final r = RedFlagReplies();
      for (final k in RedFlagKindX.mapKinds) {
        r.answer(k, k == RedFlagKind.ht);
      }
      r.distance[RedFlagKind.ht]!.text = '25';
      final at = DateTime(2026, 12, 3, 10);
      final a = r.toAnswers(leadId: '77', at: at);
      final b = r.toAnswers(leadId: '77', at: at);
      expect(r.complete, isTrue);
      expect(a.map((x) => x.id), b.map((x) => x.id));
      final ht = a.firstWhere((x) => x.kind == RedFlagKind.ht);
      expect(ht.present, isTrue);
      expect(ht.distanceM, 25);
      expect(ht.toRow()['source'], 'site_visit');
      final back = RedFlagAnswer.fromRow(ht.toRow())!;
      expect(back.id, ht.id);
      expect(back.answeredAt, at);
      r.dispose();
    });

    test('the check is told the lead\'s survey numbers (to find the land)', () {
      final lead = LandLead(
        leadId: '38',
        inputSource: InputSource.broker,
        location: '',
        gpsCoordinates: '12.85, 79.98',
        village: '',
        taluk: '',
        district: '',
        pincode: '',
        surveyNumber: ' 201 ',
        subDivision: '1A',
        additionalSurveyNumbers: const [
          SurveyEntry(surveyNumber: '203', subDivision: ''),
          SurveyEntry(surveyNumber: ''),
        ],
        landExtent: '',
        ownerName: '',
        contactDetails: '',
        landType: LandType.agricultural,
        roadWidth: '',
        accessDetails: '',
        notes: '',
        addedOn: DateTime(2026, 9, 1),
      );
      expect(RedFlagService.surveysOf(lead), [
        {'survey': '201', 'sub': '1A'},
        {'survey': '203', 'sub': ''},
      ]);
    });

    test('a resend of answers already saved counts as saved', () async {
      final a = RedFlagAnswer(
        id: '11111111-1111-4111-8111-111111111111',
        leadId: '77',
        kind: RedFlagKind.revenue,
        present: false,
        answeredAt: DateTime(2026, 12, 3),
      );
      await RedFlagService.saveAnswers([a]);
      expect(_posts['lead_red_flag_answers'], hasLength(1));
    });
  });

  Future<void> pumpIn(WidgetTester t, Widget child,
      {double width = 420}) async {
    t.view.physicalSize = Size(width, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  group('Infrastructure tab card', () {
    testWidgets('lists what is near, by kind, with distance and source',
        (t) async {
      _savedCheck = {'payload': _payload, 'checked_at': '2026-12-03T04:30:00Z'};
      _answers = [
        {
          'id': 'a1',
          'lead_id': '77',
          'kind': 'wine',
          'present': false,
          'source': 'site_visit',
          'answered_by_name': 'Priya',
          'answered_at': '2026-12-02T06:00:00Z',
        },
      ];
      await pumpIn(t, LeadRedFlagCard(lead: _lead(), autoCheck: false));

      expect(find.text('Red flags near the land'), findsOneWidget);
      expect(find.text('Red flag'), findsOneWidget);
      expect(
          find.textContaining(
              'Burial ground "Sudukaadu" · 40 m · OpenStreetMap'),
          findsOneWidget);
      expect(find.text('Within 100 m'), findsOneWidget);
      // The site visit said No: the wine shop is clear, and says why.
      expect(find.textContaining('Site visit: No by Priya'), findsOneWidget);
      expect(find.textContaining('overrides the map'), findsOneWidget);
      // 11 kV is listed but not a flag.
      expect(find.textContaining('11 kV line · 20 m · TNGIS · not a red flag'),
          findsOneWidget);
      // Measured from the land, not the pin.
      expect(find.textContaining('survey 94/1A on the revenue map, 1.15 acre'),
          findsOneWidget);
      // Revenue records: plots within 100 m with what each record says.
      // No digitised record: the revenue line is clear, with a highlighted
      // "check manually" note listing the plots.
      expect(find.text('Check records'), findsNothing);
      expect(find.byKey(const ValueKey('revenue-no-record')), findsOneWidget);
      expect(find.textContaining('No digitised record — check manually.'),
          findsOneWidget);
      expect(find.textContaining('with the VAO: 82 (40 m)'), findsOneWidget);
      expect(find.textContaining('Village natham · Survey 183/4 · 142 m'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('survey-near-94/1A')), findsOneWidget);
      expect(find.text('94/1A (this land)'), findsOneWidget);
      expect(find.text('94/2 · 0 m · Wet'), findsOneWidget);
      expect(find.text('82 · 40 m · no record'), findsOneWidget);
      expect(find.text('96/2 · 60 m · Road / cart-track'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('revenue records check is saved as an answer', (t) async {
      _savedCheck = {'payload': _payload, 'checked_at': '2026-12-03T04:30:00Z'};
      await pumpIn(t, LeadRedFlagCard(lead: _lead(), autoCheck: false));
      await t.tap(find.byKey(const ValueKey('revenue-yes')));
      await t.pump();
      await t.enterText(
          find.byKey(const ValueKey('revenue-note')), 'S.No 95 Mayanam');
      await t.tap(find.byKey(const ValueKey('revenue-save')));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }
      final rows = _posts['lead_red_flag_answers']!.single as List;
      final row = rows.single as Map;
      expect(row['kind'], 'revenue');
      expect(row['present'], isTrue);
      expect(row['note'], 'S.No 95 Mayanam');
      expect(row['source'], 'lead_page');
      expect(find.textContaining('Yes — burial ground / water body / natham'),
          findsOneWidget);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('no GPS: says so, and offers no map check', (t) async {
      await pumpIn(t, LeadRedFlagCard(lead: _lead(gps: ''), autoCheck: true));
      expect(find.textContaining('has no GPS location'), findsOneWidget);
      expect(find.byKey(const ValueKey('red-flag-check-again')), findsNothing);
      expect(find.text('Not checked'), findsWidgets);
    });

    testWidgets('fits a narrow phone', (t) async {
      _savedCheck = {'payload': _payload, 'checked_at': '2026-12-03T04:30:00Z'};
      await pumpIn(t, LeadRedFlagCard(lead: _lead(), autoCheck: false),
          width: 320);
      expect(t.takeException(), isNull);
    });
  });

  group('badges', () {
    testWidgets('red and amber leads show a badge; clear ones nothing',
        (t) async {
      RedFlagStore.instance.debugSet({
        '1': const RedFlagSummary(
            level: RedFlagLevel.red, redKinds: [RedFlagKind.burial]),
        '2': const RedFlagSummary(
            level: RedFlagLevel.amber, amberKinds: [RedFlagKind.wine]),
        '3': const RedFlagSummary(level: RedFlagLevel.clear),
        '5': const RedFlagSummary(
            level: RedFlagLevel.amber,
            amberKinds: [RedFlagKind.wine, RedFlagKind.revenue]),
      });
      await pumpIn(
        t,
        const Column(children: [
          RedFlagBadge(leadId: '1'),
          RedFlagBadge(leadId: '2'),
          RedFlagBadge(leadId: '3'),
          RedFlagBadge(leadId: '4'),
          LeadRedFlagBanner(leadId: '1'),
          LeadRedFlagBanner(leadId: '5'),
        ]),
      );
      expect(find.text('Red flag'), findsOneWidget);
      expect(find.text('Check nearby'), findsOneWidget);
      expect(find.byKey(const ValueKey('red-flag-badge-3')), findsNothing);
      expect(find.text('Red flag within 100 m: Burial / cremation ground'),
          findsOneWidget);
      expect(
          find.text(
              'To check: Wine shop within 500 m, revenue records of nearby plots'),
          findsOneWidget);
    });
  });

  group('Site visit screen', () {
    Future<void> open(WidgetTester t) async {
      t.view.physicalSize = const Size(420, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        home:
            const Scaffold(body: Center(child: SiteVisitDialog(leadId: '77'))),
      ));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('asks the four questions and will not save until answered',
        (t) async {
      await open(t);
      expect(find.text('Near the land (within 100 m)'), findsOneWidget);
      for (final k in RedFlagKindX.mapKinds) {
        expect(find.text(k.label), findsOneWidget);
      }
      await t.tap(find.text('Site visit done'));
      await t.pump();
      expect(
          find.textContaining('Answer what is near the land'), findsOneWidget);
      expect(_posts['land_lead_site_visits'], isNull);
    });

    testWidgets('a Yes asks how far; the answers are saved with the visit',
        (t) async {
      await open(t);
      for (final k in RedFlagKindX.mapKinds) {
        final yes = k == RedFlagKind.ht;
        await t.ensureVisible(
            find.byKey(ValueKey('near-${k.name}-${yes ? 'yes' : 'no'}')));
        await t
            .tap(find.byKey(ValueKey('near-${k.name}-${yes ? 'yes' : 'no'}')));
        await t.pump();
      }
      expect(find.byKey(const ValueKey('near-ht-distance')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('near-ht-distance')), '30');
      await t.ensureVisible(find.text('Site visit done'));
      await t.tap(find.text('Site visit done'));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(_posts['land_lead_site_visits'], hasLength(1));
      final rows =
          (_posts['lead_red_flag_answers']!.single as List).cast<Map>();
      expect(rows, hasLength(4));
      final ht = rows.firstWhere((r) => r['kind'] == 'ht');
      expect(ht['present'], isTrue);
      expect(ht['distance_m'], 30);
      expect(ht['source'], 'site_visit');
      expect(rows.where((r) => r['present'] == true), hasLength(1));
      await t.pump(const Duration(seconds: 5));
    });
  });

  group('which survey a red flag is in', () {
    test('items read and show their survey', () {
      final ht = RedFlagItem.fromJson({
        'kind': 'ht',
        'what': '33 kV line',
        'name': 'NAVALUR',
        'distanceM': 29,
        'level': 'red',
        'source': 'TNGIS',
        'survey': '203',
      })!;
      expect(ht.survey, '203');
      expect(ht.surveyText, 'S.No. 203');
      final onLand = RedFlagItem.fromJson({
        'kind': 'ht',
        'what': '33 kV line',
        'distanceM': 0,
        'level': 'red',
        'survey': '201/1A',
        'surveyOnLand': true,
      })!;
      expect(onLand.surveyText, 'on this land (S.No. 201/1A)');
      // A revenue find is already named by its survey.
      final natham = RedFlagItem.fromJson({
        'kind': 'revenue',
        'what': 'Village natham',
        'name': 'Survey 183/4',
        'distanceM': 42,
        'level': 'red',
        'survey': '183/4',
      })!;
      expect(natham.surveyText, '');
      // Checks saved before surveys were recorded.
      expect(RedFlagItem.fromJson(Map<String, dynamic>.from(
              (_payload['items'] as List).first as Map))!
          .surveyText, '');
    });

    test('the banner names the survey of each red kind', () {
      final check = RedFlagCheck.fromPayload({
        'kinds': {'ht': 'red', 'burial': 'red'},
        'items': [
          {'kind': 'ht', 'what': '33 kV line', 'distanceM': 29,
           'level': 'red', 'survey': '203'},
          {'kind': 'ht', 'what': '33 kV line', 'distanceM': 80,
           'level': 'red', 'survey': '204'},
          {'kind': 'burial', 'what': 'Burial ground', 'distanceM': 40,
           'level': 'red', 'survey': '275/2'},
        ],
      });
      final flags = LeadRedFlags(check: check);
      expect(
          redKindsWithSurvey([RedFlagKind.burial, RedFlagKind.ht], flags),
          'Burial / cremation ground (S.No. 275/2), '
          'HT line / tower (S.No. 203; S.No. 204)');
      // A person's Yes answer has no survey: the label alone.
      final answered = LeadRedFlags(check: check, answers: [
        RedFlagAnswer(
          id: 'a',
          leadId: '1',
          kind: RedFlagKind.burial,
          present: true,
          answeredAt: DateTime(2026, 12, 7),
        ),
      ]);
      expect(redKindsWithSurvey([RedFlagKind.burial], answered),
          'Burial / cremation ground');
      // Not loaded yet.
      expect(redKindsWithSurvey([RedFlagKind.ht], null), 'HT line / tower');
    });
  });
}
