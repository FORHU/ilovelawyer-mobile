import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';

import 'case_app_fixture.dart';

void main() {
  final chatInput = find.byKey(const Key('conversation-input'));

  testWidgets('back from a case tab lands on the case Overview, and stays', (
    tester,
  ) async {
    final router = await pumpSignedInApp(tester);
    for (final tab in ['documents', 'conversation']) {
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      router.go('/cases/uk1/$tab');
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CaseDetails), findsOneWidget, reason: tab);
      expect(chatInput, findsNothing, reason: tab);
      // A sign-in refresh re-reads the address on screen: it stays the Overview.
      router.refresh();
      await tester.pumpAndSettle();
      expect(chatInput, findsNothing, reason: tab);
      expect(find.byType(CaseDetails), findsOneWidget, reason: tab);
      // And back from the Overview is My Cases.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Your cases'), findsOneWidget, reason: tab);
    }
  });

  testWidgets('a link to a case still opens its conversation', (tester) async {
    final router = await pumpSignedInApp(tester);
    for (final link in ['/cases/uk1', '/cases/uk1?tab=chat']) {
      router.go('/cases');
      await tester.pumpAndSettle();
      router.go(link);
      await tester.pumpAndSettle();
      expect(chatInput, findsOneWidget, reason: link);
    }
  });

  testWidgets('an iPhone swipe from a case tab shows the Overview', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final router = await pumpSignedInApp(tester);
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      router.go('/cases/uk1/conversation');
      await tester.pumpAndSettle();
      expect(chatInput, findsOneWidget);
      await swipeBackFromEdge(tester);
      expect(chatInput, findsNothing);
      expect(find.byType(CaseDetails), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
