import 'package:flutter/material.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';

void main() {
  testWidgets(
    'case refresh after proof save and failed-read retry reload the case',
    (tester) async {
      final repository = CaseRepository((method, path, {body}) async => {});
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: CaseLoad<int>(
              refreshOn: repository,
              load: () async {
                reads++;
                if (reads == 2) throw StateError('read interrupted');
                return reads;
              },
              render: (read) => Text('Case read $read'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Case read 1'), findsOneWidget);
      repository.refresh();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('load-retry')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Case read 3'), findsOneWidget);
    },
  );
  test(
    'reads a case card\'s progress, with missing proof as the next step',
    () {
      final c = ClientCase.from({
        'id': 'a',
        'title': 'Rental deposit',
        'progress': {
          'done': 3,
          'total': 5,
          'next': {
            'kind': 'evidence',
            'id': 'gap-1',
            'label': 'your tenancy agreement',
          },
          'events': 2,
          'documents': 1,
          'questionsLeft': 1,
        },
      });
      final p = c.progress!;
      expect(
        [p.done, p.total, p.events, p.documents, p.questionsLeft],
        [3, 5, 2, 1, 1],
      );
      expect(p.nextEvidence, 'your tenancy agreement');
      expect(p.nextEvidenceId, 'gap-1');
      expect(p.nextStep, isNull);
    },
  );

  test('reads an unfinished step, and nothing next once all are done', () {
    final step = CaseProgress.from({
      'done': 1,
      'total': 5,
      'next': {'kind': 'step', 'step': 'place'},
    });
    expect(step.nextStep, 'place');
    expect(step.nextEvidence, isNull);

    final done = CaseProgress.from({'done': 5, 'total': 5, 'next': null});
    expect(done.nextStep, isNull);
    expect(done.nextEvidence, isNull);
  });

  test('has no progress from an API that predates it', () {
    expect(ClientCase.from({'id': 'a', 'title': 'Old'}).progress, isNull);
  });
}
