import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

// Phase 8 of the Talk & Snap redesign: "Welcome back" on the cases list (design screen 36).
void main() {
  Future<dynamic> api(String method, String path, {Object? body}) async =>
      <dynamic>[];

  Widget app(Brightness brightness, Future<String?> Function()? loadName) {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MyCases(
            repo: CaseRepository(api),
            signOut: () async {},
            tenant: 'UK',
            openClient: (_) async => true,
            loadName: loadName,
          ),
        ),
      ],
    );
    return MaterialApp.router(
      theme: brandTheme(brightness: brightness),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('welcomes the client back by first name (${brightness.name})', (
      t,
    ) async {
      await t.pumpWidget(app(brightness, () async => 'Joel Ralph Balignasay'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final welcome = t.widget<Text>(find.byKey(const Key('cases-welcome')));
      expect(welcome.data, 'Welcome back, Joel');
      final b = Brand.of(t.element(find.byKey(const Key('cases-welcome'))));
      expect(welcome.style?.color, b.accent);
      expect(find.text('Your cases'), findsOneWidget);
      expect(
        find.text(
          'Pick up where you left off, or start something new. '
          'Each case is free.',
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('no name, or the name fails to load: no welcome line', (t) async {
    await t.pumpWidget(app(Brightness.light, () async => '  '));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('cases-welcome')), findsNothing);
    await t.pumpWidget(app(Brightness.light, () async => throw 'offline'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('cases-welcome')), findsNothing);
    expect(find.text('Your cases'), findsOneWidget);
  });

  test('welcomeName keeps the first word', () {
    expect(welcomeName('Ana  Cruz'), 'Ana');
    expect(welcomeName(null), isNull);
    expect(welcomeName(''), isNull);
  });
}
