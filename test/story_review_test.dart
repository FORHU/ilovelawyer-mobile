import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/orb.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/cases/story_review.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';

Future<void> pumpFor(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 100);
  for (var waited = Duration.zero; waited < total; waited += step) {
    await tester.pump(step);
  }
}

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
        final sent = <String>[];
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
              onStoryCreated: (id, files, story) {
                created.add(id);
                sent.add(story);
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
        expect(find.text('What happened? Type it out.'), findsOneWidget);
        final picker = find.text('Attach files (optional)');
        await tester.ensureVisible(picker);
        await tester.tap(picker);
        await tester.pumpAndSettle();
        expect(find.text('sample.txt'), findsOneWidget);
        final send = find.byKey(const Key('story-send'));
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(requests, isEmpty);
        expect(created, isEmpty);
        expect(
          find.text(
            'We can’t read your story until you agree to how sensitive information is handled. You can fill in the form instead.',
          ),
          findsOneWidget,
        );
        allow = true;
        await tester.tap(send);
        await tester.pump();
        expect(find.text('Saving your story…'), findsOneWidget);
        expect(tester.widget<FilledButton>(send).onPressed, isNull);
        expect(created, isEmpty);
        pending.complete();
        await tester.pumpAndSettle();
        expect(requests, [
          {'text': text},
        ]);
        expect(created, ['saved']);
        expect(sent, [text]);
        expect(attachments, ['sample.txt']);
      },
    );
  }

  testWidgets(
    'a new story starts on the choice of talking or typing, and keeps a draft',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final drafts = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CreateCase(
            tenant: 'PH',
            initialDraft: const IntakeDraft(),
            openClient: (_) async => true,
            onCreated: (_, _) {},
            onStoryChanged: drafts.add,
            repo: CaseRepository((_, _, {body}) async => {}),
          ),
        ),
      );
      expect(find.text('What happened? Just tell us.'), findsOneWidget);
      expect(find.text('Tap to start talking'), findsOneWidget);
      expect(find.byKey(const Key('voice-start')), findsOneWidget);
      expect(find.text('Someone owes me money'), findsNothing);
      await tester.ensureVisible(find.text('More…'));
      await tester.tap(find.text('More…'));
      await tester.pump();
      await tester.ensureVisible(find.text('Someone owes me money'));
      await tester.tap(find.text('Someone owes me money'));
      await tester.pumpAndSettle();
      expect(find.text('What happened? Type it out.'), findsOneWidget);
      final send = find.byKey(const Key('story-send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
      // A tapped starter can still be swapped for another.
      expect(find.text('Not sure where to start?'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('story-text')), 'Too short');
      await tester.pump();
      expect(find.text('A sentence or two is enough'), findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('story-text')),
        'My neighbour borrowed £400 and never paid it back.',
      );
      await tester.pump();
      expect(find.text('A sentence or two is enough'), findsNothing);
      expect(find.text('Not sure where to start?'), findsNothing);
      expect(drafts.last, 'My neighbour borrowed £400 and never paid it back.');
      await tester.tap(find.byKey(const Key('story-start-over')));
      await tester.pump();
      expect(find.text('Clear your story?'), findsOneWidget);
      await tester.tap(find.text('Keep my story'));
      await tester.pump();
      expect(find.text('Clear your story?'), findsNothing);
      await tester.tap(find.byKey(const Key('story-start-over')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('story-clear')));
      await tester.pumpAndSettle();
      expect(find.text('What happened? Just tell us.'), findsOneWidget);
      expect(drafts.last, '');
    },
  );

  testWidgets(
    'the story is read with its facts popping in, then shown as understood',
    (tester) async {
      var reads = 0;
      final calls = <String>[];
      final repo = CaseRepository((method, path, {body}) async {
        calls.add('$method $path');
        if (path.endsWith('/intake')) {
          if (++reads == 1) return {'status': 'RUNNING'};
          return {
            'status': 'READY',
            'storySoFar': [
              {
                'id': 'a',
                'kind': 'FACT',
                'text': 'Your landlord kept **£820** of your deposit.',
              },
              {'id': 'b', 'kind': 'DEADLINE', 'text': 'Reply by **12 May**.'},
            ],
          };
        }
        if (path.endsWith('/story/facts')) {
          return {
            'facts': [
              {'label': 'Amount', 'value': '£820'},
              {'label': 'Date', 'value': 'March 2026'},
            ],
          };
        }
        if (path.endsWith('/questions')) {
          return {
            'status': 'OPEN',
            'messages': [
              {'id': 'm1', 'role': 'user', 'text': 'My story'},
              {
                'id': 'm2',
                'role': 'assistant',
                'text': 'When did you move out?',
              },
            ],
            'history': [],
            'total': 0,
          };
        }
        return {'id': 'c1', 'title': 'Deposit', 'documents': []};
      });
      var asked = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StoryReview(
            repo: repo,
            caseId: 'c1',
            korean: false,
            story: 'My landlord kept my deposit when I moved out.',
            onOpen: () {},
            onQuestions: () async => asked++,
            onRequestLawyer: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Understanding your story…'), findsOneWidget);
      expect(find.text('This takes a few seconds.'), findsOneWidget);
      expect(find.text('Reading what you told us'), findsOneWidget);
      // The 16 px orb reads, in place of a spinner.
      expect(find.byType(Orb), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.text('My landlord kept my deposit when I moved out.'),
        findsOneWidget,
      );
      expect(
        find.text('Saved to your cases. You can come back to it any time.'),
        findsOneWidget,
      );
      expect(find.textContaining('£820', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('March 2026', findRichText: true),
        findsNothing,
      );
      await pumpFor(tester, const Duration(milliseconds: 400));
      expect(
        find.textContaining('March 2026', findRichText: true),
        findsOneWidget,
      );
      // The reading is done before the last chip has lingered: the screen waits for it.
      await pumpFor(tester, const Duration(milliseconds: 1500));
      expect(find.text('Understanding your story…'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Here’s your story so far'), findsOneWidget);
      expect(
        find.textContaining('Your landlord kept £820', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'We’ll keep that date in front of you.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('When did you move out?'), findsOneWidget);
      expect(find.text('Request a lawyer'), findsOneWidget);
      expect(find.text('Add your proof'), findsNothing);
      await tester.tap(find.text('Start questions'));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(calls.where((c) => c.endsWith('/story/facts')).length, 1);
    },
  );

  testWidgets(
    'what we understood says a reply is being written until it arrives',
    (tester) async {
      final reply = Completer<Object?>();
      final repo = CaseRepository((method, path, {body}) async {
        if (path.endsWith('/intake')) {
          return {
            'status': 'READY',
            'storySoFar': [
              {'id': 'a', 'kind': 'FACT', 'text': 'Your deposit was kept.'},
            ],
          };
        }
        if (path.endsWith('/questions')) return reply.future;
        if (path.endsWith('/story/facts')) return {'facts': []};
        return {'id': 'c1', 'title': 'Deposit', 'documents': []};
      });
      await tester.pumpWidget(
        MaterialApp(
          home: StoryReview(
            repo: repo,
            caseId: 'c1',
            korean: false,
            story: 'My landlord kept my deposit.',
            onOpen: () {},
            onQuestions: () async {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Here’s your story so far'), findsOneWidget);
      expect(find.byKey(const Key('story-reply-loading')), findsOneWidget);
      expect(find.text('Writing a reply to your story…'), findsOneWidget);
      reply.complete({
        'status': 'OPEN',
        'messages': [
          {'id': 'm1', 'role': 'user', 'text': 'My story'},
          {'id': 'm2', 'role': 'assistant', 'text': 'I understand. When?'},
        ],
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('story-reply-loading')), findsNothing);
      expect(find.text('I understand. When?'), findsOneWidget);
    },
  );

  testWidgets('the reply status goes when the reply could not be fetched', (
    tester,
  ) async {
    final repo = CaseRepository((method, path, {body}) async {
      if (path.endsWith('/intake')) {
        return {'status': 'READY', 'storySoFar': []};
      }
      if (path.endsWith('/questions')) throw StateError('offline');
      if (path.endsWith('/story/facts')) return {'facts': []};
      return {'id': 'c1', 'title': 'Deposit', 'documents': []};
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StoryReview(
          repo: repo,
          caseId: 'c1',
          korean: false,
          story: 'My landlord kept my deposit.',
          onOpen: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('story-reply-loading')), findsOneWidget);
    // One retry after a second, then it gives up: the Questions step asks again.
    await pumpFor(tester, const Duration(seconds: 2));
    expect(find.byKey(const Key('story-reply-loading')), findsNothing);
  });

  testWidgets('a fix is sent into the case conversation and read again', (
    tester,
  ) async {
    var fixed = false, rereads = 0;
    final bodies = <Object?>[];
    final repo = CaseRepository((method, path, {body}) async {
      if (path.endsWith('/intake')) {
        // The first look after the fix finds it still being read.
        if (fixed && rereads++ == 0) return {'status': 'RUNNING'};
        return {
          'status': 'READY',
          'summary': fixed ? 'Corrected summary' : 'Original summary',
        };
      }
      if (path.endsWith('/story/facts')) return {'facts': []};
      if (path.endsWith('/questions?mode=conversation')) {
        return {'status': 'DONE', 'total': 0, 'history': []};
      }
      if (path.endsWith('/questions')) {
        return {'status': 'DONE', 'total': 0, 'history': []};
      }
      if (path == '/client/conversations') {
        expect((body as Map)['caseId'], 'c1');
        return {
          'id': 'thread',
          'caseId': 'c1',
          'documents': [],
          'messages': [],
        };
      }
      if (path == '/client/conversations/thread/turns?viewCaseId=c1') {
        bodies.add((body as Map)['text']);
        fixed = true;
        return {
          'id': 'thread',
          'caseId': 'c1',
          'documents': [],
          'messages': [],
        };
      }
      return {'id': 'c1', 'title': 'Deposit', 'documents': []};
    });
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: StoryReview(
          repo: repo,
          caseId: 'c1',
          korean: false,
          story: 'The amount withheld was wrong.',
          onOpen: () => opened = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Original summary'), findsOneWidget);
    await tester.tap(find.text('Something’s not right'));
    await tester.pumpAndSettle();
    expect(find.text('What did we get wrong?'), findsOneWidget);
    final send = find.byKey(const Key('story-send-fix'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('story-fix')),
      'It was £720, not £820.',
    );
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    await tester.pump();
    expect(bodies, ['It was £720, not £820.']);
    expect(find.text('Understanding your story…'), findsOneWidget);
    await pumpFor(tester, const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Corrected summary'), findsOneWidget);
    await tester.tap(find.text('Open your case'));
    expect(opened, isTrue);
  });

  testWidgets('a slow reading says so, and the case can be opened meanwhile', (
    tester,
  ) async {
    final repo = CaseRepository((method, path, {body}) async {
      if (path.endsWith('/intake')) return {'status': 'RUNNING'};
      if (path.endsWith('/facts')) return {'facts': []};
      return {'id': 'c1', 'title': 'My case', 'notes': 'Saved notes'};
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
    await tester.pump();
    expect(find.text('Saved notes'), findsOneWidget);
    expect(find.text('Open your case'), findsOneWidget);
    expect(find.text('Something’s not right'), findsNothing);
    await pumpFor(tester, const Duration(seconds: 46));
    expect(
      find.text(
        'This is taking longer than usual. You can carry on, and it will be on your case when it’s ready.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a story that could not be read offers proof and a fix', (
    tester,
  ) async {
    var proof = false;
    final repo = CaseRepository((method, path, {body}) async {
      if (path.endsWith('/intake')) return {'status': 'FAILED'};
      if (path.endsWith('/facts')) return {'facts': []};
      return {'id': 'c1', 'title': 'My case', 'documents': []};
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StoryReview(
          repo: repo,
          caseId: 'c1',
          korean: true,
          story: '보증금을 돌려받지 못했어요.',
          onOpen: () {},
          onEvidence: () => proof = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('이야기를 저장했습니다'), findsOneWidget);
    expect(find.text('보증금을 돌려받지 못했어요.'), findsOneWidget);
    expect(find.text('틀린 부분이 있어요'), findsOneWidget);
    await tester.tap(find.text('증거 추가하기'));
    expect(proof, isTrue);
  });
}
