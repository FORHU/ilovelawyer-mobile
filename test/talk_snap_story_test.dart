import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/orb.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';

// Phase 5 of the Talk & Snap redesign: the story's first screens (design screens 13-18).
void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'the story starts on the big mic and a full-width Type it instead '
      '(${brightness.name})',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: brandTheme(brightness: brightness),
            home: CreateCase(
              tenant: 'UK',
              initialDraft: const IntakeDraft(),
              openClient: (_) async => true,
              onCreated: (_, _) {},
              repo: CaseRepository((_, _, {body}) async => {}),
            ),
          ),
        );
        expect(find.text('What happened? Just tell us.'), findsOneWidget);
        expect(find.text('Tap to start talking'), findsOneWidget);
        // The orb is the mic.
        final mic = find.byKey(const Key('voice-start'));
        expect(tester.getSize(mic), const Size(150, 150));
        expect(
          find.descendant(of: mic, matching: find.byType(Orb)),
          findsOneWidget,
        );
        final type = find.byKey(const Key('story-type-instead'));
        expect(tester.getSize(type).height, greaterThanOrEqualTo(48));
        await tester.tap(type);
        await tester.pumpAndSettle();
        expect(find.text('What happened? Type it out.'), findsOneWidget);
      },
    );
  }
}
