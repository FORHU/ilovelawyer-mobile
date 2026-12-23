import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/onboarding/get_started_sheet.dart';
import 'package:ilovelawyer_mobile/features/onboarding/kr_terms_page.dart';
import 'package:ilovelawyer_mobile/features/onboarding/region_detection.dart';
import 'package:ilovelawyer_mobile/features/onboarding/welcome_page.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';
import 'package:ilovelawyer_mobile/features/session/signup_controller.dart';
import 'package:ilovelawyer_mobile/features/settings/native_preferences.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:ilovelawyer_mobile/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Vault implements SessionVault {
  @override
  Future<SavedSession?> read() async => null;
  @override
  Future<void> write(SavedSession s) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nativePreferences.market = null;
  });

  void phone(WidgetTester t, {Size size = const Size(390, 844)}) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  void still(WidgetTester t) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  Widget app(Widget home) => MaterialApp(
    theme: brandTheme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  /// Actions that log what they were asked to do; [create] answers the sign-up.
  GetStartedActions actions(
    List<String> log, {
    Future<void> Function()? create,
    bool termsAgreed = true,
    bool krAgreed = true,
  }) => GetStartedActions(
    onGoogle: (m) => log.add('google:${m.code}'),
    onLogIn: (m) => log.add('login:${m.code}'),
    readTerms: (m) async {
      log.add('terms-read:${m.code}');
      return termsAgreed;
    },
    agreeKr: (m) async {
      log.add('kr-agree');
      return krAgreed;
    },
    createAccount:
        (m, {required name, required email, required password}) async {
          log.add('create:${m.code}:$name:$email');
          await (create ?? () async {})();
        },
    onCreated: (m, email) => log.add('created:${m.code}:$email'),
    onTerms: (m) => log.add('terms:${m.code}'),
    onPrivacy: (m) => log.add('privacy:${m.code}'),
  );

  Widget welcome(
    List<String> log, {
    Market? initial,
    Future<Market> Function()? detect,
    GetStartedActions? with_,
  }) => WelcomePage(
    initialMarket: initial,
    detect: detect ?? () async => Market.uk,
    onMarket: (m) => log.add('market:${m.code}'),
    actions: with_ ?? actions(log),
  );

  Future<void> tap(WidgetTester t, String key) async {
    final found = find.byKey(Key(key));
    await t.ensureVisible(found);
    await t.pumpAndSettle();
    await t.tap(found);
    await t.pumpAndSettle();
  }

  Future<void> pick(WidgetTester t, String code) async {
    await tap(t, 'welcome-region');
    await tap(t, 'welcome-region-$code');
  }

  String regionCode(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('welcome-region-code'))).data!;

  String accountMessage(WidgetTester t) => t
      .widget<Text>(
        find.descendant(
          of: find.byKey(const Key('signup-error')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  String accountFailureFor(ApiException e, {bool kr = false}) =>
      accountFailure(e, kr: kr, stage: AccountStage.signup);

  Future<void> fillSignUp(WidgetTester t) async {
    await t.enterText(find.byKey(const Key('signup-name')), 'Ana Cruz');
    await t.enterText(find.byKey(const Key('signup-email')), 'Ana@Example.com');
    await t.enterText(
      find.descendant(
        of: find.byKey(const Key('signup-password')),
        matching: find.byType(TextField),
      ),
      'Str0ng!Passw0rd',
    );
    await t.pump();
  }

  group('where the phone is', () {
    test('the mobile network decides first; another country means UK', () {
      expect(
        marketFromSignals(network: 'kr', timeZone: 'Asia/Manila'),
        Market.kr,
      );
      expect(marketFromSignals(network: 'ph'), Market.ph);
      expect(marketFromSignals(network: 'gb'), Market.uk);
      expect(
        marketFromSignals(
          network: 'us',
          timeZone: 'Asia/Seoul',
          locale: const Locale('ko', 'KR'),
        ),
        Market.uk,
      );
    });
    test('without a network, the time zone decides', () {
      expect(marketFromSignals(timeZone: 'Asia/Seoul'), Market.kr);
      expect(
        marketFromSignals(network: '', timeZone: 'Asia/Manila'),
        Market.ph,
      );
      expect(marketFromSignals(timeZone: 'Europe/London'), Market.uk);
      expect(
        marketFromSignals(
          timeZone: 'America/New_York',
          locale: const Locale('en', 'PH'),
        ),
        Market.uk,
      );
    });
    test(
      'a clock zone says nothing; then the region setting decides, else UK',
      () {
        expect(
          marketFromSignals(timeZone: 'UTC', locale: const Locale('fil', 'PH')),
          Market.ph,
        );
        expect(
          marketFromSignals(
            timeZone: 'Etc/GMT+9',
            locale: const Locale('ko', 'KR'),
          ),
          Market.kr,
        );
        expect(marketFromSignals(locale: const Locale('en', 'GB')), Market.uk);
        expect(marketFromSignals(locale: const Locale('en', 'US')), Market.uk);
        expect(marketFromSignals(locale: const Locale('ko')), Market.uk);
        expect(marketFromSignals(), Market.uk);
      },
    );
    test('where the phone can\'t say, its region setting decides', () async {
      expect(await detectMarket(locale: const Locale('en', 'PH')), Market.ph);
      expect(await detectMarket(locale: const Locale('de', 'DE')), Market.uk);
    });
  });

  testWidgets(
    'the chip starts on the region detected; the client\'s pick wins',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(welcome(log, detect: () async => Market.ph)));
      await t.pumpAndSettle();
      expect(regionCode(t), 'PH');
      await pick(t, 'KR');
      expect(regionCode(t), 'KR');
      expect(log, ['market:KR']);
      // Korean for KR.
      expect(find.text('시작하기'), findsOneWidget);

      // A guess that arrives after the pick doesn't override it.
      final slow = Completer<Market>();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(welcome(log, detect: () => slow.future)));
      await pick(t, 'UK');
      slow.complete(Market.kr);
      await t.pumpAndSettle();
      expect(regionCode(t), 'UK');

      // A remembered region is used as is.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(welcome(log, initial: Market.ph)));
      await t.pumpAndSettle();
      expect(regionCode(t), 'PH');
    },
  );

  testWidgets('the loop plays three scenes; reduced motion keeps the first', (
    t,
  ) async {
    phone(t);
    final log = <String>[];
    await t.pumpWidget(app(welcome(log, initial: Market.uk)));
    await t.pump();
    expect(find.byKey(const Key('welcome-caption-0')), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('welcome-caption-1')), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('welcome-caption-2')), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    still(t);
    await t.pumpWidget(app(welcome(log, initial: Market.uk)));
    await t.pump(const Duration(seconds: 13));
    expect(find.byKey(const Key('welcome-caption-0')), findsOneWidget);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'Get started opens the sheet; × closes it; Log in and Google leave it',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(welcome(log, initial: Market.ph)));
      await tap(t, 'welcome-get-started');
      expect(find.byKey(const Key('get-started-sheet')), findsOneWidget);
      expect(find.byKey(const Key('get-started-promises')), findsOneWidget);
      expect(find.byKey(const Key('get-started-terms')), findsOneWidget);
      await tap(t, 'brand-sheet-close');
      expect(find.byKey(const Key('get-started-sheet')), findsNothing);

      await tap(t, 'welcome-get-started');
      await tap(t, 'get-started-login');
      expect(find.byKey(const Key('get-started-sheet')), findsNothing);
      await tap(t, 'welcome-get-started');
      await tap(t, 'get-started-google');
      await tap(t, 'welcome-get-started');
      await tap(t, 'get-started-learn-more');
      expect(log, [
        'market:PH',
        'market:PH',
        'login:PH',
        'market:PH',
        'google:PH',
        'market:PH',
        'privacy:PH',
      ]);
    },
  );

  testWidgets(
    'sign-up in the sheet: the Terms read to the end and the 18+ box, then the code',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(welcome(log, initial: Market.uk)));
      await tap(t, 'welcome-get-started');
      await tap(t, 'get-started-create');
      expect(find.byKey(const Key('signup-sheet-form')), findsOneWidget);
      expect(find.byKey(const Key('brand-sheet-back')), findsOneWidget);
      await fillSignUp(t);

      await tap(t, 'signup-submit');
      expect(
        find.text('You must agree to the Terms of Service.'),
        findsOneWidget,
      );
      // The box opens the Terms; agreeing at their end ticks it.
      await tap(t, 'signup-terms');
      expect(log, contains('terms-read:UK'));
      await tap(t, 'signup-submit');
      expect(
        find.text('Confirm that you are 18 or older to create an account.'),
        findsOneWidget,
      );
      expect(log.where((e) => e.startsWith('create')), isEmpty);
      await tap(t, 'signup-adult');
      await tap(t, 'signup-submit');
      expect(log, contains('create:UK:Ana Cruz:ana@example.com'));
      expect(log.last, 'created:UK:ana@example.com');
      expect(find.byKey(const Key('get-started-sheet')), findsNothing);
      expect(find.byKey(const Key('signup-sheet-form')), findsNothing);
    },
  );

  testWidgets('sign-up refusals read as on the sign-up page', (t) async {
    phone(t);
    still(t);
    final log = <String>[];
    var refusal = const ApiException(409, 'Conflict');
    await t.pumpWidget(
      app(
        welcome(
          log,
          initial: Market.uk,
          with_: actions(log, create: () async => throw refusal),
        ),
      ),
    );
    await tap(t, 'welcome-get-started');
    await tap(t, 'get-started-create');
    await fillSignUp(t);
    await tap(t, 'signup-terms');
    await tap(t, 'signup-adult');

    Future<String> refuse(ApiException e) async {
      refusal = e;
      await tap(t, 'signup-submit');
      expect(find.byKey(const Key('signup-error')), findsOneWidget);
      return accountMessage(t);
    }

    final conflict = await refuse(const ApiException(409, 'Conflict'));
    expect(conflict, accountFailureFor(const ApiException(409, 'Conflict')));
    final wrongSite = await refuse(
      const ApiException(403, 'Forbidden', details: {'code': 'WRONG_SITE'}),
    );
    expect(
      wrongSite,
      accountFailureFor(
        const ApiException(403, 'Forbidden', details: {'code': 'WRONG_SITE'}),
      ),
    );
    final adult = await refuse(
      const ApiException(
        428,
        'Precondition',
        details: {'code': 'AGE_CONFIRMATION_REQUIRED'},
      ),
    );
    expect(adult, isNot(conflict));
    // Still on the form, nothing created.
    expect(find.byKey(const Key('signup-sheet-form')), findsOneWidget);
    expect(log.where((e) => e.startsWith('created')), isEmpty);
  });

  testWidgets('KR asks on its agreement page instead of the two boxes', (
    t,
  ) async {
    phone(t);
    still(t);
    final log = <String>[];
    await t.pumpWidget(
      app(
        welcome(log, initial: Market.kr, with_: actions(log, krAgreed: false)),
      ),
    );
    await tap(t, 'welcome-get-started');
    await tap(t, 'get-started-create');
    expect(find.byKey(const Key('signup-terms')), findsNothing);
    expect(find.byKey(const Key('signup-adult')), findsNothing);
    await fillSignUp(t);
    await tap(t, 'signup-kr-terms');
    expect(log, contains('kr-agree'));
    await tap(t, 'signup-submit');
    expect(find.text('필수 약관에 모두 동의해 주세요.'), findsOneWidget);
    expect(log.where((e) => e.startsWith('create')), isEmpty);
  });

  testWidgets(
    'KR agreement page: the Terms tick only once read; all three to go on',
    (t) async {
      phone(t);
      final opened = <String>[];
      var agreeAtEnd = false;
      bool? result;
      await t.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => KrTermsPage(
                      readTerms: () async {
                        opened.add('terms');
                        return agreeAtEnd;
                      },
                      readPrivacy: () async => opened.add('privacy'),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      FilledButton agree() =>
          t.widget<FilledButton>(find.byKey(const Key('kr-terms-agree')));
      expect(agree().onPressed, isNull);

      // Agree to all opens the Terms first; leaving them unread ticks nothing.
      await tap(t, 'kr-terms-all');
      expect(opened, ['terms']);
      expect(agree().onPressed, isNull);

      agreeAtEnd = true;
      await tap(t, 'kr-terms-tos');
      await tap(t, 'kr-terms-privacy');
      expect(agree().onPressed, isNull);
      await tap(t, 'kr-terms-adult');
      expect(agree().onPressed, isNotNull);
      await tap(t, 'kr-terms-agree');
      expect(result, isTrue);
    },
  );

  group('in the app', () {
    Future<SessionController> launch(WidgetTester t) async {
      phone(t, size: const Size(600, 1000));
      still(t);
      final session = SessionController(
        api: ApiClient(
          origin: 'https://api.example.test',
          transport: MockClient((_) async => http.Response('{}', 404)),
        ),
        vault: _Vault(),
      );
      addTearDown(session.dispose);
      await t.pumpWidget(ClientApp(session: session));
      await t.pumpAndSettle();
      return session;
    }

    /// The address a page was opened at (a push doesn't change the router's own).
    Uri opened(WidgetTester t, Type page) =>
        GoRouterState.of(t.element(find.byType(page))).uri;

    testWidgets(
      'signed out, the app opens on the welcome; Log in opens in the picked region',
      (t) async {
        await launch(t);
        expect(find.byType(WelcomePage), findsOneWidget);
        await pick(t, 'PH');
        await tap(t, 'welcome-get-started');
        await tap(t, 'get-started-login');
        expect(find.byType(SessionSignInPage), findsOneWidget);
        expect(opened(t, SessionSignInPage).toString(), '/signin?market=PH');
        expect(nativePreferences.market, 'PH');
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(WelcomePage), findsOneWidget);
        expect(regionCode(t), 'PH');
      },
    );

    testWidgets(
      'Google opens sign-up\'s account chooser, going on to the first case',
      (t) async {
        await launch(t);
        await pick(t, 'UK');
        await tap(t, 'welcome-get-started');
        await t.tap(find.byKey(const Key('get-started-google')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        final uri = opened(t, AccountFlowPage);
        expect(uri.path, '/signup');
        expect(uri.queryParameters, {
          'flow': 'start',
          'google': '1',
          'market': 'UK',
          'next': '/cases/new',
        });
      },
    );
  });
}
