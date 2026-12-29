import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/intake_overview.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  tearDown(() {
    ApiClient.appLanguage = (tenant) => tenant == 'KR' ? 'ko' : 'en';
  });

  test('every call says which language the app is in', () async {
    final sent = <String?>[];
    final client = ApiClient(
      origin: 'https://api.example.com',
      transport: MockClient((request) async {
        sent.add(request.headers['X-App-Language']);
        return http.Response('{}', 200);
      }),
    );
    await client.send('GET', '/client/cases', tenant: 'UK', accessToken: 't');
    await client.send('GET', '/client/cases', tenant: 'KR', accessToken: 't');
    ApiClient.appLanguage = (tenant) => 'en';
    await client.send('GET', '/client/cases', tenant: 'KR', accessToken: 't');
    expect(sent, ['en', 'ko', 'en']);
  });

  Widget overview(
    CaseRepository repo,
    Locale locale, {
    VoidCallback? onTranslated,
  }) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ListView(
        children: [
          IntakeOverview(
            repo: repo,
            caseId: 'c1',
            tenant: 'KR',
            pollEvery: const Duration(milliseconds: 50),
            onOpenChat: () {},
            onOpenDocument: (_, _) {},
            onTranslated: onTranslated,
          ),
        ],
      ),
    ),
  );

  testWidgets(
    'says the Overview is being translated and reads it again until it is',
    (tester) async {
      var reads = 0, translated = 0;
      final repo = CaseRepository((method, path, {body}) async {
        reads++;
        return {
          'status': 'READY',
          'summary': 'Deposit kept',
          if (reads < 3) 'translation': 'PENDING',
        };
      });
      await tester.pumpWidget(
        overview(repo, const Locale('en'), onTranslated: () => translated++),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Translating your overview…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('intake-translation')), findsNothing);
      expect(translated, 1);
    },
  );

  testWidgets('reads the Overview again after a language switch', (
    tester,
  ) async {
    final calls = <String>[];
    final repo = CaseRepository((method, path, {body}) async {
      calls.add('$method $path');
      return {'status': 'READY', 'summary': 'Deposit kept'};
    });
    await tester.pumpWidget(overview(repo, const Locale('ko')));
    await tester.pumpAndSettle();
    expect(calls.length, 1);
    await tester.pumpWidget(overview(repo, const Locale('en')));
    await tester.pumpAndSettle();
    expect(calls, [
      'GET /client/cases/c1/intake',
      'GET /client/cases/c1/intake',
    ]);
  });
}
