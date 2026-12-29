import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/documents/add_proof_sheet.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';

// Backend B4: the AI's question about a staged file, with answers to tap. It is written a few
// seconds after the upload, so the screens fetch the drafts again until it is there.
const drafts = '/client/cases/c1/evidence/drafts';

Map<String, dynamic> question({String? answer}) => {
  'text': 'Who sent you this letter?',
  'answers': ['My employer', 'Their solicitor'],
  'answer': answer,
};

void tall(WidgetTester t) {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

/// The case's proof step, with one staged file. [questionAt] is the drafts read (1 = the first)
/// from which the API lists the file's question.
Future<List<String>> openProof(
  WidgetTester t, {
  int questionAt = 1,
  Future<dynamic> Function(Object? body)? onAnswer,
}) async {
  final calls = <String>[];
  var reads = 0;
  Future<dynamic> api(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    if (method == 'GET' && path == drafts) {
      reads++;
      return [
        <String, dynamic>{
          'id': 'd1',
          'name': 'letter.pdf',
          'note': null,
          'question': reads >= questionAt ? question() : null,
          'aiDescription': reads >= questionAt
              ? 'A letter ending a job.'
              : null,
        },
      ];
    }
    if (method == 'PUT' && path == '$drafts/d1/answer') {
      return onAnswer!(body);
    }
    if (path.contains('evidence-suggestions')) return {'suggestions': []};
    return {'documents': []};
  }

  await t.pumpWidget(
    MaterialApp(
      home: CaseProof(
        caseId: 'c1',
        tenant: 'UK',
        request: api,
        openClient: (_) async => true,
      ),
    ),
  );
  await t.pumpAndSettle();
  return calls;
}

void main() {
  testWidgets('a tap answer is saved and shown with Change', (t) async {
    tall(t);
    Object? sent;
    await openProof(
      t,
      onAnswer: (body) async {
        sent = body;
        return {'question': question(answer: 'Their solicitor')};
      },
    );
    expect(find.text('Who sent you this letter?'), findsOneWidget);
    expect(find.text('A letter ending a job.'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('evidence-answer-d1-1')));
    await t.tap(find.byKey(const ValueKey('evidence-answer-d1-1')));
    await t.pumpAndSettle();
    expect(sent, {'answer': 'Their solicitor'});
    expect(find.text('Their solicitor'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('evidence-answer-change-d1')),
      findsOneWidget,
    );
  });

  testWidgets('a refused answer puts the question back and says why', (
    t,
  ) async {
    tall(t);
    await openProof(
      t,
      onAnswer: (_) async => throw ApiException(
        400,
        'Pick one of the answers offered',
        code: 'EVIDENCE_ANSWER_INVALID',
      ),
    );
    await t.ensureVisible(find.byKey(const ValueKey('evidence-answer-d1-0')));
    await t.tap(find.byKey(const ValueKey('evidence-answer-d1-0')));
    await t.pumpAndSettle();
    expect(find.text('Pick one of the answers offered'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('evidence-answer-change-d1')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('evidence-answer-d1-0')), findsOneWidget);
  });

  testWidgets(
    'a question written after the upload shows up without asking for the suggestions again',
    (t) async {
      tall(t);
      final calls = await openProof(t, questionAt: 2);
      expect(find.text('Who sent you this letter?'), findsNothing);
      final suggestions = calls.where((c) => c.contains('suggestions')).length;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('Who sent you this letter?'), findsOneWidget);
      expect(calls.where((c) => c.contains('suggestions')).length, suggestions);
      // Every draft has its question now: no more reads.
      final reads = calls.where((c) => c == 'GET $drafts').length;
      await t.pump(const Duration(seconds: 20));
      expect(calls.where((c) => c == 'GET $drafts').length, reads);
    },
  );

  testWidgets(
    'the Add proof sheet waits for the question and saves the answer',
    (t) async {
      tall(t);
      var reads = 0;
      Object? sent;
      final repo = DocumentsRepository(
        apiOrigin: Uri.parse('http://localhost'),
        clientWebOrigin: () => Uri.parse('http://localhost'),
        request: (method, path, {body}) async {
          if (method == 'GET' && path == drafts) {
            reads++;
            return [
              <String, dynamic>{
                'id': 'd1',
                'name': 'letter.pdf',
                'note': null,
                'dateSuggestion': {'date': '2026-05-03', 'purpose': 'Job ends'},
                'question': reads >= 2 ? question() : null,
              },
            ];
          }
          expect([method, path], ['PUT', '$drafts/d1/answer']);
          sent = body;
          return {'question': question(answer: 'My employer')};
        },
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddProofSheet(
              documents: repo,
              caseId: 'c1',
              tenant: 'UK',
              onSaved: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Who sent you this letter?'), findsNothing);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('Who sent you this letter?'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('evidence-answer-d1-0')));
      await t.tap(find.byKey(const ValueKey('evidence-answer-d1-0')));
      await t.pumpAndSettle();
      expect(sent, {'answer': 'My employer'});
      expect(
        find.byKey(const ValueKey('evidence-answer-change-d1')),
        findsOneWidget,
      );
    },
  );
}
