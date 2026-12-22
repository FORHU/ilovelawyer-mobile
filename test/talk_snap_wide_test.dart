import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/readable_width.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';

// Phase 10 of the Talk & Snap redesign: tablets and wide windows (design screens 58-61).
void main() {
  Future<dynamic> api(String method, String path, {Object? body}) async => {
    'status': 'OPEN',
    'total': 3,
    'answered': 0,
    'skipped': 0,
    'history': [],
    'current': {
      'id': 'length',
      'question': 'How long did you work there?',
      'why': 'Longer service usually means more protection.',
      'chips': ['Less than 6 months'],
    },
  };

  Future<void> pump(WidgetTester t, Size size, Brightness brightness) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: brandTheme(brightness: brightness),
        home: CaseQuestions(
          caseId: 'c1',
          tenant: 'UK',
          request: api,
          openClient: (_) async => true,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('a tablet keeps the questions to a centred column '
        '(${brightness.name})', (t) async {
      await pump(t, const Size(1200, 900), brightness);
      final column = t.getRect(find.byKey(const Key('readable-width')));
      expect(column.width, 680);
      expect(column.center.dx, closeTo(600, 0.5));
      expect(find.text('How long did you work there?'), findsOneWidget);
    });
  }

  testWidgets('a phone keeps the full width', (t) async {
    await pump(t, const Size(390, 844), Brightness.light);
    expect(t.getRect(find.byKey(const Key('readable-width'))).width, 390);
  });

  testWidgets('ReadableWidth fills a narrow parent', (t) async {
    await t.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 300,
            height: 100,
            child: ReadableWidth(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    expect(t.getSize(find.byKey(const Key('readable-width'))).width, 300);
  });
}
