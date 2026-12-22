import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';

// Phase 7a of the Talk & Snap redesign: the evidence space (design screens 21-26, 33-35).
void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'a gold Add proof card, and each staged item says whether it is '
      'explained (${brightness.name})',
      (t) async {
        t.view.physicalSize = const Size(400, 1600);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        Future<dynamic> api(String method, String path, {Object? body}) async {
          if (path.endsWith('/evidence/drafts')) {
            return [
              <String, dynamic>{
                'id': 'a',
                'name': 'payslip.jpg',
                'note': 'My last payslip',
              },
              <String, dynamic>{
                'id': 'b',
                'name': 'contract.pdf',
                'note': null,
              },
            ];
          }
          if (path.contains('evidence-suggestions')) {
            return {'suggestions': []};
          }
          return {'documents': []};
        }

        await t.pumpWidget(
          MaterialApp(
            theme: brandTheme(brightness: brightness),
            home: CaseProof(
              caseId: 'c1',
              tenant: 'UK',
              request: api,
              openClient: (_) async => true,
            ),
          ),
        );
        await t.pumpAndSettle();
        final card = find.byKey(const Key('add-proof'));
        expect(card, findsOneWidget);
        expect(find.text('Photo, file, voice memo or email'), findsOneWidget);
        final b = Brand.of(t.element(card));
        expect(
          t.widget<Text>(find.byKey(const ValueKey('note-status-a'))).data,
          'Explained',
        );
        final needs = t.widget<Text>(
          find.byKey(const ValueKey('note-status-b')),
        );
        expect(needs.data, 'Needs a note');
        expect(needs.style?.color, b.accent);
        expect(find.text('1 of 2 explained'), findsOneWidget);
      },
    );
  }
}
