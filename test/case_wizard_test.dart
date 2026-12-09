import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  for (final market in ['PH', 'KR', 'UK']) {
    testWidgets(
      '$market case wizard persists answers and passes selected originals exactly once',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final requests = <Map<String, dynamic>>[];
        final saved = <String>[];
        final repo = CaseRepository((method, path, {body}) async {
          if (path == '/client/case-areas') {
            return [
              {'code': 'HOUSING', 'name': 'Housing'},
            ];
          }
          expect(method, 'POST');
          expect(path, '/client/cases');
          requests.add(body as Map<String, dynamic>);
          return {'id': 'case-1', 'title': body['title']};
        });
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreateCase(
              tenant: market,
              repo: repo,
              initialDraft: const IntakeDraft(),
              pickFiles: () async => [XFile('receipt.pdf')],
              openClient: (_) async => true,
              onCreated: (id, files) {
                expect(id, 'case-1');
                saved.addAll(files.map((f) => f.name));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        final forward = find.byKey(const Key('case-continue'));
        if (market != 'PH') {
          await tap(find.text('Prefer a form? Fill it in instead'));
        }
        await tap(forward);
        expect(find.text('Please give your case a title.'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('case-title')),
          'Returned deposit',
        );
        await tap(find.text('Choose type of issue'));
        await tap(find.text('Housing'));
        await tap(find.text('Done'));
        final city = {
          'UK': 'Glasgow',
          'KR': '수원시',
          'PH': 'Quezon City',
        }[market]!;
        final placeField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.maxLength == 120 &&
              w.decoration?.hintText?.startsWith('e.g.') == true,
        );
        await tester.ensureVisible(placeField);
        await tester.enterText(placeField, city);
        if (market == 'UK') {
          await tap(find.text('Scotland'));
        }
        await tap(forward);
        expect(find.text('Who is involved?'), findsOneWidget);
        await tap(find.text("I'm bringing the complaint"));
        await tap(find.text('Add person or company'));
        await tester.enterText(find.byType(TextFormField), 'Alex');
        await tap(forward);
        if (market != 'KR') {
          expect(find.text('Your budget'), findsOneWidget);
          if (market == 'UK') {
            await tap(find.text('Under £500'));
          } else {
            expect(
              find.textContaining("Lawyers aren't available"),
              findsOneWidget,
            );
          }
          await tap(forward);
        }
        expect(find.text('Add your documents'), findsOneWidget);
        await tap(find.text('Choose files'));
        expect(find.text('receipt.pdf'), findsOneWidget);
        await tap(find.byKey(const Key('case-save')));
        expect(saved, ['receipt.pdf']);
        expect(requests.single['areas'], ['HOUSING']);
        expect(requests.single['others'], [
          {'name': 'Alex', 'role': 'Opposing party'},
        ]);
        expect(requests.single['side'], 'CLAIMANT');
        expect(requests.single['where'], city);
        if (market == 'UK') {
          expect(requests.single['ukJurisdiction'], 'Scotland');
          expect(requests.single['budget'], {
            'minMinor': 0,
            'maxMinor': 50000,
            'feePreference': null,
          });
        } else {
          expect(requests.single.containsKey('budget'), false);
          expect(requests.single['ukJurisdiction'], isNull);
          expect(requests.single['outsideUk'], false);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
