import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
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
        await waitFor(() => widget.evaluate().isNotEmpty, widget.toString());
        await tester.ensureVisible(widget.first);
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 4),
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
        await tap(find.byIcon(Icons.add));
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
        await tester.enterText(
          story,
          'My landlord kept the fictional deposit after the tenancy ended. QA $market ${DateTime.now().millisecondsSinceEpoch}.',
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
        await tap(send);
        final open = find.byKey(const Key('story-open'));
        await waitFor(
          () => open.evaluate().isNotEmpty,
          'case available after processing or fallback',
          seconds: 75,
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
            'Correction: the fictional deposit was returned in March.',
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
          await tap(find.text('Documents').last);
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
