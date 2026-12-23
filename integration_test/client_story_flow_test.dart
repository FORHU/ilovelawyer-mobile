import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart'
    show CaseQuestions;
import 'native_session_test.dart' show fixture;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final market in ['UK', 'KR', 'PH']) {
    testWidgets('$market native client case entry', (tester) async {
      expect(
        const String.fromEnvironment('MOBILE_API_ORIGIN'),
        'http://127.0.0.1:48731',
      );
      const only = String.fromEnvironment('E2E_MARKET');
      if (only.isNotEmpty && only != market) return;
      final account = await fixture(market);
      final session = SessionController.production();
      await session.signIn(
        tenant: market,
        email: account['email'],
        password: account['password'],
        remember: false,
      );
      Future<void> waitFor(
        bool Function() ready,
        String label, {
        int seconds = 35,
      }) async {
        final end = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(end)) {
          await tester.pump(const Duration(milliseconds: 160));
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        expect(ready(), isTrue, reason: '$market: $label');
      }

      Future<void> tap(Finder widget) async {
        await waitFor(() => widget.evaluate().isNotEmpty, 'target control');
        await Scrollable.ensureVisible(
          tester.element(widget.first),
          alignment: 0.5,
        );
        await waitFor(
          () => widget.hitTestable().evaluate().isNotEmpty,
          'target control hit-testable',
        );
        await tester.tap(widget.first);
        await tester.pump(const Duration(milliseconds: 250));
      }

      Future<Set<String>> ids() async =>
          (await session.request('GET', '/client/cases') as List)
              .map((c) => c['id'] as String)
              .toSet();
      try {
        final before = await ids();
        await tester.pumpWidget(ClientApp(session: session));
        await waitFor(
          () => find.byIcon(Icons.add).evaluate().isNotEmpty,
          'case list',
        );
        GoRouter.of(
          tester.element(find.byIcon(Icons.add).first),
        ).go(market == 'PH' ? '/cases/new?mode=form' : '/cases/new?mode=story');
        await tester.pump();
        if (market == 'PH') {
          await waitFor(
            () => find.byKey(const Key('case-title')).evaluate().isNotEmpty,
            'manual case form',
          );
          expect(find.byKey(const Key('story-text')), findsNothing);
          expect(await ids(), before);
          return;
        }
        final story = find.byKey(const Key('story-text'));
        await waitFor(() => story.evaluate().isNotEmpty, 'story editor');
        final ukCorrection =
            market == 'UK' && const bool.fromEnvironment('QA_CORRECTION');
        await tester.enterText(
          story,
          ukCorrection
              ? 'I am Alex Morgan, the tenant. My landlord Jordan Bell kept my deposit on the flat I rented in Leeds. I want it back.'
              : 'My landlord kept the fictional deposit after the tenancy ended. QA $market ${DateTime.now().millisecondsSinceEpoch}.',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tap(find.byKey(const Key('story-send')));
        final send =
            find
                .widgetWithText(FilledButton, 'Send my story')
                .evaluate()
                .isNotEmpty
            ? find.widgetWithText(FilledButton, 'Send my story')
            : find.byWidgetPredicate(
                (w) =>
                    w is FilledButton &&
                    w.child is Text &&
                    const {
                      'Send my story',
                      '이야기 보내기',
                    }.contains((w.child as Text).data),
              );
        await waitFor(() => send.evaluate().isNotEmpty, 'consent confirmation');
        if (market == 'KR' &&
            const bool.fromEnvironment('QA_KR_NOTICE_UNPUBLISHED')) {
          final unavailable = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                const {
                  'Available once the notice is published.',
                  '안내가 게시되면 이용할 수 있습니다.',
                }.contains(w.data),
          );
          await waitFor(
            () =>
                unavailable
                    .evaluate()
                    .isNotEmpty /* documented unpublished notice */ ||
                find.byType(CheckboxListTile).evaluate().isNotEmpty,
            'KR consent sheet loaded',
          );
          expect(tester.widget<FilledButton>(send.first).onPressed, isNull);
          return;
        }
        final reload = find.widgetWithText(TextButton, 'Reload');
        for (int attempt = 0; attempt < 7; attempt++) {
          await waitFor(
            () =>
                reload.evaluate().isNotEmpty ||
                tester.widget<FilledButton>(send.first).onPressed != null ||
                find
                    .byWidgetPredicate(
                      (w) =>
                          w is CheckboxListTile &&
                          w.value == false &&
                          w.onChanged != null,
                    )
                    .evaluate()
                    .isNotEmpty,
            'required consent choices',
          );
          if (reload.evaluate().isNotEmpty) {
            await tap(reload);
            continue;
          }
          if (tester.widget<FilledButton>(send.first).onPressed != null) break;
          final ungranted = find.byWidgetPredicate(
            (w) =>
                w is CheckboxListTile &&
                w.value == false &&
                w.onChanged != null,
          );
          await tap(ungranted.first);
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(tester.widget<FilledButton>(send.first).onPressed, isNotNull);
        final saveTimer = Stopwatch()..start();
        await tap(send);
        final open = find.byKey(const Key('story-open'));
        await waitFor(
          () => open.evaluate().isNotEmpty,
          'case available after processing or fallback',
          seconds: 75,
        );
        debugPrint(
          'E2E $market story send to review visible: ${saveTimer.elapsedMilliseconds} ms (UI test polling included)',
        );
        final newIds = (await ids()).difference(before);
        expect(newIds, hasLength(1));
        final router = GoRouter.of(tester.element(open.first));
        expect(
          GoRouterState.of(tester.element(open.first)).uri.path,
          '/cases/${newIds.single}/story',
        );
        if (const bool.fromEnvironment('QA_CORRECTION')) {
          final correctionAction = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                const {'Correct the story', '이야기 수정'}.contains(w.data),
          );
          await tap(correctionAction);
          final edit = find.byKey(const Key('story-correction'));
          await tester.enterText(
            edit,
            ukCorrection
                ? 'I handed over the keys on 4 May.'
                : 'Correction: the fictional deposit was returned in March.',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          final submit = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                const {'Send correction', '수정 사항 보내기'}.contains(w.data),
          );
          await tap(submit);
          await waitFor(
            () => edit.evaluate().isEmpty && open.evaluate().isNotEmpty,
            'corrected review reopens',
            seconds: 75,
          );
          expect((await ids()).difference(before), newIds);
        }
        if (ukCorrection) {
          await tap(find.text('Start questions'));
          final editor = find.descendant(
            of: find.byType(CaseQuestions),
            matching: find.byType(TextField),
          );
          await waitFor(
            () => editor.evaluate().isNotEmpty,
            'follow-up questions ready',
            seconds: 75,
          );
          final base = '/client/cases/${newIds.single}';
          final saved = await session.request('GET', base);
          expect(saved['where'], 'Leeds');
          expect(saved['ukJurisdiction'], 'England and Wales');
          final before = await session.request('GET', '$base/questions');
          expect(before['current']['detail'], isNot('place'));
          const correction =
              'I gave you the wrong name for my landlord. My landlord is Jamie Ellis, not Jordan Bell.';
          await tester.enterText(editor, correction);
          await tap(find.byTooltip('Send answer'));
          await waitFor(
            () => find.widgetWithText(Chip, correction).evaluate().isNotEmpty,
            'correction saved',
            seconds: 75,
          );
          final after = await session.request('GET', '$base/questions');
          expect(
            after['correctedDetails']['otherSide'],
            contains('Jamie Ellis'),
          );
          expect(after['current']['id'], before['current']['id']);
          expect(after['answered'], before['answered']);
          final reply = (after['history'] as List).last['reply'] as String;
          expect(reply.trim(), isNotEmpty);
          expect(find.text(reply), findsOneWidget);
          router.pop();
          await waitFor(
            () => find.textContaining('Jamie Ellis').evaluate().isNotEmpty,
            'Story Review shows corrected landlord',
            seconds: 75,
          );
        }
        if (market == 'KR' &&
            const String.fromEnvironment('QA_RECIPIENT') != '') {
          // Only a uniquely named, local synthetic lawyer may receive this test request.
          const recipient = String.fromEnvironment('QA_RECIPIENT');
          expect(recipient, startsWith('QA lawyer internalrecip-'));
          final run = const String.fromEnvironment('EVIDENCE_RUN');
          final filename = 'ill-e2e-KR-$run.txt';
          Finder label(String en, String ko) => find.byWidgetPredicate(
            (w) => w is Text && (w.data == en || w.data == ko),
          );
          Future<void> settleEnabled(Finder f) async {
            await waitFor(
              () =>
                  f.evaluate().isNotEmpty &&
                  tester.widget<FilledButton>(f.first).onPressed != null,
              'enabled ${f.toString()}',
            );
          }

          await tap(label('Start questions', '질문 시작'));
          final skip = label('I don’t know, skip', '모르겠어요, 건너뛰기');
          final evidence = find.descendant(
            of: find.byType(CaseQuestions),
            matching: label('Add your proof', '증거 추가하기'),
          );
          await waitFor(
            () => skip.evaluate().isNotEmpty,
            'first question displayed',
          );
          for (int i = 0; i < 12; i++) {
            await waitFor(
              () =>
                  skip.evaluate().isNotEmpty || evidence.evaluate().isNotEmpty,
              'question or completed interview',
            );
            if (evidence.evaluate().isNotEmpty) break;
            final skipButton = find.ancestor(
              of: skip.first,
              matching: find.byType(TextButton),
            );
            await waitFor(
              () =>
                  skipButton.evaluate().isNotEmpty &&
                  tester.widget<TextButton>(skipButton.first).onPressed != null,
              'question ready to accept a response',
            );
            final readyProgress = tester
                .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator).first,
                )
                .value;
            final questionTimer = Stopwatch()..start();
            await tap(skip);
            await waitFor(
              () =>
                  evidence.evaluate().isNotEmpty ||
                  (find.byType(LinearProgressIndicator).evaluate().isNotEmpty &&
                      (tester
                                  .widget<LinearProgressIndicator>(
                                    find.byType(LinearProgressIndicator).first,
                                  )
                                  .value ??
                              0) >
                          (readyProgress ?? 0)),
              'next question or completed interview',
            );
            debugPrint(
              'E2E KR skip to next question: ${questionTimer.elapsedMilliseconds} ms (UI test polling included)',
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tap(evidence);
          final manualProof = label('Add proof', '증거 더하기');
          await waitFor(
            () => label(
              'Helpful for your case',
              '내 사건에 도움이 될 자료',
            ).evaluate().isNotEmpty,
            'evidence loaded',
          );
          if (manualProof.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              manualProof,
              240,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tap(manualProof);
          debugPrint('E2E KR PICK $filename');
          // Files opens its page in the sheet; Browse opens the phone's picker. The sheet
          // closes once the file is staged, and the item waits on the evidence step.
          await tap(label('Files', '파일').last);
          await tap(find.byKey(const ValueKey('files-browse')));
          await waitFor(
            () => find.text(filename).evaluate().isNotEmpty,
            'staged native original',
            seconds: 120,
          );
          final confirmProof = find.byKey(const Key('proof-upload'));
          if (confirmProof.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              confirmProof,
              250,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tap(confirmProof);
          // A first upload shows "Reading your case", then goes home; the lawyer directory
          // opens for this case from there.
          final reading = find.byKey(const ValueKey('reading-skip'));
          await waitFor(
            () => reading.evaluate().isNotEmpty,
            'reading your case',
          );
          await tap(reading);
          await tester.pumpAndSettle();
          router.push(
            '/lawyers?caseId=${Uri.encodeQueryComponent(newIds.single)}',
          );
          await tester.pumpAndSettle();
          debugPrint(
            'E2E KR explicitly confirmed original and opened lawyer directory',
          );
          final search = find.byType(TextField).first;
          await waitFor(() => search.evaluate().isNotEmpty, 'lawyer directory');
          await tester.enterText(search, recipient);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          // Finder.text can also match the directory's EditableText search query.
          // Match only exact Text descendants within a result Card.
          final card = find.ancestor(
            of: find.byWidgetPredicate((w) => w is Text && w.data == recipient),
            matching: find.byType(Card),
          );
          await waitFor(
            () => card.evaluate().length == 1,
            'named synthetic recipient card',
          );
          await tap(
            find.descendant(of: card, matching: find.byType(FilledButton)),
          );
          debugPrint('E2E KR opened exact synthetic lawyer sharing screen');
          final file = find.widgetWithText(CheckboxListTile, filename);
          await waitFor(
            () => label(
              'What your lawyer sees, and when',
              '변호사가 볼 수 있는 정보와 시점',
            ).evaluate().isNotEmpty,
            'sharing preview loaded',
          );
          if (file.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              file,
              250,
              scrollable: find
                  .descendant(
                    of: find.byType(ListView).last,
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
          }
          await waitFor(
            () => file.evaluate().isNotEmpty,
            'actual uploaded file appears in sharing review',
          );
          if (!tester.widget<CheckboxListTile>(file.first).value!) {
            await tap(file);
          }
          final permissions = find.byWidgetPredicate(
            (w) =>
                w is CheckboxListTile &&
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('permission-'),
          );
          final sendRequest = find.byWidgetPredicate(
            (w) =>
                w is FilledButton &&
                w.child is Text &&
                const {
                  'Send request',
                  '상담 요청 보내기',
                }.contains((w.child as Text).data),
          );
          // Permission rows are lazy children in the real, vertically scrollable sharing view.
          for (int i = 0; i < 22; i++) {
            final remaining = permissions
                .evaluate()
                .map((e) => e.widget as CheckboxListTile)
                .where((w) => w.value == false)
                .toList();
            if (remaining.isNotEmpty) {
              await tap(find.byKey(remaining.first.key!));
            } else if (sendRequest.evaluate().isNotEmpty &&
                tester.widget<FilledButton>(sendRequest.first).onPressed !=
                    null) {
              break;
            } else {
              await tester.drag(
                find.byType(ListView).last,
                const Offset(0, -270),
              );
              await tester.pump(const Duration(milliseconds: 200));
            }
          }
          await settleEnabled(sendRequest);
          await tap(sendRequest);
          await waitFor(
            () => label('Request sent', '요청을 보냈습니다').evaluate().isNotEmpty,
            'request sent to local synthetic recipient',
          );
          final result = await session.request(
            'GET',
            '/client/cases/${newIds.single}',
          );
          expect(
            (result['documents'] as List).where((d) => d['name'] == filename),
            hasLength(1),
          );
          debugPrint(
            'E2E KR completed real questions, original upload, named synthetic consultation and same-case verification',
          );
          // Android disconnects its external DocumentsUI accessibility client asynchronously.
          await Future<void>.delayed(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          return;
        }
        await tap(open);
        await waitFor(
          () =>
              router.routerDelegate.currentConfiguration.last.matchedLocation ==
              '/cases/${newIds.single}',
          'case overview belongs to submitted case',
        );
        expect(
          (await session.request(
            'GET',
            '/client/cases/${newIds.single}',
          ))['id'],
          newIds.single,
        );
        const evidenceRun = String.fromEnvironment('EVIDENCE_RUN');
        if (market == 'UK' && evidenceRun.isNotEmpty) {
          final filename = 'ill-e2e-UK-$evidenceRun.txt';
          await tap(find.text('Add proof').first);
          debugPrint('E2E UK PICK $filename');
          await tap(find.text('Files').last);
          await tap(find.byKey(const ValueKey('files-browse')));
          await waitFor(
            () => find.text(filename).evaluate().isNotEmpty,
            'local file staged',
            seconds: 120,
          );
          await tap(find.text('Save to case'));
          await waitFor(
            () => find.text('Save to case').evaluate().isEmpty,
            'proof saved',
          );
          if (find.text('Done').evaluate().isNotEmpty) {
            await tap(find.text('Done').last);
          }
          await waitFor(
            () => find.text('Documents').evaluate().isNotEmpty,
            'overview document tab after proof save',
          );
          await tap(find.text('Documents').last);
          await waitFor(
            () => find.text(filename).evaluate().isNotEmpty,
            'document appears after list load',
          );
          await tap(find.text(filename).first);
          await waitFor(
            () => find
                .text('Synthetic original UK $evidenceRun')
                .evaluate()
                .isNotEmpty,
            'reopened original bytes',
          );
          debugPrint('E2E UK reopened exact original');
          // Android releases accessibility after the host picker driver disconnects.
          await Future<void>.delayed(const Duration(seconds: 4));
          await tester.pumpAndSettle();
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        await session.signOut();
        session.dispose();
      }
    });
  }
}
