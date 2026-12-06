import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';

void main() {
  testWidgets(
    'manual proof stays usable while suggestions load, fail and retry',
    (tester) async {
      var attempts = 0;
      final first = Completer<dynamic>();
      final requests = <String>[];
      Future<dynamic> api(String method, String path, {Object? body}) async {
        requests.add(path);
        if (path.endsWith('/evidence-suggestions')) {
          if (++attempts == 1) return first.future;
          return {
            'suggestions': [
              {
                'id': 's1',
                'title': 'Employment contract',
                'why': 'Confirms your terms.',
                'state': 'OPEN',
              },
            ],
          };
        }
        if (path.endsWith('/drafts')) return [];
        return {'documents': []};
      }

      await tester.pumpWidget(
        MaterialApp(
          home: CaseProof(
            caseId: 'proof',
            tenant: 'KR',
            request: api,
            openClient: (_) async => true,
          ),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Add proof'),
            )
            .onPressed,
        isNotNull,
      );
      first.completeError(const ApiException(502, 'EVIDENCE_FAILED'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('You can still add your own proof'),
        findsOneWidget,
      );
      final before = requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(requests.sublist(before), [
        '/client/cases/proof/evidence-suggestions',
      ]);
      expect(find.text('Employment contract'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    },
  );
  testWidgets(
    'Korean suggested note review submits the displayed revision in Flutter',
    (tester) async {
      final posts = <Object?>[];
      Future<dynamic> api(String method, String path, {Object? body}) async {
        if (path.endsWith('/drafts')) return [];
        if (path.endsWith('/evidence-suggestions')) return {'suggestions': []};
        if (path.endsWith('/note-review')) {
          posts.add(body);
          return {};
        }
        return {
          'documents': [
            {
              'id': 'file',
              'name': 'original.txt',
              'noteReview': {
                'status': 'SUGGESTED',
                'revision': 4,
                'suggestion': 'Deposit receipt',
              },
            },
          ],
        };
      }

      await tester.pumpWidget(
        MaterialApp(
          home: CaseProof(
            caseId: 'c',
            tenant: 'KR',
            request: api,
            openClient: (_) async => throw StateError('Website opened'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Review note').hitTestable(),
        130,
      );
      await tester.tap(find.text('Review note'));
      await tester.pumpAndSettle();
      expect(find.text('Deposit receipt'), findsOneWidget);
      await tester.tap(find.text('Accept suggestion'));
      await tester.pumpAndSettle();
      expect(posts, [
        {'action': 'ACCEPT', 'revision': 4},
      ]);
    },
  );
  testWidgets(
    'question retry preserves typed answer and sends current question only',
    (t) async {
      var failed = false;
      final pending = Completer<void>();
      final posts = <Object?>[];
      final open = {
        'status': 'OPEN',
        'total': 1,
        'answered': 0,
        'skipped': 0,
        'current': {
          'id': 'goal',
          'question': 'What outcome would you like?',
          'why': 'Describe the goal',
          'chips': [],
        },
        'history': [],
      };
      Future<dynamic> api(String method, String path, {Object? body}) async {
        if (path.endsWith('/answer')) {
          posts.add(body);
          if (!failed) {
            failed = true;
            await pending.future;
            throw const ApiException(502, 'Try again');
          }
          return {...open, 'status': 'DONE', 'current': null, 'answered': 1};
        }
        expect(method, 'POST');
        return open;
      }

      await t.pumpWidget(
        MaterialApp(
          home: CaseQuestions(
            caseId: 'case-1',
            tenant: 'UK',
            request: api,
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('What outcome would you like?'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Return my deposit');
      await t.tap(find.byTooltip('Send answer'));
      await t.pump();
      expect(find.text('Saving your response…'), findsOneWidget);
      expect(
        t
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      expect(posts.length, 1);
      pending.complete();
      await t.pumpAndSettle();
      expect(find.text('Saving your response…'), findsNothing);
      expect(find.text('Return my deposit'), findsOneWidget);
      await t.tap(find.byTooltip('Send answer'));
      await t.pumpAndSettle();
      expect(posts.last, {
        'questionId': 'goal',
        'text': 'Return my deposit',
        'via': 'typed',
      });
      expect(find.text('Add your proof'), findsOneWidget);
    },
  );
  testWidgets(
    'proof shows real originals and confirms visible drafts before completing',
    (t) async {
      final operations = <String>[];
      Map<String, dynamic> doc = {
        'id': 'doc-a',
        'name': 'receipt.pdf',
        'note': 'receipt',
      };
      Future<dynamic> api(String method, String path, {Object? body}) async {
        operations.add('$method $path');
        if (path.endsWith('/drafts')) {
          return [
            {
              'id': 'proof-a',
              'name': 'letter.pdf',
              'note': null,
              'dateSuggestion': {
                'date': '2025-12-04',
                'purpose': 'Letter received',
              },
            },
          ];
        }
        if (path.endsWith('/evidence-suggestions')) return {'suggestions': []};
        if (path.endsWith('/confirm')) {
          expect(body, {
            'eventDate': '2025-12-04',
            'eventPurpose': 'Letter received',
          });
          return {};
        }
        if (path.endsWith('/done')) return {};
        if (path.endsWith('/note')) {
          doc = {...doc, 'note': (body as Json)['note']};
          return {};
        }
        return {
          'documents': [doc],
        };
      }

      await t.pumpWidget(
        MaterialApp(
          home: CaseProof(
            caseId: 'case-1',
            tenant: 'PH',
            request: api,
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('letter.pdf'), findsOneWidget);
      final dateChoice = find.byKey(const ValueKey('proof-date-proof-a'));
      await t.scrollUntilVisible(dateChoice.hitTestable(), 100);
      await t.tap(dateChoice);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Edit note').hitTestable(), 140);
      expect(find.text('receipt.pdf'), findsOneWidget);
      await t.tap(find.text('Edit note'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'bank receipt');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.text('bank receipt'), findsOneWidget);
      await t.tap(find.text('Upload to my case'));
      await t.pumpAndSettle();
      expect(operations.sublist(operations.length - 2), [
        'POST /client/cases/case-1/evidence/drafts/proof-a/confirm',
        'POST /client/cases/case-1/evidence/done',
      ]);
      expect(find.text('All set'), findsOneWidget);
    },
  );
}
