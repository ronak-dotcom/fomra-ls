import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/screens/auth/set_password_screen.dart';
import 'package:fomra_ls/services/auth_link.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..connectionTimeout = const Duration(milliseconds: 1);
}

void main() {
  test('reads a token-hash link, in the query or after a hash route', () {
    final a = AuthLink.setPasswordTokenIn(Uri.parse(
        'https://land.fomrahousing.in/set-password?token_hash=abc&type=recovery'));
    expect(a?.tokenHash, 'abc');
    expect(a?.type, 'recovery');
    final b = AuthLink.setPasswordTokenIn(Uri.parse(
        'https://land.fomrahousing.in/#/set-password?token_hash=xyz&type=invite'));
    expect(b?.tokenHash, 'xyz');
    expect(b?.type, 'invite');
    expect(
        AuthLink.setPasswordTokenIn(
            Uri.parse('https://land.fomrahousing.in/#/home')),
        isNull);
  });

  test('a token-hash link counts as an auth link', () {
    final before = AuthLink.initialUri;
    addTearDown(() => AuthLink.initialUri = before);
    AuthLink.initialUri = Uri.parse(
        'https://land.fomrahousing.in/set-password?token_hash=abc&type=invite');
    expect(AuthLink.isAuthCallback, isTrue);
  });

  group('the page', () {
    setUpAll(() async {
      HttpOverrides.global = _NoNet();
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
          url: 'https://example.invalid',
          publishableKey: 'x',
          authOptions: const FlutterAuthClientOptions(detectSessionInUri: false));
      Supabase.instance.client.auth.stopAutoRefresh();
    });

    testWidgets('opening it uses nothing up: the form shows at once, and the '
        'token is only tried on "Set password"', (t) async {
      final before = AuthLink.initialUri;
      addTearDown(() => AuthLink.initialUri = before);
      AuthLink.initialUri = Uri.parse(
          'https://land.fomrahousing.in/set-password?token_hash=abc&type=invite');
      t.view.physicalSize = const Size(800, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      // The test font is wider than Inter; shrink it so the button fits.
      await t.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(0.7)),
          child: child!,
        ),
        home: const SetPasswordScreen(),
      ));
      await t.pump();
      expect(find.text('Set your password'), findsOneWidget);
      expect(find.textContaining('Verifying'), findsNothing);

      await t.enterText(find.byType(TextFormField).at(0), 'Fomra2026');
      await t.enterText(find.byType(TextFormField).at(1), 'Fomra2026');
      await t.tap(find.text('Set password & continue'));
      // No server here, so the token is refused: the page says so.
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump();
        if (find.textContaining('already been used').evaluate().isNotEmpty) break;
      }
      expect(find.textContaining('already been used or has expired'),
          findsOneWidget);
    });
  });
}
