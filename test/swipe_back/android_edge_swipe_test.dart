import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';

import 'android_back_preview_test.dart' show backGesture;
import 'case_app_fixture.dart';

void main() {
  // The case chat is the case page's Interview tab; the Graph is its own screen on top.
  final chatInput = find.byKey(const Key('chat-input'));
  final caseScreen = find.byType(CaseDetails);
  final graph = find.byType(CaseGraphPage);

  Future<void> onAndroid(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  /// Android reports a left system gesture inset only with gesture navigation.
  void useGestureNavigation(WidgetTester tester) {
    tester.view.systemGestureInsets = const FakeViewPadding(left: 30);
    addTearDown(tester.view.resetSystemGestureInsets);
  }

  testWidgets(
    '3-button Android: an edge swipe leaves a case chat for Your cases',
    (tester) async {
      await onAndroid(() async {
        final router = await pumpSignedInApp(tester);
        router.go('/cases');
        await tester.pumpAndSettle();
        router.push('/cases/uk1');
        await tester.pumpAndSettle();
        expect(chatInput, findsOneWidget);
        await swipeBackFromEdge(tester);
        expect(caseScreen, findsNothing);
        expect(find.text('Your cases'), findsOneWidget);
      });
    },
  );

  testWidgets('3-button Android: a short edge drag stays on the chat', (
    tester,
  ) async {
    await onAndroid(() async {
      final router = await pumpSignedInApp(tester);
      router.push('/cases/uk1');
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(4, 420), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(chatInput, findsOneWidget);
    });
  });

  testWidgets(
    '3-button Android: an edge swipe from the Graph shows the case page',
    (tester) async {
      await onAndroid(() async {
        final router = await pumpSignedInApp(tester);
        router.go('/cases/uk1?tab=overview');
        await tester.pumpAndSettle();
        router.go('/cases/uk1/graph');
        await tester.pumpAndSettle();
        expect(graph, findsOneWidget);
        await swipeBackFromEdge(tester);
        expect(graph, findsNothing);
        expect(caseScreen, findsOneWidget);
      });
    },
  );

  testWidgets('gesture-navigation Android keeps the system back preview', (
    tester,
  ) async {
    await onAndroid(() async {
      useGestureNavigation(tester);
      final router = await pumpSignedInApp(tester);
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      router.go('/cases/uk1/graph');
      await tester.pumpAndSettle();
      final context = tester.element(graph);
      expect(
        AndroidSwipeBackPageTransitionsBuilder.hasSystemBackGesture(context),
        isTrue,
      );
      // The phone, not the app, owns the left edge here, so the app
      // draws no edge-swipe area of its own.
      await tester.dragFrom(const Offset(4, 420), const Offset(320, 0));
      await tester.pumpAndSettle();
      expect(graph, findsOneWidget);

      await backGesture(tester, 'startBackGesture', {
        'touchOffset': [5.0, 420.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await backGesture(tester, 'updateBackGestureProgress', {
        'x': 160.0,
        'y': 420.0,
        'progress': 0.5,
        'swipeEdge': 0,
      });
      await tester.pump();
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(graph, findsNothing);
      expect(caseScreen, findsOneWidget);
    });
  });
}
