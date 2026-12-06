import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/cases/story_review.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';

void main() {
  testWidgets(
    'existing draft requires consent and creates once using the story route',
    (tester) async {
      const text = 'The deposit was never returned.';
      var allow = false;
      final pending = Completer<void>();
      final created = <String>[];
      final attachments = <String>[];
      final requests = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CreateCase(
            tenant: 'UK',
            initialDraft: const IntakeDraft(story: text),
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
  testWidgets(
    'completed empty collections are ready and correction uses the same case',
    (tester) async {
      var revision = 0;
      final actions = <String>[];
      final repo = CaseRepository((method, path, {body}) async {
        actions.add('$method $path');
        switch (path) {
          case '/client/cases/c1':
            return {'id': 'c1', 'title': 'My case', 'documents': []};
          case '/client/cases/c1/story/facts':
            return {'facts': []};
          case '/client/cases/c1/intake':
            return {
              'status': 'READY',
              'timeline': [],
              'summary': revision == 0
                  ? 'Original summary'
                  : 'Corrected summary',
            };
          case '/client/cases/c1/questions':
            return {'status': 'DONE', 'total': 0};
          case '/client/cases/c1/story':
            expect(body, {'text': 'Payment was on Friday'});
            revision++;
            return {};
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
            onRequestLawyer: () => choseLawyer = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Original summary'), findsOneWidget);
      expect(find.text('No timeline events yet'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      await tester.tap(find.text('Request a lawyer'));
      expect(choseLawyer, isTrue);
      await tester.ensureVisible(find.text('Correct the story'));
      await tester.tap(find.text('Correct the story'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('story-correction')),
        'Payment was on Friday',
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
      expect(find.text('Corrected summary'), findsOneWidget);
      await tester.ensureVisible(find.text('Open your case'));
      await tester.tap(find.text('Open your case'));
      expect(opened, isTrue);
      expect(
        actions.where((a) => a == 'POST /client/cases/c1/story').length,
        1,
      );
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
      return {'id': 'c1', 'title': 'My case', 'documents': []};
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StoryReview(
          repo: repo,
          caseId: 'c1',
          korean: false,
          onOpen: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Open your case'), findsOneWidget);
    expect(find.text('No documents attached'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Reviewed story'), findsOneWidget);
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
