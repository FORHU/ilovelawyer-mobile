import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/session/onboarding_privacy_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class Client extends Fake implements SessionController {
  Client(
    this.tenantCode, {
    this.consents = const [],
    this.consentsFail = false,
  });
  @override
  final String tenantCode;
  final List<Map<String, Object?>> consents;
  bool consentsFail;
  final calls = <(String, String, Object?)>[];
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add((method, path, body));
    if (path == '/consents' && method == 'GET') {
      if (consentsFail) throw const ApiException(0, 'offline');
      return consents;
    }
    if (path == '/client/kr-ai-transfer-notice') {
      return {'version': 'v1', 'ko': '안내', 'en': 'Notice'};
    }
    return consents;
  }
}

void main() {
  late List<String> went;
  setUp(() => went = []);

  Future<void> pump(
    WidgetTester tester,
    Client client, {
    List<Object?> open = const [],
    List<Object?> closed = const [],
    bool listFails = false,
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(brightness: brightness),
        home: OnboardingPrivacyPage(
          key: UniqueKey(),
          session: client,
          listCases: ({bool archived = false}) async {
            if (listFails) throw const ApiException(0, 'offline');
            return archived ? closed : open;
          },
          next: '/cases',
          go: went.add,
          onPrivacy: () {},
        ),
      ),
    );
    // The checking spinner never settles while go() is a stub: pump until the answers are in.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('a client with a case, open or archived, goes on to next', (
    tester,
  ) async {
    await pump(tester, Client('UK'), open: ['case']);
    expect(went, ['/cases']);
    went.clear();
    await pump(tester, Client('UK'), closed: ['old case']);
    expect(went, ['/cases']);
  });

  testWidgets('a sign-in whose cases can’t be checked lands as usual', (
    tester,
  ) async {
    await pump(tester, Client('PH'), listFails: true);
    expect(went, ['/cases']);
  });

  testWidgets(
    'a new UK client agrees on step 2 of 2 (first_login), then makes a first case',
    (tester) async {
      final client = Client('UK');
      await pump(tester, client);
      expect(went, isEmpty);
      expect(find.text('Before you start'), findsOneWidget);
      expect(
        find.text('Protected under UK data protection law (UK GDPR).'),
        findsOneWidget,
      );
      final continueButton = find.byKey(const ValueKey('privacy-continue'));
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

      await tester.ensureVisible(find.byKey(const ValueKey('privacy-agree')));
      await tester.tap(find.byKey(const ValueKey('privacy-agree')));
      await tester.pump();
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      final (method, path, body) = client.calls.last;
      expect((method, path), ('PUT', '/consents/SENSITIVE_INFO'));
      expect(body, {'granted': true, 'source': 'first_login'});
      expect(went, ['/cases/new']);
    },
  );

  testWidgets('"Not now" goes to the form and saves nothing', (tester) async {
    final client = Client('PH');
    await pump(tester, client);
    final notNow = find.byKey(const ValueKey('privacy-not-now'));
    await tester.ensureVisible(notNow);
    await tester.tap(notNow);
    await tester.pumpAndSettle();
    expect(went, ['/cases/new?mode=form']);
    expect(client.calls.where((c) => c.$1 == 'PUT'), isEmpty);
  });

  testWidgets('a client who already agreed goes straight to a first case', (
    tester,
  ) async {
    await pump(
      tester,
      Client(
        'UK',
        consents: [
          {'purpose': 'SENSITIVE_INFO', 'status': 'granted'},
        ],
      ),
    );
    expect(went, ['/cases/new']);
  });

  testWidgets('an unreadable earlier answer says so, with Try again', (
    tester,
  ) async {
    final client = Client('UK', consentsFail: true);
    await pump(tester, client);
    // The shared red error box: what failed, then what to check.
    expect(find.text('We couldn’t load this step.'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    client.consentsFail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Before you start'), findsOneWidget);
  });

  testWidgets('a new KR client sees the AI choices, then makes a first case', (
    tester,
  ) async {
    final client = Client(
      'KR',
      consents: [
        {'purpose': 'SENSITIVE_INFO', 'status': 'withdrawn'},
        {'purpose': 'OVERSEAS_TRANSFER_AI', 'status': 'withdrawn'},
      ],
    );
    await pump(tester, client);
    expect(find.text('Consent for AI features'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('consent-continue')));
    await tester.pumpAndSettle();
    expect(went, ['/cases/new']);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'the Talk & Snap look: ticked promises with the law, gold Continue, next-step line '
      '(${brightness.name})',
      (tester) async {
        await pump(tester, Client('PH'), brightness: brightness);
        final law =
            'Protected under the Philippine Data Privacy Act of 2012 (RA 10173).';
        expect(find.text(law), findsOneWidget);
        // Four green ticks for the promises; the law sits in its own line under them.
        expect(find.byIcon(Icons.check), findsNWidgets(4));
        expect(find.byKey(const ValueKey('privacy-law')), findsOneWidget);
        expect(find.byKey(const ValueKey('privacy-next-hint')), findsOneWidget);
        final context = tester.element(find.text('Before you start'));
        await tester.ensureVisible(find.byKey(const ValueKey('privacy-agree')));
        await tester.tap(find.byKey(const ValueKey('privacy-agree')));
        await tester.pump();
        final button = find.byKey(const ValueKey('privacy-continue'));
        final style = Theme.of(context).filledButtonTheme.style!;
        final enabled = tester.widget<FilledButton>(button).onPressed != null;
        expect(enabled, isTrue);
        // No colour override on the button: it takes the theme's gold.
        expect(
          tester.widget<FilledButton>(button).style?.backgroundColor,
          isNull,
        );
        expect(style.backgroundColor?.resolve({}), Brand.of(context).accent);
      },
    );
  }
}
