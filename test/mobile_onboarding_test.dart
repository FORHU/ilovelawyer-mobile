import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/onboarding/mobile_onboarding.dart';
import 'package:ilovelawyer_mobile/features/onboarding/region_detection.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';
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

  Widget onboarding(
    List<String> log, {
    Market? initial,
    Future<Market> Function()? detect,
  }) => MobileOnboarding(
    initialMarket: initial,
    detect: detect ?? () async => Market.uk,
    onMarket: (m) => log.add('market:${m.code}'),
    onSignIn: (m) => log.add('signin:${m.code}'),
    onCreateAccount: (m) => log.add('create:${m.code}'),
  );

  Future<void> tap(WidgetTester t, String key) async {
    // The last page scrolls; bring its buttons into view first.
    if (key == 'onboarding-create-account') {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  /// Opens the region field and picks [code] from its list.
  Future<void> pick(WidgetTester t, String code) async {
    await tap(t, 'onboarding-region-field');
    await tap(t, 'onboarding-region-$code');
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
    'the field starts on the region detected; the client\'s own pick and a remembered one win',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log, detect: () async => Market.ph)));
      await t.pumpAndSettle();
      expect(find.text('Philippines'), findsOneWidget);
      expect(find.text('English · Filipino'), findsOneWidget);
      // A remembered region is used as it is: nothing is detected.
      var asked = false;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        app(
          onboarding(
            log,
            initial: Market.kr,
            detect: () async {
              asked = true;
              return Market.ph;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(asked, isFalse);
      expect(find.text('대한민국 · Korea'), findsOneWidget);
      // A slow answer doesn't undo the client's pick.
      final slow = Completer<Market>();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(onboarding(log, detect: () => slow.future)));
      await t.pumpAndSettle();
      await pick(t, 'KR');
      slow.complete(Market.ph);
      await t.pumpAndSettle();
      expect(find.text('대한민국 · Korea'), findsOneWidget);
      expect(find.text('Philippines'), findsNothing);
    },
  );

  testWidgets(
    'the field opens the list; picking closes it, and back closes it before leaving',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log)));
      await t.pumpAndSettle();
      final field = find.byKey(const Key('onboarding-region-field'));
      expect(
        t.getSemantics(field),
        matchesSemantics(
          label:
              'Country or region, United Kingdom, English · England, Wales, Scotland, N. Ireland',
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
        ),
      );
      expect(find.byKey(const Key('onboarding-region-KR')), findsNothing);
      expect(
        find.text('You can switch regions when you sign in.'),
        findsOneWidget,
      );
      await tap(t, 'onboarding-region-field');
      expect(
        t.getSemantics(field),
        matchesSemantics(
          label:
              'Country or region, United Kingdom, English · England, Wales, Scotland, N. Ireland',
          isButton: true,
          hasExpandedState: true,
          isExpanded: true,
          hasTapAction: true,
        ),
      );
      // The list runs PH, UK, KR, the chosen one marked.
      final order = [
        for (final code in ['PH', 'UK', 'KR'])
          t.getTopLeft(find.byKey(Key('onboarding-region-$code'))).dy,
      ];
      expect(order, orderedEquals([...order]..sort()));
      expect(
        t.getSemantics(find.byKey(const Key('onboarding-region-UK'))),
        matchesSemantics(
          label:
              'United Kingdom, English · England, Wales, Scotland, N. Ireland',
          isButton: true,
          hasCheckedState: true,
          isChecked: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-region-KR')), findsNothing);
      expect(find.text('Where do you live?'), findsOneWidget);
      await pick(t, 'KR');
      expect(find.byKey(const Key('onboarding-region-PH')), findsNothing);
      expect(find.text('어디에 살고 계신가요?'), findsOneWidget);
      expect(find.text('국가 또는 지역'), findsOneWidget);
      expect(log, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'KR walks region, Intake, Case Map and Ready in Korean, then creates a KR account',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log)));
      await t.pumpAndSettle();
      expect(find.text('Where do you live?'), findsOneWidget);
      await pick(t, 'KR');
      expect(find.text('어디에 살고 계신가요?'), findsOneWidget);
      await tap(t, 'onboarding-continue');
      expect(find.text('사건 접수'), findsOneWidget);
      expect(find.textContaining('편하게 이야기하세요'), findsOneWidget);
      // Reduced motion holds the picture on the story written down.
      expect(find.textContaining('보증금을 돌려받지'), findsOneWidget);
      await tap(t, 'onboarding-next-1');
      expect(find.text('사건 지도'), findsOneWidget);
      expect(find.text('오늘의 브리핑 재생'), findsOneWidget);
      await tap(t, 'onboarding-next-2');
      expect(find.textContaining('공유하기 전까지 비공개'), findsOneWidget);
      await tap(t, 'onboarding-create-account');
      expect(log, ['market:KR', 'create:KR']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Skip goes to Ready, back steps one page at a time, and sign-in keeps the picked region',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log)));
      await t.pumpAndSettle();
      expect(find.text('United Kingdom'), findsOneWidget);
      await pick(t, 'PH');
      await tap(t, 'onboarding-continue');
      await tap(t, 'onboarding-skip-1');
      expect(find.textContaining('Your call.'), findsOneWidget);
      // The Philippines reads US spelling.
      expect(find.textContaining('We organize'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('CASE MAP'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('INTAKE'), findsOneWidget);
      expect(find.textContaining('my landlord'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Where do you live?'), findsOneWidget);
      await tap(t, 'onboarding-sign-in');
      expect(log, ['market:PH', 'signin:PH']);
    },
  );

  testWidgets(
    'a remembered region that arrives late is applied until the client picks one',
    (t) async {
      phone(t);
      still(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log)));
      await t.pumpAndSettle();
      expect(find.text('Where do you live?'), findsOneWidget);
      await t.pumpWidget(app(onboarding(log, initial: Market.kr)));
      await t.pumpAndSettle();
      expect(find.text('어디에 살고 계신가요?'), findsOneWidget);
      await pick(t, 'UK');
      await t.pumpWidget(app(onboarding(log, initial: Market.ph)));
      await t.pumpAndSettle();
      await tap(t, 'onboarding-sign-in');
      expect(log, ['market:UK', 'signin:UK']);
    },
  );

  for (final market in onboardingMarkets) {
    testWidgets(
      '${market.code}: a small phone with large type reaches every page without overflow',
      (t) async {
        phone(t, size: const Size(320, 568));
        still(t);
        t.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final log = <String>[];
        await t.pumpWidget(app(onboarding(log, initial: market)));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('onboarding-continue')).hitTestable(),
          findsOneWidget,
        );
        await tap(t, 'onboarding-continue');
        await tap(t, 'onboarding-next-1');
        await tap(t, 'onboarding-next-2');
        await tap(t, 'onboarding-create-account');
        expect(log.last, 'create:${market.code}');
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'with motion on, the pictures play through their scenes and stop when left',
    (t) async {
      phone(t);
      final log = <String>[];
      await t.pumpWidget(app(onboarding(log, initial: Market.uk)));
      await t.pump();
      await t.tap(find.byKey(const Key('onboarding-continue')));
      // The page scroll starts on the next frame and takes 380 ms.
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      // Listening first, then the words written down, then questions.
      expect(find.textContaining('Listening'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 4000));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Kestrel Lettings'), findsWidgets);
      await t.pump(const Duration(milliseconds: 3800));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('photos from moving-out day'), findsOneWidget);
      await t.tap(find.byKey(const Key('onboarding-next-1')));
      // The page scroll starts on the next frame and takes 380 ms.
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.text('Everything in your case · 47'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 3600));
      await t.pump(const Duration(milliseconds: 700));
      expect(find.text("Play today's briefing"), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  group('in the app', () {
    Future<SessionController> launch(WidgetTester t) async {
      // Wider than a phone: the sign-in and sign-up pages it opens are laid out in the test
      // font, whose square letters run wider than the app's own.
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
      'signed out, the app opens on the first run; sign-in opens in the picked region',
      (t) async {
        await launch(t);
        expect(find.byType(MobileOnboarding), findsOneWidget);
        await pick(t, 'PH');
        await tap(t, 'onboarding-sign-in');
        expect(find.byType(SessionSignInPage), findsOneWidget);
        expect(opened(t, SessionSignInPage).toString(), '/signin?market=PH');
        expect(nativePreferences.market, 'PH');
        // Back returns to the first run, still on the Philippines.
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(MobileOnboarding), findsOneWidget);
        await tap(t, 'onboarding-sign-in');
        expect(opened(t, SessionSignInPage).queryParameters['market'], 'PH');
      },
    );

    testWidgets(
      'Create my account opens sign-up in the picked region, going on to the first case',
      (t) async {
        await launch(t);
        await pick(t, 'UK');
        await tap(t, 'onboarding-continue');
        await tap(t, 'onboarding-skip-1');
        await tap(t, 'onboarding-create-account');
        final uri = opened(t, AccountFlowPage);
        expect(uri.path, '/signup');
        expect(uri.queryParameters, {
          'flow': 'start',
          'market': 'UK',
          'next': '/cases/new',
        });
        expect(nativePreferences.market, 'UK');
      },
    );
  });
}
