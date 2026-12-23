import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';

void main() {
  testWidgets(
    'a suggested help question follows its assistant turn and disappears after the next reply',
    (t) async {
      const help = 'Where could I check the final pay date?';
      final messages = <Json>[
        {
          'id': '1',
          'role': 'user',
          'text': 'My employer in Busan withheld my wages.',
        },
        {
          'id': '2',
          'role': 'assistant',
          'text': 'I’ve noted the unpaid wages in Busan.',
          'suggestions': [help],
        },
      ];
      const question = help;
      const reply = 'Your payslip may show the pay period and pay date.';
      Future<dynamic> api(String method, String path, {Object? body}) async {
        expect(method, 'POST');
        if (path.endsWith('/conversation')) {
          expect(body, {'after': '2', 'text': question});
          messages.addAll([
            {'id': '3', 'role': 'user', 'text': question},
            {'id': '4', 'role': 'assistant', 'text': reply},
          ]);
        } else {
          expect(body, {'mode': 'conversation'});
        }
        return {
          'messages': [...messages],
          'current': null,
          'status': 'DONE',
          'history': [],
        };
      }

      final app = MaterialApp(
        home: CaseQuestions(
          caseId: 'wages',
          tenant: 'KR',
          request: api,
          openClient: (_) async => true,
        ),
      );
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      expect(
        find.text('I’ve noted the unpaid wages in Busan.'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await t.tap(find.widgetWithText(ActionChip, help));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      expect(find.text(reply), findsOneWidget);
      expect(find.widgetWithText(ActionChip, help), findsNothing);
      expect(find.text(question), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets(
    'a saved conversation accepts a message without an active question and resumes after a pause',
    (t) async {
      final messages = <Json>[
        {
          'id': '1',
          'role': 'user',
          'text': 'My employer in Busan withheld my wages.',
        },
        {
          'id': '2',
          'role': 'assistant',
          'text': 'I’ve noted the unpaid wages in Busan.',
        },
      ];
      const question = 'Can I add the payslip tomorrow? I need to pause.';
      const reply = 'Yes, you can add it later. We can pause here.';
      Future<dynamic> api(String method, String path, {Object? body}) async {
        expect(method, 'POST');
        if (path.endsWith('/conversation')) {
          expect(body, {'after': '2', 'text': question});
          messages.addAll([
            {'id': '3', 'role': 'user', 'text': question},
            {'id': '4', 'role': 'assistant', 'text': reply},
          ]);
        } else {
          expect(body, {'mode': 'conversation'});
        }
        return {
          'messages': [...messages],
          'current': null,
          'status': 'DONE',
          'history': [],
        };
      }

      final app = MaterialApp(
        home: CaseQuestions(
          caseId: 'wages',
          tenant: 'KR',
          request: api,
          openClient: (_) async => true,
        ),
      );
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      expect(
        find.text('I’ve noted the unpaid wages in Busan.'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await t.enterText(find.byType(TextField), question);
      await t.pump();
      await t.tap(find.byIcon(Icons.arrow_upward));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      expect(find.text(reply), findsOneWidget);
      expect(find.text(question), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets('corrections and clarifications survive reopening Questions', (
    t,
  ) async {
    t.view.physicalSize = const Size(430, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    const place = {
      'id': 'place',
      'question': 'Where did this happen?',
      'chips': [],
    };
    const goal = {
      'id': 'goal',
      'question': 'What do you want to happen?',
      'chips': [],
    };
    const correction = 'I am Noor, the tenant.';
    const vague = 'One of the amounts is wrong.';
    const combined = 'They kept £920, and the flat was in York.';
    const clarify = 'Which amount should I change?';
    final history = <Json>[
      {
        'id': 'relationship',
        'question': 'Who rented the flat?',
        'answer': 'I did.',
        'skipped': false,
      },
    ];
    var current = place;
    var answered = 1;
    Future<dynamic> api(String method, String path, {Object? body}) async {
      if (path.endsWith('/answer')) {
        final input = body as Json;
        expect(input['questionId'], 'place');
        expect(input['via'], 'typed');
        final text = input['text'] as String;
        history.add({
          ...place,
          'answer': text,
          'skipped': false,
          'value': text == combined ? 'York, England and Wales' : null,
          'reply': switch (text) {
            correction => 'I’ve listed you as the tenant.',
            vague => clarify,
            combined => 'I’ve saved York and the corrected deduction.',
            _ => throw StateError(text),
          },
          if (text == vague) 'clarification': true,
        });
        if (text == combined) {
          current = goal;
          answered++;
        }
      }
      return {
        'current': current,
        'status': 'OPEN',
        'history': [...history],
        'answered': answered,
        'skipped': 0,
        'total': 3,
      };
    }

    final app = MaterialApp(
      home: CaseQuestions(
        caseId: 'noor',
        tenant: 'UK',
        request: api,
        openClient: (_) async => true,
      ),
    );
    await t.pumpWidget(app);
    await t.pumpAndSettle();
    Future<void> send(String text) async {
      await t.enterText(find.byType(TextField), text);
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
    }

    double? progress() => t
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value;
    await send(correction);
    expect(find.text('I’ve listed you as the tenant.'), findsOneWidget);
    expect(
      find.text('Where did this happen?'),
      findsNWidgets(2),
    ); // Original and resumed question.
    expect(progress(), 1 / 3);
    await send(vague);
    expect(find.text(clarify), findsOneWidget);
    expect(find.text('Where did this happen?'), findsNWidgets(2));
    expect(progress(), 1 / 3);
    await send(combined);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app);
    await t.pumpAndSettle();
    expect(
      find.text('I did.'),
      findsOneWidget,
    ); // Legacy history without turn metadata.
    expect(find.text(combined), findsOneWidget);
    expect(find.text(clarify), findsOneWidget);
    expect(
      find.text('I’ve saved York and the corrected deduction.'),
      findsOneWidget,
    );
    expect(find.text('Where did this happen?'), findsNWidgets(2));
    expect(find.text('What do you want to happen?'), findsOneWidget);
    expect(progress(), 2 / 3);
  });

  testWidgets(
    'Questions wait with a visible status while the story is read and the list is written',
    (t) async {
      var tries = 0;
      Future<dynamic> api(String method, String path, {Object? body}) async {
        tries++;
        if (tries == 1) {
          throw const ApiException(409, 'Reading', code: 'INTAKE_RUNNING');
        }
        if (tries == 2) {
          throw const ApiException(409, 'Writing', code: 'QUESTIONS_PREPARING');
        }
        return {
          'status': 'OPEN',
          'total': 2,
          'answered': 0,
          'skipped': 0,
          'history': [],
          'current': {
            'id': 'place',
            'question': 'Where did this happen?',
            'why': 'The rules depend on where.',
            'chips': ['England', 'Scotland'],
          },
        };
      }

      await t.pumpWidget(
        MaterialApp(
          home: CaseQuestions(
            caseId: 'c1',
            tenant: 'UK',
            request: api,
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.text('Still reading your story…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Skip to proof'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(find.text('Getting your questions ready…'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('Where did this happen?'), findsOneWidget);
      expect(
        find.text('Why we ask: The rules depend on where.'),
        findsOneWidget,
      );
      expect(find.text('0 of 2 details'), findsOneWidget);
      expect(find.text('Scotland'), findsOneWidget);
      expect(find.text('Talk, type, or tap a suggestion.'), findsOneWidget);
      expect(tries, 3);
    },
  );

  testWidgets('Questions that cannot be prepared offer to try again', (
    t,
  ) async {
    var fail = true;
    Future<dynamic> api(String method, String path, {Object? body}) async {
      if (fail) throw const ApiException(422, 'Nope', code: 'QUESTIONS_FAILED');
      return {
        'status': 'DONE',
        'total': 1,
        'answered': 1,
        'skipped': 0,
        'history': [],
        'current': null,
      };
    }

    await t.pumpWidget(
      MaterialApp(
        home: CaseQuestions(
          caseId: 'c1',
          tenant: 'KR',
          request: api,
          openClient: (_) async => true,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.textContaining('We couldn’t prepare your questions just now.'),
      findsOneWidget,
    );
    expect(find.text('Open my case'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'That’s everything I need. Next, add any documents you have, like letters, payslips or a contract.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add your proof'), findsOneWidget);
  });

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
        find.textContaining('You can still add what you have'),
        findsOneWidget,
      );
      final before = requests.length;
      await tester.ensureVisible(find.text('Try again'));
      await tester.pumpAndSettle();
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
      // The document's card opens in place, the suggested note in its box.
      final card = find.byKey(const ValueKey('evidence-toggle-file'));
      await tester.scrollUntilVisible(card.hitTestable(), 130);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Deposit receipt'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.ensureVisible(find.text('Accept suggestion'));
      await tester.pumpAndSettle();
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
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      // The answer shows at once, with the AI's typing dots while it's saved.
      expect(find.byKey(const Key('questions-saving')), findsOneWidget);
      expect(find.text('Return my deposit'), findsOneWidget);
      expect(find.text('I don’t know, skip'), findsOneWidget);
      expect(posts.length, 1);
      pending.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('questions-saving')), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Return my deposit',
      );
      await t.tap(find.byTooltip('Send'));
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
      // Held evidence now shows on every site, as on the web, so the draft sits further down.
      await t.scrollUntilVisible(
        find.text('letter.pdf').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('letter.pdf'), findsOneWidget);
      final dateChoice = find.byKey(const ValueKey('proof-date-proof-a'));
      await t.scrollUntilVisible(
        dateChoice.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(dateChoice);
      await t.pumpAndSettle();
      // A document already on the case explains in its own card, with no dialog.
      final docCard = find.byKey(const ValueKey('evidence-toggle-doc-a'));
      await t.scrollUntilVisible(
        docCard.hitTestable(),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('receipt.pdf'), findsOneWidget);
      await t.tap(docCard);
      await t.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      await t.enterText(find.byType(TextFormField), 'bank receipt');
      await t.ensureVisible(find.text('Save note'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save note'));
      await t.pumpAndSettle();
      expect(
        operations,
        contains('PATCH /client/cases/case-1/documents/doc-a/note'),
      );
      expect(doc['note'], 'bank receipt');
      await t.tap(find.text('Upload 1 item to my case'));
      await t.pumpAndSettle();
      expect(operations.sublist(operations.length - 2), [
        'POST /client/cases/case-1/evidence/drafts/proof-a/confirm',
        'POST /client/cases/case-1/evidence/done',
      ]);
      expect(find.text('Your case is ready'), findsOneWidget);
    },
  );

  Future<dynamic> Function(String, String, {Object? body}) proofApi(
    List<Map<String, dynamic>> suggestions,
  ) => (method, path, {body}) async {
    if (path.endsWith('/drafts')) return [];
    if (path.endsWith('/evidence-suggestions')) {
      return {'suggestions': suggestions};
    }
    return {
      'documents': [
        {'id': 'doc-a', 'name': 'contract.pdf', 'note': null},
      ],
    };
  };
  Future<void> tallView(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  final mixed = <Map<String, dynamic>>[
    {
      'id': 's-email',
      'title': 'The dismissal email',
      'why': 'It shows the date.',
      'source': 'email',
      'state': 'OPEN',
    },
    {
      'id': 's-memo',
      'title': 'What your manager said',
      'why': 'In your own words.',
      'source': 'memo',
      'state': 'OPEN',
    },
    {
      'id': 's-photo',
      'title': 'Photos of the notice',
      'why': 'It shows the wording.',
      'source': 'photos',
      'state': 'OPEN',
    },
    {
      'id': 's-contract',
      'title': 'Your contract',
      'why': 'It shows the notice period.',
      'source': 'files',
      'state': 'ADDED',
      'documentId': 'doc-a',
    },
    {
      'id': 's-pay',
      'title': 'Payslips',
      'why': 'They show your pay.',
      'source': 'files',
      'state': 'DISMISSED',
    },
  ];

  testWidgets(
    'each suggestion has its own way to add, as on the web, with progress and what was added',
    (t) async {
      await tallView(t);
      await t.pumpWidget(
        MaterialApp(
          home: CaseProof(
            caseId: 'case-1',
            tenant: 'UK',
            request: proofApi(mixed),
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('1 of 5 suggested added'), findsOneWidget);
      expect(find.text('1 added'), findsOneWidget);
      // One Add per open suggestion, opening the right page of the Add proof sheet.
      for (final id in ['s-email', 's-memo', 's-photo']) {
        expect(find.byKey(ValueKey('suggestion-add-$id')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('suggestion-add-s-pay')), findsNothing);
      expect(find.text('Helpful for your case'), findsOneWidget);
      expect(find.text('I don’t have this'), findsNWidgets(3));
      expect(find.text('Added'), findsOneWidget);
      expect(find.text('Add more'), findsOneWidget);
      expect(
        find.text('You don’t have this. Your lawyer can ask about it.'),
        findsOneWidget,
      );
      expect(find.text('They show your pay.'), findsNothing);
      expect(find.text('Undo'), findsOneWidget);
      // Held elsewhere is on every site now, not only KR.
      expect(find.text('Evidence held elsewhere'), findsOneWidget);
      expect(find.text('Adding proof saves it to your case.'), findsOneWidget);
    },
  );

  testWidgets('KR chooses a saved email for an email suggestion', (t) async {
    await tallView(t);
    await t.pumpWidget(
      MaterialApp(
        home: CaseProof(
          caseId: 'case-1',
          tenant: 'KR',
          request: proofApi([mixed.first]),
          openClient: (_) async => true,
          documents: DocumentsRepository(
            apiOrigin: Uri.parse('http://localhost'),
            clientWebOrigin: () => Uri.parse('http://localhost'),
            request: (method, path, {body}) async =>
                path.endsWith('/drafts') ? <dynamic>[] : <String, dynamic>{},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('suggestion-add-s-email')));
    // The sheet's progress line runs while the dialog waits: pump, don't settle.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    // KR has no Gmail: the sheet asks for a saved copy of the email.
    expect(find.text('Add a saved email'), findsOneWidget);
    expect(
      find.text('Choose a saved PDF or text copy of the email.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'offline: proof says so, locks adding, and reloads when the connection is back',
    (t) async {
      await tallView(t);
      var online = false;
      final api = proofApi(mixed);
      await t.pumpWidget(
        MaterialApp(
          home: CaseProof(
            caseId: 'case-1',
            tenant: 'UK',
            request: (method, path, {body}) {
              if (!online) throw http.ClientException('No connection');
              return api(method, path, body: body);
            },
            openClient: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      const notice =
          'You’re offline. You can add proof when you’re back online.';
      expect(find.text(notice), findsOneWidget);
      online = true;
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text(notice), findsNothing);
      expect(
        find.byKey(const ValueKey('suggestion-add-s-email')),
        findsOneWidget,
      );
      expect(
        t
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Add proof'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );
}
