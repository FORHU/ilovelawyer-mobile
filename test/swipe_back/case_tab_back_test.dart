import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';

import 'case_app_fixture.dart';

void main() {
  final chatInput = find.byKey(const Key('chat-input'));
  final graph = find.byType(CaseGraphPage);

  // The case's tabs (Interview, Overview, Documents) are one page; the Graph is its own screen
  // on top of it.
  testWidgets('back from the Graph lands on the case page, and stays', (
    tester,
  ) async {
    final router = await pumpSignedInApp(tester);
    router.go('/cases/uk1?tab=overview');
    await tester.pumpAndSettle();
    router.go('/cases/uk1/graph');
    await tester.pumpAndSettle();
    expect(graph, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(graph, findsNothing);
    expect(find.byType(CaseDetails), findsOneWidget);
    // A sign-in refresh re-reads the address on screen: it stays the case page.
    router.refresh();
    await tester.pumpAndSettle();
    expect(graph, findsNothing);
    expect(find.byType(CaseDetails), findsOneWidget);
    // And back from the case page is My Cases.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Your cases'), findsOneWidget);
  });

  testWidgets('a link to a case opens its Interview', (tester) async {
    final router = await pumpSignedInApp(tester);
    for (final link in ['/cases/uk1', '/cases/uk1?tab=chat']) {
      router.go('/cases');
      await tester.pumpAndSettle();
      router.go(link);
      await tester.pumpAndSettle();
      expect(chatInput, findsOneWidget, reason: link);
    }
  });

  testWidgets('an iPhone swipe from the Graph shows the case page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final router = await pumpSignedInApp(tester);
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      router.go('/cases/uk1/graph');
      await tester.pumpAndSettle();
      expect(graph, findsOneWidget);
      await swipeBackFromEdge(tester);
      expect(graph, findsNothing);
      expect(find.byType(CaseDetails), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
