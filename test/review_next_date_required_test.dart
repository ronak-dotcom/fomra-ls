import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/screens/land_lead/property_review_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)
        ..connectionTimeout = const Duration(milliseconds: 1);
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
  });

  testWidgets('a review can only be saved with a next review date',
      (t) async {
    t.view.physicalSize = const Size(900, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showPropertyReviewDialog(context, '20'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump(const Duration(milliseconds: 400));

    FilledButton save() => t.widget<FilledButton>(
        find.byKey(const ValueKey('review-save')));
    expect(find.text('Next Review Date *'), findsOneWidget);
    expect(save().onPressed, isNull);

    await t.tap(find.text('1 week'));
    await t.pump();
    expect(save().onPressed, isNotNull);

    // The note is picked from the standard list; "Other" opens a box.
    expect(find.text('Pick a review note'), findsOneWidget);
    expect(find.text('Your note'), findsNothing);
    await t.tap(find.byKey(const ValueKey('review-note-choice')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Waiting for land owner meeting').last, findsOneWidget);
    await t.tap(find.text('Other — type a note').last);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Your note'), findsOneWidget);

    // Let the history load (it fails offline) and its retries finish.
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(seconds: 10));
    }
  });
}
