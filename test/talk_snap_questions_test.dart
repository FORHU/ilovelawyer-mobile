import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';

// Phase 6 of the Talk & Snap redesign: the questions screen (design screens 19-20).
void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a quiet top row with the count, white chips and a gold skip '
        '(${brightness.name})', (t) async {
      Future<dynamic> api(String method, String path, {Object? body}) async => {
        'status': 'OPEN',
        'total': 5,
        'answered': 1,
        'skipped': 0,
        'history': [],
        'current': {
          'id': 'length',
          'question': 'How long did you work there?',
          'why': 'Longer service usually means more protection.',
          'chips': ['Less than 6 months', 'More than 3 years'],
        },
      };
      await t.pumpWidget(
        MaterialApp(
          theme: brandTheme(brightness: brightness),
          home: CaseQuestions(
            caseId: 'c1',
            tenant: 'PH',
            request: api,
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      final b = Brand.of(t.element(find.byKey(const Key('questions-title'))));
      final title = t.widget<Text>(find.byKey(const Key('questions-title')));
      expect(title.data, 'Questions');
      expect(title.style?.fontSize, 13);
      expect(title.style?.color, b.muted);
      expect(find.text('1 of 5 details'), findsOneWidget);
      final chip = t.widget<ActionChip>(
        find.widgetWithText(ActionChip, 'More than 3 years'),
      );
      expect(chip.backgroundColor, b.panel);
      final skip = t.widget<Text>(find.text('I don’t know, skip'));
      expect(skip.style?.color, b.accent);
    });
  }
}
