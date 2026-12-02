import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/screens/land_lead/site_visit_dialog.dart';
import 'package:fomra_ls/services/land_lead_service.dart';
import 'package:fomra_ls/theme/app_theme.dart';
import 'package:fomra_ls/utils/photo_shrink.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..connectionTimeout = const Duration(milliseconds: 1);
}

Uint8List _jpeg(int w, int h, {int quality = 90}) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, (x * 7 + y * 13) % 256, (x * y) % 256, (x + y) % 256);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: quality));
}

// Storage uploads, the lead's photo update and the row read, recorded.
final _uploads = <String>[];
Map<String, dynamic>? _savedPhotos;
var _existing = <String>[];

void main() {
  setUpAll(() async {
    HttpOverrides.global = _NoNet();
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((req) async {
      http.Response j(Object o, [int code = 200]) => http.Response(jsonEncode(o), code,
          headers: {'content-type': 'application/json'}, request: req);
      final p = req.url.path;
      if (p.contains('/storage/v1/object/land-lead-photos/')) {
        _uploads.add(p.split('/land-lead-photos/').last);
        return j({'Key': 'land-lead-photos/${_uploads.last}'});
      }
      if (p.endsWith('/land_leads') && req.method == 'GET') {
        return j({'site_photo_urls': _existing, 'site_photo_url': _existing.isEmpty ? '' : _existing.first});
      }
      if (p.endsWith('/land_leads') && req.method == 'PATCH') {
        _savedPhotos = jsonDecode(req.body) as Map<String, dynamic>;
        return j([]);
      }
      return j([]);
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'x',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    Supabase.instance.client.auth.stopAutoRefresh();
  });

  group('shrinkPhoto', () {
    test('a small JPEG is kept exactly as it is (never squeezed twice)', () async {
      final small = _jpeg(320, 240, quality: 60);
      expect(isSmallJpeg(small, 250 * 1024), isTrue);
      expect(identical(await shrinkPhoto(small), small), isTrue);
    });

    test('a big photo comes back as a JPEG within 250 KB', () async {
      final big = _jpeg(2000, 1500, quality: 95);
      expect(big.length, greaterThan(250 * 1024));
      final out = await shrinkPhoto(big);
      expect(out.length, lessThanOrEqualTo(250 * 1024));
      expect(out.sublist(0, 2), [0xFF, 0xD8]);
    });
  });

  group('LandLeadService.addSitePhotos', () {
    setUp(() {
      _uploads.clear();
      _savedPhotos = null;
    });

    test('adds the visit photos to the lead under new names', () async {
      _existing = ['https://example.invalid/storage/v1/object/public/land-lead-photos/77.jpg'];
      final urls = await LandLeadService.addSitePhotos(
          '77', [_jpeg(64, 48), _jpeg(64, 48)]);
      expect(urls, hasLength(3));
      expect(urls.first, _existing.first);
      expect(_uploads, hasLength(2));
      // Unique names: never "77_2.jpg", which could overwrite a kept photo.
      for (final u in _uploads) {
        expect(u, matches(RegExp(r'^77_\d{13}_\d\.jpg$')));
      }
      expect(_savedPhotos!['site_photo_urls'], urls);
      expect(_savedPhotos!['site_photo_url'], urls.first);
    });

    test('stops at 4 photos per lead', () async {
      _existing = [for (var i = 1; i <= 3; i++) 'https://x/land-lead-photos/77_$i.jpg'];
      final urls = await LandLeadService.addSitePhotos(
          '77', [_jpeg(64, 48), _jpeg(64, 48), _jpeg(64, 48)]);
      expect(urls, hasLength(4));
      expect(_uploads, hasLength(1));
    });

    test('a full lead uploads nothing and saves nothing', () async {
      _existing = [for (var i = 1; i <= 4; i++) 'https://x/land-lead-photos/77_$i.jpg'];
      final urls = await LandLeadService.addSitePhotos('77', [_jpeg(64, 48)]);
      expect(urls, hasLength(4));
      expect(_uploads, isEmpty);
      expect(_savedPhotos, isNull);
    });
  });

  group('Site visit screen', () {
    Future<void> open(WidgetTester t, Widget dialog) async {
      t.view.physicalSize = const Size(420, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        home: Scaffold(body: Center(child: dialog)),
      ));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('offers an optional photo next to the visit', (t) async {
      await open(t, const SiteVisitDialog(leadId: '77', existingPhotos: 1));
      expect(find.text('Photos (optional)'), findsOneWidget);
      expect(find.byKey(const ValueKey('visit-add-photo')), findsOneWidget);
      expect(find.textContaining('room for 3 more'), findsOneWidget);
      expect(find.text('Site visit done'), findsOneWidget);
    });

    testWidgets('a lead with 4 photos says so instead of offering more',
        (t) async {
      await open(t, const SiteVisitDialog.management(leadId: '77', existingPhotos: 4));
      expect(find.byKey(const ValueKey('visit-add-photo')), findsNothing);
      expect(find.textContaining('already has 4 photos'), findsOneWidget);
    });

    testWidgets('view only: no photo row', (t) async {
      await open(t, const SiteVisitDialog(leadId: '77', readOnly: true));
      expect(find.text('Photos (optional)'), findsNothing);
    });
  });
}
