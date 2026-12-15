import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/cases/story_review.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';

void main() {
  for (final market in ['UK', 'PH']) {
  testWidgets(
    '$market existing draft requires consent and creates once using the story route',
    (tester) async {
      final text = market == 'PH'
          ? 'Ako ang tenant sa Cebu City. Wala pang reklamo. Gusto kong maghanda.'
          : 'The deposit was never returned.';
      var allow = false;
      final pending = Completer<void>();
      final created = <String>[];
      final attachments = <String>[];
      final requests = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CreateCase(
            tenant: market,
            initialDraft: IntakeDraft(story: text),
            openClient: (_) async => true,
            confirmConsent: (_) async => allow,
            onCreated: (_, _) => fail('form callback'),
            pickFiles: () async => [XFile('sample.txt')],
            onStoryCreated: (id, files) {
              created.add(id);
              attachments.addAll(files.map((file) => file.name));
            },
            repo: CaseRepository((method, path, {body}) async {
              expect(path, '/client/cases/story');
              expect(method, 'POST');
              requests.add(body);
              await pending.future;
              return {
                'case': {'id': 'saved'},
              };
            }),
          ),
        ),
      );
      final picker = find.text('Attach files (optional)');
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('sample.txt'), findsOneWidget);
      final send = find.byKey(const Key('story-send'));
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      expect(created, isEmpty);
      allow = true;
      await tester.tap(send);
      await tester.pump();
      expect(find.text('Sending your story…'), findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      expect(created, isEmpty);
      pending.complete();
      await tester.pumpAndSettle();
      expect(requests, [
        {'text': text},
      ]);
      expect(created, ['saved']);
      expect(attachments, ['sample.txt']);
    },
  );
  }
  testWidgets(
    'completed empty collections are ready and correction uses the same case',
    (tester) async {
      var revision = 0;
      var readingStale = false;
      final actions = <String>[];
      final repo = CaseRepository((method, path, {body}) async {
        actions.add('$method $path');
        switch (path) {
          case '/client/cases/c1':
            return {'id': 'c1', 'title': 'My case', 'documents': []};
          case '/client/cases/c1/intake':
            return {
              'status': readingStale ? 'STALE' : 'READY',
              'timeline': [],
              'facts': [
                {'text': revision == 0 ? '£820 withheld' : '£720 withheld'},
              ],
              'summary': revision == 0
                  ? 'Original summary'
                  : 'Corrected summary',
            };
          case '/client/cases/c1/questions':
            return {'status': 'DONE', 'total': 0};
          case '/client/conversations':
            expect((body as Map)['caseId'], 'c1');
            return {
              'id': 'thread',
              'caseId': 'c1',
              'documents': [],
              'messages': [],
            };
          case '/client/conversations/thread/turns?viewCaseId=c1':
            expect((body as Map)['text'], 'The amount withheld was £720.');
            revision++;
            readingStale = true;
            return {
              'id': 'thread',
              'caseId': 'c1',
              'documents': [],
              'messages': [],
            };
          default:
            fail(path);
        }
      });
      var opened = false, choseLawyer = false;
      await tester.pumpWidget(
        MaterialApp(
          home: StoryReview(
            repo: repo,
            caseId: 'c1',
            korean: false,
            onOpen: () => opened = true,
            ukRegion: true,
            onRequestLawyer: () => choseLawyer = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Original summary'), findsOneWidget);
      expect(find.text('£820 withheld'), findsOneWidget);
      expect(find.text('No timeline events yet'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(find.text('Request a lawyer'), findsNothing);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request a lawyer'));
      await tester.pumpAndSettle();
      expect(choseLawyer, isTrue);
      await tester.ensureVisible(find.text('Correct the story'));
      await tester.tap(find.text('Correct the story'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('story-correction')),
        'The amount withheld was £720.',
      );
      await tester.scrollUntilVisible(
        find.text('Send correction'),
        90,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Send correction'));
      await tester.pumpAndSettle();
      expect(find.text('Original summary'), findsNothing);
      expect(find.text('£820 withheld'), findsNothing);
      readingStale = false;
      await tester.ensureVisible(find.text('Check again'));
      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();
      expect(find.text('Corrected summary'), findsOneWidget);
      expect(find.text('£820 withheld'), findsNothing);
      expect(find.text('£720 withheld'), findsOneWidget);
      expect(actions, isNot(contains('POST /client/cases/c1/story/facts')));
      await tester.ensureVisible(find.text('Open your case'));
      await tester.tap(find.text('Open your case'));
      expect(opened, isTrue);
      expect(
        actions
            .where(
              (a) =>
                  a == 'POST /client/conversations/thread/turns?viewCaseId=c1',
            )
            .length,
        1,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'returning from Questions displays accepted values and refreshed progress',
    (tester) async {
      final closedQuestions = Completer<void>();
      final questionState = <String, dynamic>{'total': 3, 'answered': 0};
      final repo = CaseRepository((method, path, {body}) async {
        if (path.endsWith('/intake')) {
          return {
            'status': 'STALE',
            'summary': 'Both people are opponents; £900 was withheld.',
            'formFields': {
              'opponents': [
                {'name': 'Ada'},
                {'name': 'Vale Ltd'},
              ],
              'incidentTown': {
                'text': 'Leeds',
                'ukJurisdiction': 'England and Wales',
              },
              'roleAndTerms': [
                {'text': '£900 withheld'},
              ],
              'currentStatus': [
                {'text': 'They offered £200. Nothing has been paid.'},
              ],
            },
            'timeline': [],
          };
        }
        if (path.endsWith('/questions')) return {...questionState};
        return {
          'id': 'c1',
          'title': 'Deposit',
          'ukJurisdiction': 'England and Wales',
          'documents': [],
        };
      });
      await tester.pumpWidget(
        MaterialApp(
          home: StoryReview(
            repo: repo,
            caseId: 'c1',
            korean: false,
            onOpen: () {},
            onQuestions: () => closedQuestions.future,
            ukRegion: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Where: Leeds, England and Wales'), findsOneWidget);
      expect(
        find.text(
          'Where things stand: They offered £200. Nothing has been paid.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue conversation'));
      questionState.addAll({
        'answered': 1,
        'history': [
          {'id': 'place', 'answer': 'I am Ada.', 'value': null},
          {
            'id': 'reasonGiven',
            'answer': 'He says it was for cleaning.',
            'value': 'Cleaning',
          },
        ],
        'correctedDetails': {
          'otherSide': 'Vale Ltd',
          'terms': '£700 withheld',
          'status': 'The £200 has since been paid.',
        },
      });
      closedQuestions.complete();
      await tester.pumpAndSettle();
      expect(find.text('The other side: Vale Ltd'), findsOneWidget);
      expect(find.text('Role and terms: £700 withheld'), findsOneWidget);
      expect(
        find.text('Where things stand: The £200 has since been paid.'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing has been paid'), findsNothing);
      expect(find.text('Reason given: Cleaning'), findsOneWidget);
      expect(find.text('Where: Leeds, England and Wales'), findsOneWidget);
      expect(find.textContaining('£900'), findsNothing);
      expect(find.textContaining('I am Ada.'), findsNothing);
      expect(find.text('2 questions remaining'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('pending intake updates to ready without reopening the case', (
    tester,
  ) async {
    var reads = 0;
    final repo = CaseRepository((method, path, {body}) async {
      if (path.endsWith('/intake')) {
        if (++reads == 1) return {'status': 'RUNNING'};
        return {'status': 'READY', 'timeline': [], 'summary': 'Reviewed story'};
      }
      if (path.endsWith('/facts')) return {'facts': []};
      if (path.endsWith('/questions')) return {'total': 0};
      return {
        'id': 'c1',
        'title': 'My case',
        'where': '수원시',
        'ukJurisdiction': 'Scotland',
        'documents': [],
      };
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StoryReview(
          repo: repo,
          caseId: 'c1',
          korean: false,
          onOpen: () {},
          ukRegion: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Open your case'), findsOneWidget);
    expect(find.text('No documents attached'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Reviewed story'), findsOneWidget);
    expect(find.text('Where: 수원시'), findsOneWidget);
    expect(find.textContaining('Scotland'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final status in ['RUNNING', 'FAILED']) {
    testWidgets('$status intake allows opening the already created case', (
      tester,
    ) async {
      final repo = CaseRepository((method, path, {body}) async {
        if (path.endsWith('/intake')) return {'status': status};
        if (path.endsWith('/facts')) return {'facts': []};
        return {'id': 'c1', 'title': 'My case', 'documents': []};
      });
      await tester.pumpWidget(
        MaterialApp(
          home: StoryReview(
            repo: repo,
            caseId: 'c1',
            korean: false,
            onOpen: () {},
            ukRegion: false,
          ),
        ),
      );
      await tester.pump();
      if (status == 'RUNNING') {
        expect(find.text('Open your case'), findsOneWidget);
        expect(find.text('Your story is saved'), findsOneWidget);
        await tester.pump(const Duration(seconds: 45));
        expect(
          find.text('The review is taking longer than usual.'),
          findsOneWidget,
        );
      } else {
        expect(find.text('Check again'), findsOneWidget);
      }
      expect(find.text('Open your case'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
