import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_page.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_repository.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  Map<String, dynamic> conversation({String? caseId, int messages = 40}) => {
    'id': 'c1',
    'title': 'Deposit chat',
    'caseId': ?caseId,
    'messages': [
      for (var i = 0; i < messages; i++)
        {
          'id': 'm$i',
          'role': i.isEven ? 'user' : 'assistant',
          'text': 'Message number $i about the deposit and the landlord.',
        },
    ],
    'documents': <Object>[],
  };

  Future<GoRouter> open(WidgetTester tester, Map<String, dynamic> json) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<dynamic> request(String method, String path, {Object? body}) async {
      if (method == 'GET' && path.startsWith('/client/conversations/c1')) {
        return json;
      }
      throw StateError('No request expected: $method $path');
    }

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ConversationPage(
            tenant: 'UK',
            conversationId: 'c1',
            repo: ConversationRepository(request),
            cases: CaseRepository(request),
            documents: DocumentsRepository(
              request: request,
              apiOrigin: Uri.parse('https://api.example.test'),
              clientWebOrigin: () => Uri.parse('https://client.example.test'),
            ),
          ),
        ),
        GoRoute(
          path: '/cases/:id',
          builder: (_, s) => Scaffold(
            body: Text(
              'Case ${s.pathParameters['id']} ${s.uri.queryParameters['tab']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: brandTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  final bar = find.byKey(const Key('case-file-bar'));

  testWidgets(
    'a long chat keeps the case file bar in view and it opens the case',
    (tester) async {
      await open(tester, conversation(caseId: 'case-7'));
      // The chat opens at the newest message, far below where the old button sat.
      expect(find.textContaining('Message number 0 '), findsNothing);
      expect(find.textContaining('Message number 39 '), findsOneWidget);
      expect(bar.hitTestable(), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(bar.hitTestable(), findsOneWidget);
      // Only the bar opens the case now, not a second button in the list.
      expect(find.text('Open case file'), findsOneWidget);

      await tester.tap(bar);
      await tester.pumpAndSettle();
      expect(find.text('Case case-7 overview'), findsOneWidget);
    },
  );

  testWidgets('a chat with no case yet shows no bar', (tester) async {
    await open(tester, conversation(messages: 3));
    expect(bar, findsNothing);
    expect(find.text('Open case file'), findsNothing);
  });
}
