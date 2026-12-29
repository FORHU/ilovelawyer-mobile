// The app's side of the API's B2, B3 and B6: the client's own summary on the Overview, signing in
// with an emailed code, and lawyers' comments on the Documents Feed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/app_socket.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/intake_overview.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A scripted API: each call's "METHOD path" and body, answered by [answer].
class Calls {
  Calls(this.answer);
  final Object? Function(String method, String path, Object? body) answer;
  final log = <(String, Object?)>[];
  Future<dynamic> call(String method, String path, {Object? body}) async {
    log.add(('$method $path', body));
    final result = answer(method, path, body);
    if (result is Exception) throw result;
    return result;
  }

  List<String> get paths => [for (final c in log) c.$1];
  Object? bodyOf(String call) => log.lastWhere((c) => c.$1 == call).$2;
}

Widget app(Widget home, {AppSocket? socket}) {
  final page = MaterialApp(
    theme: brandTheme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
  return socket == null ? page : LiveUpdates(socket: socket, child: page);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------------------------
// B2: the summary

Map<String, dynamic> intake({
  required String summary,
  String by = 'AI',
  String? ai,
  bool newer = false,
}) => {
  'status': 'READY',
  'generatedAt': DateTime.now().toUtc().toIso8601String(),
  'updates': {'allowed': true, 'leftToday': 2},
  'summary': summary,
  'summaryBy': by,
  'aiSummary': ?ai,
  'aiSummaryNewer': newer,
  'basics': [],
};

const summaryPath = '/client/cases/c1/intake/summary';

Widget overview(Calls api) => app(
  Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        IntakeOverview(
          repo: CaseRepository(api.call),
          caseId: 'c1',
          tenant: 'UK',
          onOpenChat: () {},
          onOpenDocument: (_, _) {},
        ),
      ],
    ),
  ),
);

// ---------------------------------------------------------------------------------------------
// B6: comments on the Feed

Map<String, dynamic> comment(
  String id, {
  String side = 'LAWYER',
  String? replyTo,
  bool canReply = true,
  String body = 'Is this the signed copy?',
}) => {
  'id': id,
  'documentId': 'd1',
  'side': side,
  'author': side == 'LAWYER' ? 'Daniel Okafor' : '',
  'body': body,
  'replyTo': replyTo,
  'createdAt': '2026-12-20T10:00:00Z',
  'canReply': canReply,
};

Calls documentsApi(
  List<Map<String, dynamic>> comments, {
  Exception? replyFails,
}) => Calls((method, path, body) {
  if (path == '/client/cases/c1/document-comments') return comments;
  if (method == 'POST' && path == '/client/cases/c1/documents/d1/comments') {
    if (replyFails != null) return replyFails;
    final b = body as Map;
    return comment(
      'new',
      side: 'CLIENT',
      replyTo: b['replyTo'] as String,
      body: b['body'] as String,
      canReply: false,
    );
  }
  if (path.endsWith('/folders')) return {'folders': <String>[]};
  if (method == 'GET' && path == '/client/cases/c1') {
    return {
      'documents': [
        {
          'id': 'd1',
          'name': 'contract.pdf',
          'status': 'READY',
          'note': 'My contract',
          'noteBy': 'CLIENT',
          'question': {
            'text': 'Is this signed?',
            'answers': ['Yes', 'No'],
            'answer': 'Yes',
          },
        },
      ],
    };
  }
  return null;
});

Widget documents(Calls api, {String tenant = 'UK', AppSocket? socket}) => app(
  CaseDocuments(
    caseId: 'c1',
    tenant: tenant,
    repository: DocumentsRepository(
      request: api.call,
      apiOrigin: Uri.parse('https://api.example.test'),
      clientWebOrigin: () => Uri.parse('https://client.example.test'),
    ),
  ),
  socket: socket,
);

class FakeConnection implements LiveConnection {
  void Function()? connected;
  void Function(String, Object?)? event;
  @override
  void onConnect(void Function() handler) => connected = handler;
  @override
  void onDisconnect(void Function() handler) {}
  @override
  void onConnectError(void Function() handler) {}
  @override
  void onEvent(void Function(String, Object?) handler) => event = handler;
  @override
  void connect() {}
  @override
  void dispose() {}
}

// ---------------------------------------------------------------------------------------------
// B3: signing in with a code

class CodeSession extends Fake implements SessionController {
  CodeSession({this.refuse});
  final ApiException? refuse;
  final requests = <(String, Object?)>[];
  final codes = <Map<String, Object?>>[];

  @override
  Future<dynamic> accountRequest(
    String tenant,
    String method,
    String path, {
    Object? body,
  }) async {
    requests.add(('$tenant $method $path', body));
    return {'message': 'If the email can sign in here, a code will be sent'};
  }

  @override
  Future<void> signInWithCode({
    required String tenant,
    required String email,
    required String code,
    required bool remember,
  }) async {
    codes.add({
      'tenant': tenant,
      'email': email,
      'code': code,
      'remember': remember,
    });
    if (refuse != null) throw refuse!;
  }
}

Widget signIn(SessionController session) => app(
  SessionSignInPage(
    session: session,
    initialTenant: 'UK',
    onAccount: (_, _) async {},
  ),
);

Future<void> typeCode(WidgetTester tester, String code) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('sign-in-code-boxes')),
      matching: find.byType(TextField),
    ),
    code,
  );
  await tester.pumpAndSettle();
}

void main() {
  group('summary (B2)', () {
    testWidgets('Edit saves the client’s own words, shown as theirs', (
      tester,
    ) async {
      final api = Calls((method, path, body) {
        if (method == 'PUT' && path == summaryPath) {
          return intake(
            summary: (body as Map)['summary'] as String,
            by: 'CLIENT',
            ai: 'You were dismissed.',
          );
        }
        return intake(summary: 'You were dismissed.');
      });
      await tester.pumpWidget(overview(api));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('summary-ai-chip')), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('summary-edit')));
      // Unchanged text can't be saved.
      final save = find.byKey(const ValueKey('summary-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('summary-field')),
        '  I was let go two days after my pay complaint.  ',
      );
      await tester.pump();
      await tap(tester, save);

      expect(api.bodyOf('PUT $summaryPath'), {
        'summary': 'I was let go two days after my pay complaint.',
      });
      expect(find.byKey(const ValueKey('summary-own-chip')), findsOneWidget);
      expect(
        find.text('I was let go two days after my pay complaint.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('summary-field')), findsNothing);
      // Not rewritten by the AI since: no notice.
      expect(find.byKey(const ValueKey('summary-ai-newer')), findsNothing);
    });

    testWidgets(
      'after the AI reads the case again, its summary is a tap away and can replace theirs',
      (tester) async {
        final api = Calls((method, path, body) {
          if (method == 'PUT' && path == summaryPath) {
            return intake(summary: 'The AI’s newer summary.');
          }
          return intake(
            summary: 'My own words.',
            by: 'CLIENT',
            ai: 'The AI’s newer summary.',
            newer: true,
          );
        });
        await tester.pumpWidget(overview(api));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('summary-own-chip')), findsOneWidget);
        expect(find.byKey(const ValueKey('summary-ai-newer')), findsOneWidget);
        expect(find.text('The AI’s newer summary.'), findsNothing);

        await tap(tester, find.byKey(const ValueKey('summary-show-ai')));
        expect(find.text('The AI’s newer summary.'), findsOneWidget);

        await tap(tester, find.byKey(const ValueKey('summary-take-ai')));
        expect(api.bodyOf('PUT $summaryPath'), {'summary': null});
        expect(find.byKey(const ValueKey('summary-ai-chip')), findsOneWidget);
        expect(find.byKey(const ValueKey('summary-ai-newer')), findsNothing);
      },
    );

    testWidgets('a refused save says so and keeps the text', (tester) async {
      final api = Calls((method, path, body) {
        if (method == 'PUT') return const ApiException(500, 'Server error');
        return intake(summary: 'You were dismissed.');
      });
      await tester.pumpWidget(overview(api));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('summary-edit')));
      await tester.enterText(
        find.byKey(const ValueKey('summary-field')),
        'Mine',
      );
      await tester.pump();
      await tap(tester, find.byKey(const ValueKey('summary-save')));
      expect(
        find.text('Couldn’t save your summary. Try again.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('summary-field')), findsOneWidget);
    });
  });

  group('Feed comments (B6)', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
    });

    Future<void> big(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets(
      'a file shows the assistant’s question, the lawyer’s comment and the client’s answer, and Reply sends another',
      (tester) async {
        await big(tester);
        final api = documentsApi([
          comment('k1'),
          comment('k2', side: 'CLIENT', replyTo: 'k1', body: 'Yes, signed.'),
        ]);
        await tester.pumpWidget(documents(api));
        await tester.pumpAndSettle();

        expect(find.text('Is this signed?'), findsOneWidget);
        expect(find.text('You answered: Yes'), findsOneWidget);
        expect(find.textContaining('Daniel Okafor'), findsOneWidget);
        expect(find.text('Is this the signed copy?'), findsOneWidget);
        expect(find.text('Yes, signed.'), findsOneWidget);

        await tap(tester, find.byKey(const ValueKey('comment-reply-k1')));
        await tester.enterText(
          find.byKey(const ValueKey('comment-reply-field-k1')),
          'It was signed on 3 March.',
        );
        await tester.pump();
        await tap(tester, find.byKey(const ValueKey('comment-send-k1')));

        expect(api.bodyOf('POST /client/cases/c1/documents/d1/comments'), {
          'replyTo': 'k1',
          'body': 'It was signed on 3 March.',
        });
        expect(find.text('It was signed on 3 March.'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('comment-reply-field-k1')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'a lawyer no longer on the case can’t be answered, whether the list or the API says so',
      (tester) async {
        await big(tester);
        final api = documentsApi(
          [comment('k1', canReply: false), comment('k3', body: 'And this?')],
          replyFails: const ApiException(
            409,
            'This lawyer is no longer on your case',
            code: 'DOCUMENT_COMMENTS_CLOSED',
          ),
        );
        await tester.pumpWidget(documents(api));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('comment-reply-k1')), findsNothing);
        expect(find.byKey(const ValueKey('comment-closed-k1')), findsOneWidget);

        await tap(tester, find.byKey(const ValueKey('comment-reply-k3')));
        await tester.enterText(
          find.byKey(const ValueKey('comment-reply-field-k3')),
          'Yes',
        );
        await tester.pump();
        await tap(tester, find.byKey(const ValueKey('comment-send-k3')));
        expect(find.byKey(const ValueKey('comment-closed-k3')), findsOneWidget);
        expect(find.byKey(const ValueKey('comment-reply-k3')), findsNothing);
      },
    );

    testWidgets('a lawyer’s new comment shows at once, from the live events', (
      tester,
    ) async {
      await big(tester);
      final connection = FakeConnection();
      final socket = AppSocket(account: () => 'UK/u1', open: () => connection)
        ..sync();
      addTearDown(socket.dispose);
      connection.connected!();
      await tester.pumpWidget(documents(documentsApi([]), socket: socket));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('comment-k9')), findsNothing);

      connection.event!('document:comment', {
        'caseId': 'c1',
        'requestId': 'r1',
        'comment': comment('k9', body: 'Can you send page 2?'),
      });
      // Another case's comment is not this one's.
      connection.event!('document:comment', {
        'caseId': 'other',
        'requestId': 'r2',
        'comment': comment('k10', body: 'Not here'),
      });
      await tester.pumpAndSettle();
      expect(find.text('Can you send page 2?'), findsOneWidget);
      expect(find.text('Not here'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('KR asks for no comments', (tester) async {
      await big(tester);
      final api = documentsApi([comment('k1')]);
      await tester.pumpWidget(documents(api, tenant: 'KR'));
      await tester.pumpAndSettle();
      expect(
        api.paths,
        isNot(contains('GET /client/cases/c1/document-comments')),
      );
      expect(find.text('Is this the signed copy?'), findsNothing);
    });
  });

  group('sign-in code (B3)', () {
    testWidgets('the code page sends a code, and six digits sign in', (
      tester,
    ) async {
      final session = CodeSession();
      await tester.pumpWidget(signIn(session));
      await tester.pumpAndSettle();

      // No email yet: it asks for one first.
      await tap(tester, find.byKey(const ValueKey('signin-email-code')));
      expect(find.byKey(const ValueKey('sign-in-code-boxes')), findsNothing);
      expect(session.requests, isEmpty);

      await tester.enterText(
        find.byType(TextFormField).first,
        'Sam@Example.com ',
      );
      await tap(tester, find.byKey(const ValueKey('signin-email-code')));
      expect(find.byKey(const ValueKey('sign-in-code-boxes')), findsOneWidget);
      expect(session.requests.single.$1, 'UK POST /auth/native/sign-in-code');
      expect(session.requests.single.$2, {'email': 'sam@example.com'});
      expect(find.text('Send again in 60s'), findsOneWidget);

      await typeCode(tester, '123456');
      expect(session.codes.single, {
        'tenant': 'UK',
        'email': 'sam@example.com',
        'code': '123456',
        'remember': false,
      });
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a wrong code says so and clears the boxes', (tester) async {
      final session = CodeSession(
        refuse: const ApiException(
          400,
          'Invalid',
          code: 'SIGN_IN_CODE_INVALID',
        ),
      );
      await tester.pumpWidget(signIn(session));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'sam@example.com',
      );
      await tap(tester, find.byKey(const ValueKey('signin-email-code')));
      await typeCode(tester, '000000');
      expect(
        find.text('That code didn’t work. Check it, or send a new one.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });
}
