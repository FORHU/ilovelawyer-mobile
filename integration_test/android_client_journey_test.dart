import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';
import 'native_session_test.dart' show fixture, visible;

// Use the dedicated Android QA device with the host-side DocumentsUI driver.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const run = String.fromEnvironment('EVIDENCE_RUN');
  const origin = String.fromEnvironment('MOBILE_API_ORIGIN');
  const only = String.fromEnvironment('E2E_MARKET');
  for (final market in {
    'KR': 'South Korea',
    'UK': 'United Kingdom',
    'PH': 'Philippines',
  }.entries.where((m) => only.isEmpty || m.key == only)) {
    testWidgets(
      '${market.key} client signs in, creates a case, uploads and reopens its original, restores session, signs out',
      (t) async {
        expect(origin, 'http://127.0.0.1:48731');
        expect(run, isNotEmpty);
        final kr = market.key == 'KR';
        final title =
            'QA ${market.key} ${DateTime.now().millisecondsSinceEpoch}';
        final filename = 'ill-e2e-${market.key}-$run.txt';
        final payload = 'Synthetic original ${market.key} $run';
        final vault = SecureSessionVault(origin);
        await vault.clear();
        final record = await fixture(market.key);
        var session = SessionController.production();
        // The welcome's Get started, whose sheet has "Log in".
        final signIn = find.byKey(const Key('welcome-get-started'));
        Finder key(String name) => find.byKey(Key(name));
        String tr(String en, String ko) => kr ? ko : en;
        Future<void> tap(Finder finder) async {
          await visible(t, finder);
          final f = finder.first;
          if (f.hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(t.element(f), alignment: .5);
            await t.pump(const Duration(milliseconds: 400));
          }
          await t.tap(f);
          await t.pump();
          await t.pump(const Duration(milliseconds: 450));
        }

        void mark(String progress) => debugPrint('E2E ${market.key} $progress');
        try {
          await t.pumpWidget(ClientApp(session: session));
          await tap(signIn);
          await tap(key('get-started-login'));
          await tap(find.byType(DropdownButtonFormField<String>));
          await tap(find.text(market.value).last);
          expect(
            t.takeException(),
            isNull,
            reason: 'market switch must render without a Flutter exception',
          );
          await t.enterText(
            find.byType(TextFormField).first,
            record['email'] as String,
          );
          await t.enterText(
            find.byType(TextFormField).last,
            record['password'] as String,
          );
          await tap(find.byType(CheckboxListTile));
          await tap(find.byType(FilledButton).last);
          // Sign-in lands on Home, inside the four tabs.
          await visible(t, key('client-tabs'));
          expect(session.tenantCode, market.key);
          mark('sign-in');
          await tap(key('new-case-button'));
          await tap(
            find.text(
              tr('Prefer a form? Fill it in instead', '양식이 편하신가요? 양식으로 작성하기'),
            ),
          );
          await visible(t, key('case-title'));
          await t.enterText(key('case-title'), title);
          await tap(find.text(tr('Choose type of issue', '문제 유형 선택')));
          await tap(find.byType(CheckboxListTile).first);
          await tap(find.text(tr('Done', '완료')));
          if (market.key == 'UK') await tap(find.text('Scotland'));
          await tap(key('case-continue'));
          await tap(key('case-continue'));
          if (!kr) await tap(key('case-continue'));
          mark('PICK $filename');
          await tap(find.text(tr('Choose files', '파일 선택')));
          await visible(t, find.text(filename));
          mark('real file selected');
          await tap(key('case-save'));
          // The case's documents list the new file (the Recent files strip is gone).
          await visible(t, find.byKey(const ValueKey('documents-upload')));
          await visible(t, find.text(filename).first);
          await tap(find.text(filename).first);
          await visible(t, find.text(payload));
          mark('original preview matched');
          final rows = (await session.request('GET', '/client/cases') as List);
          final item = rows.singleWhere((r) => r['title'] == title);
          final id = item['id'];
          final details = await session.request('GET', '/client/cases/$id');
          expect(
            (details['documents'] as List)
                .where(
                  (d) =>
                      d['fileName'] == filename ||
                      d['name'] == filename ||
                      d['originalName'] == filename,
                )
                .length,
            1,
          );
          await t.pumpWidget(const SizedBox());
          await t.pump();
          session.dispose();
          session = SessionController.production();
          await t.pumpWidget(ClientApp(session: session));
          await visible(t, key('client-tabs'));
          await tap(key('tab-cases'));
          await visible(t, find.text(tr('Your cases', '내 사건')));
          expect(session.tenantCode, market.key);
          final search = find.byType(TextField).first;
          await t.enterText(search, title);
          await t.pump();
          await tap(find.text(title).last);
          await tap(find.text(tr('Overview', '개요')));
          await visible(t, find.text(tr('Timeline', '사건 경과')));
          await tap(find.text(tr('Documents', '자료')));
          await visible(t, find.byKey(const ValueKey('documents-upload')));
          await tap(find.text(filename).first);
          await visible(t, find.text(payload));
          mark('restored original matched');
          await t.pumpWidget(const SizedBox());
          await t.pump();
          await t.pumpWidget(ClientApp(session: session));
          await tap(find.byTooltip(tr('Sign out', '로그아웃')));
          await visible(t, signIn);
          expect(session.signedIn, false);
          expect(await vault.read(), isNull);
          mark('logout passed');
          // Android may still hold the accessibility connection used by DocumentsUI.
          // Let it disconnect before Flutter verifies the test semantics handles.
          await Future<void>.delayed(const Duration(seconds: 4));
          await t.pumpAndSettle();
        } finally {
          await t.pumpWidget(const SizedBox());
          await t.pump();
          session.dispose();
        }
      },
      timeout: const Timeout(Duration(minutes: 6)),
    );
  }
}
