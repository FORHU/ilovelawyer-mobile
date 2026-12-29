import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/core/app_socket.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/client_shell.dart';
import 'package:ilovelawyer_mobile/features/home/home_page.dart';
import 'package:ilovelawyer_mobile/features/notices/answer_alerts.dart';
import 'package:ilovelawyer_mobile/features/notices/offline_bar.dart';
import 'package:ilovelawyer_mobile/features/settings/account_page.dart';

// Phase 2 of the Talk & Snap mobile redesign: four tabs, the new-case button, Home, Account,
// the answer-ready card and the offline bar.
void main() {
  /// A router with the shell's tabs, so tapping one can be followed.
  Future<GoRouter> pumpRoutes(
    WidgetTester t,
    Map<String, WidgetBuilder> pages, {
    String start = '/home',
    Brightness brightness = Brightness.light,
  }) async {
    final router = GoRouter(
      initialLocation: start,
      routes: [
        for (final e in pages.entries)
          GoRoute(path: e.key, builder: (c, _) => e.value(c)),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      MaterialApp.router(
        theme: brandTheme(brightness: brightness),
        routerConfig: router,
      ),
    );
    await t.pumpAndSettle();
    return router;
  }

  Map<String, WidgetBuilder> shellPages(String tenant) => {
    for (final tab in ClientTab.values)
      tab.path: (_) => ClientShell(
        tenant: tenant,
        current: tab,
        body: Center(child: Text('page:${tab.name}')),
      ),
    '/cases/new': (_) => const Scaffold(body: Text('New case page')),
  };

  group('tabs', () {
    for (final tenant in ['UK', 'PH', 'KR']) {
      testWidgets('$tenant: Home · Cases · Find a lawyer · Account', (t) async {
        await pumpRoutes(t, shellPages(tenant));
        final labels = t
            .widgetList<NavigationDestination>(
              find.byType(NavigationDestination),
            )
            .map((d) => d.label)
            .toList();
        expect(labels, ['Home', 'Cases', 'Find a lawyer', 'Account']);
      });
    }

    testWidgets('a tab goes to its page and moves the gold dot', (t) async {
      final router = await pumpRoutes(t, shellPages('UK'));
      double dotX() => t.getCenter(find.byKey(const Key('client-tab-dot'))).dx;
      final homeDot = dotX();
      await t.tap(find.text('Account'));
      await t.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      expect(find.text('page:account'), findsOneWidget);
      expect(dotX(), greaterThan(homeDot));
      final bar = t.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, ClientTab.account.index);
    });

    testWidgets('a screen under the tabs that is none of them has no dot', (
      t,
    ) async {
      await pumpRoutes(t, {
        '/home': (_) => const ClientShell(
          tenant: 'UK',
          current: null,
          body: Text('elsewhere'),
        ),
      });
      expect(find.byKey(const Key('client-tab-dot')), findsNothing);
    });

    testWidgets('the new-case button shows on Home and Cases only', (t) async {
      final router = await pumpRoutes(t, shellPages('UK'));
      for (final tab in ClientTab.values) {
        router.go(tab.path);
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('new-case-button')),
          tab == ClientTab.home || tab == ClientTab.cases
              ? findsOneWidget
              : findsNothing,
          reason: tab.name,
        );
      }
      router.go('/home');
      await t.pumpAndSettle();
      final size = t.getSize(find.byKey(const Key('new-case-button')));
      expect(size, const Size.square(54));
      await t.tap(find.byKey(const Key('new-case-button')));
      await t.pumpAndSettle();
      expect(find.text('New case page'), findsOneWidget);
    });

    testWidgets('fits a 360dp phone in dark mode with Korean labels', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: brandTheme(brightness: Brightness.dark),
          locale: const Locale('ko'),
          supportedLocales: const [Locale('en'), Locale('ko')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const ClientShell(
            tenant: 'KR',
            current: ClientTab.cases,
            body: SizedBox(),
          ),
        ),
      );
      expect(t.takeException(), isNull);
    });
  });

  group('home', () {
    ClientCase item(String id, String? updated) =>
        ClientCase.from({'id': id, 'title': 'Case $id', 'updatedAt': updated});

    test('shows the case changed most recently', () {
      expect(homeCase(const []), isNull);
      final picked = homeCase([
        item('old', '2026-11-01T00:00:00Z'),
        item('none', null),
        item('new', '2026-12-20T00:00:00Z'),
      ]);
      expect(picked?.id, 'new');
    });

    testWidgets('with a case: its graph inside the tabs', (t) async {
      String? told;
      final repo = CaseRepository(
        (method, path, {body}) async => [
          {'id': 'a', 'title': 'Deposit', 'updatedAt': '2026-12-01T00:00:00Z'},
          {'id': 'b', 'title': 'Wages', 'updatedAt': '2026-12-21T00:00:00Z'},
        ],
      );
      await pumpRoutes(t, {
        '/home': (_) => HomePage(
          repo: repo,
          tenant: 'UK',
          onHomeCase: (id) => told = id,
          graph: (c, _) => Scaffold(body: Text('graph:${c.title}')),
        ),
      });
      expect(find.text('graph:Wages'), findsOneWidget);
      expect(told, 'b');
      expect(find.byKey(const Key('client-tabs')), findsOneWidget);
      expect(find.byKey(const Key('new-case-button')), findsOneWidget);
    });

    testWidgets('with no case: Tell us what happened opens New case', (
      t,
    ) async {
      final repo = CaseRepository((method, path, {body}) async => []);
      await pumpRoutes(t, {
        '/home': (_) => HomePage(
          repo: repo,
          tenant: 'UK',
          graph: (c, _) => const Text('graph'),
        ),
        '/cases/new': (_) => const Scaffold(body: Text('New case page')),
      });
      expect(find.byKey(const Key('home-empty')), findsOneWidget);
      await t.tap(find.text('Tell us what happened'));
      await t.pumpAndSettle();
      expect(find.text('New case page'), findsOneWidget);
    });

    testWidgets('a failed load offers Try again', (t) async {
      var calls = 0;
      final repo = CaseRepository((method, path, {body}) async {
        if (++calls == 1) throw 'offline';
        return [];
      });
      await pumpRoutes(t, {
        '/home': (_) => HomePage(
          repo: repo,
          tenant: 'UK',
          graph: (c, _) => const Text('graph'),
        ),
      });
      expect(find.byKey(const Key('load-error')), findsOneWidget);
      await t.tap(find.byKey(const Key('load-retry')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('home-empty')), findsOneWidget);
    });
  });

  group('answer-ready card', () {
    testWidgets('shows for a closed Interview, Open clears the dot', (t) async {
      var openCase = '';
      final events = StreamController<LiveEvent>();
      addTearDown(events.close);
      final alerts = AnswerAlerts(
        isOpen: (id) => id == openCase,
        titleOf: (id) async => 'Deposit dispute',
      );
      addTearDown(alerts.dispose);
      alerts.listen(events.stream);
      String? opened;
      await t.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: AnswerAlertsScope(
            alerts: alerts,
            child: Scaffold(body: AnswerReadyCard(open: (id) => opened = id)),
          ),
        ),
      );
      // An answer for the case on screen shows nothing.
      openCase = 'uk1';
      events.add((name: 'chat:done', data: {'caseId': 'uk1'}));
      await t.pump();
      expect(find.byKey(const Key('answer-ready-card')), findsNothing);
      expect(alerts.unread('uk1'), isFalse);

      openCase = '';
      events.add((name: 'chat:done', data: {'caseId': 'uk1'}));
      await t.pump();
      await t.pump();
      expect(find.text('Your answer is ready'), findsOneWidget);
      expect(find.text('Deposit dispute'), findsOneWidget);
      expect(alerts.unread('uk1'), isTrue);

      await t.tap(find.byKey(const Key('answer-ready-open')));
      await t.pump();
      expect(opened, 'uk1');
      expect(alerts.unread('uk1'), isFalse);
      expect(find.byKey(const Key('answer-ready-card')), findsNothing);
    });

    testWidgets('× hides the card and keeps the dot until opened', (t) async {
      final alerts = AnswerAlerts(isOpen: (_) => false);
      addTearDown(alerts.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: AnswerAlertsScope(
            alerts: alerts,
            child: const Scaffold(body: AnswerReadyCard()),
          ),
        ),
      );
      await alerts.answered('uk1');
      await t.pump();
      await t.tap(find.byKey(const Key('answer-ready-close')));
      await t.pump();
      expect(find.byKey(const Key('answer-ready-card')), findsNothing);
      expect(alerts.unread('uk1'), isTrue);
      alerts.opened('uk1');
      expect(alerts.unread('uk1'), isFalse);
    });

    test('other events and signing out', () async {
      final alerts = AnswerAlerts(isOpen: (_) => false);
      final events = StreamController<LiveEvent>();
      alerts.listen(events.stream);
      events.add((name: 'chat:error', data: {'caseId': 'uk1'}));
      await Future<void>.delayed(Duration.zero);
      expect(alerts.unread('uk1'), isFalse);
      events.add((name: 'chat:done', data: {'caseId': 'uk1'}));
      await Future<void>.delayed(Duration.zero);
      expect(alerts.unread('uk1'), isTrue);
      alerts.clear();
      expect(alerts.unread('uk1'), isFalse);
      expect(alerts.card, isNull);
      await events.close();
      alerts.dispose();
    });
  });

  testWidgets('the offline bar comes and goes with the network', (t) async {
    final online = StreamController<bool>();
    addTearDown(online.close);
    await t.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: OfflineBar(
          online: online.stream,
          child: const Scaffold(body: Text('page')),
        ),
      ),
    );
    expect(find.byKey(const Key('offline-bar')), findsNothing);
    online.add(false);
    await t.pump();
    expect(find.byKey(const Key('offline-bar')), findsOneWidget);
    expect(find.textContaining("You're offline."), findsOneWidget);
    expect(find.text('page'), findsOneWidget);
    online.add(true);
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('offline-bar')), findsNothing);
  });

  group('account', () {
    Future<void> pumpAccount(WidgetTester t, String tenant) async {
      t.view.physicalSize = const Size(400, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pumpRoutes(t, {
        '/settings': (_) => AccountPage(tenant: tenant, signOut: () {}),
        '/support': (_) => const Scaffold(body: Text('Support page')),
      }, start: '/settings');
    }

    testWidgets('UK: one page, connected email, delete goes to Support', (
      t,
    ) async {
      await pumpAccount(t, 'UK');
      for (final text in [
        'Account',
        'Preferences',
        'Theme',
        'Country or region',
        'United Kingdom',
        'Gmail',
        'Sensitive information',
        'Help and support',
        'Terms & privacy',
        'Make a data protection complaint',
        'Export my data',
        'Delete my account',
        'Sign out',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(find.byKey(const Key('account-language')), findsNothing);
      expect(find.byKey(const Key('account-overseas')), findsNothing);
      await t.tap(find.byKey(const ValueKey('account-delete')));
      await t.pumpAndSettle();
      expect(find.text('Support page'), findsOneWidget);
    });

    testWidgets('KR: language and AI abroad, no connected email', (t) async {
      await pumpAccount(t, 'KR');
      expect(find.byKey(const Key('account-language')), findsOneWidget);
      expect(find.byKey(const ValueKey('account-overseas')), findsOneWidget);
      expect(find.text('Gmail'), findsNothing);
      expect(find.byKey(const ValueKey('account-complaint')), findsNothing);
    });

    testWidgets('PH: complaint or privacy request', (t) async {
      await pumpAccount(t, 'PH');
      expect(find.text('Complaint or privacy request'), findsOneWidget);
      expect(find.text('Philippines'), findsOneWidget);
    });
  });
}
