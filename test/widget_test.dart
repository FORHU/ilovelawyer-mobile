import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/landing/landing.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  Future<void> show(
    WidgetTester t,
    Market market, {
    required List<Uri> visits,
    ValueChanged<Market>? signIn,
    ValueChanged<IntakeDraft>? draft,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Landing(
          initialMarket: market,
          onNativeSignIn: signIn,
          onDraftChanged: draft,
          openClient: (u) async {
            visits.add(u);
            return true;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final market in [Market.uk, Market.kr]) {
    testWidgets(
      '${market.code} public home opens guide, guided welcome, and the tenant registration form',
      (t) async {
        final visits = <Uri>[];
        IntakeDraft? draft;
        await show(t, market, visits: visits, draft: (d) => draft = d);
        expect(
          find.textContaining(market == Market.kr ? '전세보증금' : 'Unsure about'),
          findsOneWidget,
        );
        await t.enterText(
          find.byKey(const Key('web-search')),
          market == Market.kr ? '보증금' : 'deposit',
        );
        expect(draft!.story, market == Market.kr ? '보증금' : 'deposit');
        await t.tap(find.byKey(const Key('web-search-submit')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('web-register')));
        await t.pumpAndSettle();
        expect(
          visits.single,
          Uri(
            path: '/signup',
            queryParameters: {'flow': 'start', 'market': market.code},
          ),
        );
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'home menu switches markets; PH registration opens the Welcome with its brief step, and sign-in retains PH',
    (t) async {
      final visits = <Uri>[];
      Market? signed;
      await show(t, Market.kr, visits: visits, signIn: (v) => signed = v);
      await t.tap(find.byKey(const Key('web-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('국가 변경').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.text('Philippines'));
      await t.pumpAndSettle();
      expect(find.text('ILOVELAWYER PHILIPPINES'), findsOneWidget);
      await t.tap(find.text('Sign in'));
      expect(signed, Market.ph);
      await t.tap(find.byKey(const Key('web-start')));
      await t.pumpAndSettle();
      // As on the web, PH starts at the Welcome; lawyer requests aren't open there yet.
      expect(find.text('Prepare your brief'), findsOneWidget);
      expect(find.text('Get a lawyer'), findsNothing);
      await t.tap(find.byKey(const Key('web-register')));
      await t.pumpAndSettle();
      expect(
        visits.single,
        Uri(
          path: '/signup',
          queryParameters: {'flow': 'start', 'market': 'PH'},
        ),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('View the checklist'));
      await t.pumpAndSettle();
      expect(
        find
            .text('What to prepare before speaking with a lawyer')
            .hitTestable(),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'How, questions and the PH footer resolve to the original sections and links',
    (t) async {
      final visits = <Uri>[];
      await show(t, Market.uk, visits: visits);
      await t.tap(find.byKey(const Key('web-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('How it works').hitTestable().first);
      await t.pumpAndSettle();
      expect(
        find.text('Stop guessing what it means.').hitTestable(),
        findsOneWidget,
      );
      final list = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      list.jumpTo(list.pixels + 850);
      await t.pumpAndSettle();
      expect(
        find.text('Stop guessing what it means.').hitTestable(),
        findsNothing,
      );
      await t.tap(find.byKey(const Key('web-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('FAQ').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('What can the AI do?').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await show(t, Market.ph, visits: visits);
      final contact = find.text('ilovelawyer@forhu.ai');
      await t.scrollUntilVisible(contact, 450);
      await Scrollable.ensureVisible(t.element(contact), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(contact);
      await t.pumpAndSettle();
      expect(visits.last.path, '/contact');
      expect(visits.last.hasAuthority, isFalse);
      await t.tap(find.text('Privacy'));
      await t.pumpAndSettle();
      expect(visits.last.hasAuthority, isFalse);
      expect(visits.last.path, '/privacy');
    },
  );
  testWidgets(
    'small viewport and large type retain hero actions without overflow',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await show(t, Market.uk, visits: []);
      t.view.physicalSize = const Size(320, 640);
      await t.pumpAndSettle();
      final start = find.byKey(const Key('web-start'));
      await Scrollable.ensureVisible(t.element(start), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(start);
      await t.pumpAndSettle();
      expect(find.text('Legal help, made simple'), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('web-register')), 180);
      expect(find.byKey(const Key('web-register')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
