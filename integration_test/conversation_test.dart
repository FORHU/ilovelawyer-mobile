import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'native_session_test.dart' show fixture, visible;
import '../test/conversation_test.dart' as flow;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  flow.main();
  if (const bool.fromEnvironment('RUN_SCOPED_CONVERSATION_API')) {
    testWidgets(
      'signed-in Android reopens the web case and sends a scoped turn from an old Questions link',
      (tester) async {
        final api = Uri.parse(
          const String.fromEnvironment('MOBILE_API_ORIGIN'),
        );
        expect(api.scheme, 'http');
        expect(['127.0.0.1', '10.0.2.2'], contains(api.host));
        final record = await fixture('UK');
        final session = SessionController.production();
        try {
          await session.signIn(
            tenant: 'UK',
            email: record['email'] as String,
            password: record['password'] as String,
            remember: false,
          );
          await tester.pumpWidget(ClientApp(session: session));
          // Signed in, the app opens on Home inside the four tabs.
          final tabs = find.byKey(const Key('client-tabs'));
          await visible(tester, tabs);
          final router = GoRouter.of(tester.element(tabs));
          final path =
              '/cases/${Uri.encodeComponent(record['caseId'] as String)}';
          router.go('$path/questions');
          final input = find.byKey(const Key('conversation-input'));
          await visible(tester, input);
          await visible(
            tester,
            find.textContaining('Which subject line', findRichText: true),
          );
          const prompt =
              'Please save this for my camera repair. Can I ask the shop to itemize its invoice?';
          await tester.enterText(input, prompt);
          await tester.pump();
          await tester.tap(find.byKey(const Key('conversation-send')));
          await visible(tester, find.text(prompt, findRichText: true));
          router.go('/cases');
          await visible(tester, find.text('Your cases'));
          router.go('$path?tab=chat');
          await visible(tester, find.text(prompt, findRichText: true));
          final rows = await session.request('GET', '/client/conversations');
          final row = (rows['conversations'] as List).firstWhere(
            (item) => item['caseId'] == record['caseId'],
          );
          final history = await session.request(
            'GET',
            '/client/conversations/${row['id']}?viewCaseId=${record['caseId']}',
          );
          expect(
            (history['messages'] as List).last['text'],
            contains('Camera repair invoice'),
          );
        } finally {
          await tester.pumpWidget(const SizedBox());
          await session.signOut();
          session.dispose();
        }
      },
    );
  }
}
