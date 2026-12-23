import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';

// Only the isolated host-side fixture service supplies credentials. Keep the
// local bridge bound to host loopback; 10.0.2.2 reaches it from Android Emulator.
Future<Map<String, dynamic>> fixture(String tenant) async {
  final result = await http
      .get(Uri.http('10.0.2.2:48732', '/fixture/$tenant'))
      .timeout(const Duration(seconds: 15));
  if (result.statusCode != 200) {
    throw StateError('Local test fixture unavailable for $tenant.');
  }
  return jsonDecode(utf8.decode(result.bodyBytes)) as Map<String, dynamic>;
}

Future<void> visible(WidgetTester t, Finder item) async {
  final end = DateTime.now().add(const Duration(seconds: 35));
  while (item.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 120));
  }
  expect(item, findsWidgets);
  await t.pump(const Duration(milliseconds: 350));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const origin = String.fromEnvironment('MOBILE_API_ORIGIN');
  const markets = {
    'KR': 'South Korea',
    'UK': 'United Kingdom',
    'PH': 'Philippines',
  };
  for (final market in markets.entries) {
    testWidgets(
      '${market.key}: sign in, restore from secure storage, isolate cases and sign out',
      (t) async {
        expect(
          origin,
          'http://10.0.2.2:48731',
          reason: 'Use the disposable loopback API for this test.',
        );
        debugPrint('QA ${market.key}: loading isolated fixture');
        final record = await fixture(market.key);
        final other = await fixture(market.key == 'KR' ? 'UK' : 'KR');
        final vault = SecureSessionVault(origin);
        debugPrint('QA ${market.key}: clearing test vault');
        await vault.clear().timeout(const Duration(seconds: 20));
        final session = SessionController.production();
        await t.pumpWidget(ClientApp(session: session));
        debugPrint('QA ${market.key}: waiting for landing');
        // The welcome's Get started, whose sheet has "Log in".
        final signIn = find.byKey(const Key('welcome-get-started'));
        await visible(t, signIn);
        debugPrint('QA ${market.key}: opening credentials form');
        await t.tap(signIn.first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.byKey(const Key('get-started-login')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.text(market.value).last);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        debugPrint('QA ${market.key}: entering fixture account');
        await t.enterText(
          find.byType(TextFormField).first,
          record['email'] as String,
        );
        await t.enterText(
          find.byType(TextFormField).last,
          record['password'] as String,
        );
        final remember = find.byType(CheckboxListTile);
        await t.ensureVisible(remember);
        await t.tap(remember);
        await t.pump();
        final submit = find.byType(FilledButton).last;
        await t.ensureVisible(submit);
        await t.tap(submit);
        debugPrint('QA ${market.key}: submitted');
        // Signed in, Home shows the account's latest case inside the four tabs.
        await visible(t, find.byKey(const Key('client-tabs')));
        expect(session.tenantCode, market.key);
        await t.tap(find.byKey(const Key('tab-cases')));
        await visible(t, find.text(record['caseName'] as String));
        expect(
          find.text(market.key == 'KR' ? '내 사건' : 'Your cases'),
          findsOneWidget,
        );
        expect(find.text(other['caseName'] as String), findsNothing);
        await expectLater(
          session.request('GET', '/client/cases/${other['caseId']}'),
          throwsA(
            isA<ApiException>().having(
              (e) => e.statusCode,
              'status',
              anyOf(403, 404),
            ),
          ),
        );
        await t.pumpWidget(const SizedBox());
        await t.pump();
        session.dispose();
        debugPrint('QA ${market.key}: relaunching app session');
        final restored = SessionController.production();
        await t.pumpWidget(ClientApp(session: restored));
        await visible(t, find.text(record['caseName'] as String));
        expect(restored.tenantCode, market.key);
        debugPrint('QA ${market.key}: signing out');
        await t.tap(find.byTooltip(market.key == 'KR' ? '로그아웃' : 'Sign out'));
        await visible(t, find.byKey(const Key('welcome-get-started')));
        expect(restored.signedIn, false);
        expect(await vault.read(), isNull);
        await expectLater(
          restored.signIn(
            tenant: other['tenantCode'] as String,
            email: record['email'] as String,
            password: record['password'] as String,
            remember: false,
          ),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'WRONG_SITE'),
          ),
        );
        expect(restored.signedIn, false);
        debugPrint('QA ${market.key}: checked wrong market');
        await t.pumpWidget(const SizedBox());
        await t.pump();
        restored.dispose();
      },
    );
  }
}
