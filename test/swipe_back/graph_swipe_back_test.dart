import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/force_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_settings.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

import '../graph/graph_page_fixtures.dart';

/// The graph opened on top of a case page, in the app's own theme on an iPhone.
Future<GoRouter> pumpGraphOverCase(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fake = FakeCase();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('Case')),
      ),
      GoRoute(
        path: '/cases/:id/graph',
        builder: (_, s) => CaseGraphPage(
          caseId: s.pathParameters['id']!,
          graphs: GraphRepository(fake.request),
          documents: DocumentsRepository(
            request: fake.request,
            apiOrigin: Uri.parse('https://api.example.test'),
            clientWebOrigin: () => Uri.parse('https://client.example.test'),
            storageClient: () => storage(fake),
          ),
          tenant: 'UK',
          layout: (input) async => runLayout(input),
          clock: () => DateTime.utc(2026, 12, 1, 9, 5),
          timeZone: () => 'UTC',
          thumbStore: MemoryThumbStore(),
          packStore: MemoryPackStore(),
          prefs: GraphPrefs(stored: false),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: brandTheme(),
      routerConfig: router,
    ),
  );
  router.push('/cases/c1/graph');
  await settle(tester);
  await tester.pump(const Duration(seconds: 1));
  return router;
}

/// The graph's orb pulses for ever, so the swipe's slide is pumped by time.
Future<void> drag(WidgetTester tester, Offset from) async {
  await tester.dragFrom(from, const Offset(300, 0));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('on an iPhone, a drag on the graph moves it and an edge swipe '
      'goes back', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pumpGraphOverCase(tester);
      expect(find.byType(GraphCanvas), findsOneWidget);
      final middle = tester.getCenter(find.byType(GraphCanvas));
      await drag(tester, middle);
      expect(find.byType(CaseGraphPage), findsOneWidget);
      expect(find.text('Case'), findsNothing);

      await drag(tester, Offset(4, middle.dy));
      expect(find.byType(CaseGraphPage), findsNothing);
      expect(find.text('Case'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
