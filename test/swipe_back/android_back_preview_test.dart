import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';

import 'case_app_fixture.dart';

/// Sends one Android back-gesture event, as the phone does while the
/// person drags from the screen edge.
Future<void> backGesture(
  WidgetTester tester,
  String method, [
  Map<String, Object?>? args,
]) async {
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, args),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    message,
    (_) {},
  );
}

void main() {
  final graph = find.byType(CaseGraphPage);

  testWidgets('Android back preview shows the case page, then lands there', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    // The phone sends these events only with gesture navigation, which it
    // reports as a left system gesture inset.
    tester.view.systemGestureInsets = const FakeViewPadding(left: 30);
    addTearDown(tester.view.resetSystemGestureInsets);
    try {
      final router = await pumpSignedInApp(tester);
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      router.go('/cases/uk1/graph');
      await tester.pumpAndSettle();
      expect(graph, findsOneWidget);
      expect(find.byType(CaseDetails), findsNothing);

      await backGesture(tester, 'startBackGesture', {
        'touchOffset': [5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await backGesture(tester, 'updateBackGestureProgress', {
        'x': 120.0,
        'y': 300.0,
        'progress': 0.4,
        'swipeEdge': 0,
      });
      await tester.pump();
      // While the finger is down, both screens are drawn: the Graph on
      // top and the case page it goes back to underneath.
      expect(graph, findsOneWidget);
      expect(find.byType(CaseDetails), findsOneWidget);

      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(graph, findsNothing);
      expect(find.byType(CaseDetails), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
