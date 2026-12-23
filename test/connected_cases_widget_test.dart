import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';

class _Vault implements SessionVault {
  @override
  Future<SavedSession?> read() async => null;
  @override
  Future<void> write(SavedSession s) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  testWidgets(
    'old case links reopen filed history and accept a correction and a practical question; Questions opens the Questions step',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final turns = <String>[];
      final messages = <Map<String, dynamic>>[
        {
          'id': 'earlier',
          'role': 'user',
          'text': 'The customer paid in Leeds.',
        },
      ];
      final record = {'id': 'uk1', 'title': 'Deposit dispute', 'documents': []};
      final api = MockClient((r) async {
        final path = r.url.path;
        Object? result;
        if (path.endsWith('/native/login')) {
          result = {
            'user': {'id': 'u', 'role': 'USER'},
            'accessToken': 'access',
            'refreshToken': 'refresh',
            'tenantCode': 'UK',
            'remember': false,
          };
        } else if (path.endsWith('/cases')) {
          result = [record];
        } else if (path.endsWith('/cases/uk1')) {
          result = record;
        } else if (path.endsWith('/conversations')) {
          fail('The Interview is the case chat, not an account conversation');
        } else if (path.endsWith('/cases/uk1/messages')) {
          // As on the web, the Interview reads and writes the case's own messages.
          if (r.method == 'POST') {
            final input = jsonDecode(r.body);
            turns.add(input['text']);
            messages.add({
              'id': 'sent${turns.length}',
              'role': 'user',
              'text': input['text'],
            });
            messages.add({
              'id': 'reply${turns.length}',
              'role': 'ai',
              'text': 'Subject: April invoice',
            });
            result = {'ok': true};
          } else {
            result = {'messages': messages, 'replying': false};
          }
        } else if (path.endsWith('/cases/uk1/intake')) {
          result = {'missing': []};
        } else if (path.endsWith('/cases/uk1/questions')) {
          return http.Response('{}', 404);
        } else if (path.endsWith('/consents')) {
          result = [
            {'purpose': 'SENSITIVE_INFO', 'status': 'granted'},
          ];
        } else if (path.endsWith('/overview')) {
          result = {'timeline': []};
        } else {
          return http.Response('{}', 404);
        }
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final session = SessionController(
        api: ApiClient(origin: 'https://api.example.test', transport: api),
        vault: _Vault(),
      );
      addTearDown(session.dispose);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(ClientApp(session: session));
      await tester.pumpAndSettle();
      await session.signIn(
        tenant: 'UK',
        email: 'qa@example.test',
        password: 'fixture',
        remember: false,
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder control) async {
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      // Sign-in lands on Home, the latest case's graph, inside the four tabs.
      expect(find.byKey(const Key('home-bar')), findsOneWidget);
      final router = GoRouter.of(
        tester.element(find.byKey(const Key('client-tabs'))),
      );
      for (final path in ['/cases/uk1', '/cases/uk1?tab=chat']) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(
          find.text('The customer paid in Leeds.'),
          findsOneWidget,
          reason: path,
        );
        expect(find.byKey(const Key('chat-input')), findsOneWidget);
        expect(find.byKey(const Key('conversation-input')), findsNothing);
        expect(find.textContaining('questions left'), findsNothing);
      }
      // As on the web, the case opens on its tabbed page: the header and tabs stay, and the
      // Interview holds the case chat.
      expect(find.byKey(const Key('case-back')), findsOneWidget);
      for (final tab in ['Interview', 'Overview', 'Documents 0']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
      expect(find.text('Graph'), findsNothing);
      const correction = 'It was York. What subject should I use?';
      await tester.enterText(find.byKey(const Key('chat-input')), correction);
      await tester.pumpAndSettle();
      await tap(find.byKey(const Key('chat-send')));
      expect(turns, [correction]);
      expect(find.text('Subject: April invoice'), findsOneWidget);
      // As on the web, Questions is its own step after the story, not the case conversation.
      router.go('/cases/uk1/questions');
      await tester.pumpAndSettle();
      expect(find.byType(CaseQuestions), findsOneWidget);
      expect(find.byKey(const Key('conversation-input')), findsNothing);
      // Each tab a link names opens inside the same page, under the case header.
      for (final tab in ['overview', 'docs']) {
        router.go('/cases/uk1?tab=$tab');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('case-back')), findsOneWidget, reason: tab);
        expect(find.text('Interview'), findsOneWidget, reason: tab);
        expect(find.byKey(const Key('chat-input')), findsNothing, reason: tab);
      }
      // The graph is its own screen, the phone's one graph screen: its tab link opens it.
      router.go('/cases/uk1?tab=graph');
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/cases/uk1/graph',
      );
      expect(find.byType(CaseGraphPage), findsOneWidget);
      expect(find.byKey(const Key('overview-edit-details')), findsNothing);
      router.go('/cases/uk1?tab=overview');
      await tester.pumpAndSettle();
      // Edit is on the Case details card, after the overview, as on the web.
      await tester.scrollUntilVisible(
        find.byKey(const Key('overview-edit-details')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('case-overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const Key('overview-edit-details')), findsOneWidget);
    },
  );

  testWidgets(
    'PH case wizard creates a case, opens its Interview and retains case navigation',
    (tester) async {
      final saved = <Map<String, dynamic>>[];
      final api = MockClient((r) async {
        final path = r.url.path;
        Object? result;
        if (path == '/api/auth/native/login') {
          result = {
            'user': {'id': 'user-a', 'role': 'USER'},
            'accessToken': 'access-fixture',
            'refreshToken': 'refresh-fixture',
            'tenantCode': 'PH',
            'remember': false,
          };
        } else if (path == '/api/auth/native/logout') {
          result = {};
        } else {
          expect(r.headers['x-client-tenant'], 'PH');
          expect(r.headers['authorization'], 'Bearer access-fixture');
          if (path == '/api/client/pricing') {
            result = {
              'case': {'credits': 10},
            };
          } else if (path == '/api/client/case-areas') {
            result = [
              {'code': 'HOUSING', 'name': 'Housing'},
            ];
          } else if (path == '/api/client/cases' && r.method == 'POST') {
            final input = jsonDecode(r.body);
            expect(input['areas'], ['HOUSING']);
            expect(input['notes'], 'What happened: I paid a rental deposit.');
            result = {
              'id': 'abc-1',
              'title': input['title'],
              'notes': '',
              'where': '',
            };
            saved.add(result as Map<String, dynamic>);
          } else if (path == '/api/client/cases') {
            result = saved;
          } else if (path == '/api/client/cases/abc-1/messages') {
            // The Interview is the case's own chat, on PH as on the web.
            result = {
              'messages': [
                {
                  'id': 'reply-ph',
                  'role': 'ai',
                  'text': 'Naitala ang deposito.',
                },
              ],
              'replying': false,
            };
          } else if (path == '/api/client/cases/abc-1') {
            result = saved.single;
          } else if (path.endsWith('/overview')) {
            result = {'summary': null, 'timeline': []};
          } else if (path.endsWith('/timeline-events')) {
            result = [];
          } else {
            throw StateError('Unexpected request to $path');
          }
        }
        return http.Response(jsonEncode(result), 200);
      });
      final session = SessionController(
        api: ApiClient(origin: 'https://api.example.test', transport: api),
        vault: _Vault(),
      );
      addTearDown(session.dispose);
      // The empty case list pulses forever; reduced motion holds it still so pumpAndSettle can finish.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(ClientApp(session: session));
      await tester.pumpAndSettle();
      Future<void> act(String key) async {
        final control = find.byKey(Key(key));
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        if (control.hitTestable().evaluate().isEmpty) {
          await tester.scrollUntilVisible(control.hitTestable(), 140);
          await tester.pumpAndSettle();
        }
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      await session.signIn(
        tenant: 'PH',
        email: 'qa@example.test',
        password: 'local-fixture',
        remember: false,
      );
      await tester.pumpAndSettle();
      // No case yet: Home asks for the story.
      expect(find.byKey(const Key('home-empty')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-case-button')));
      await tester.pumpAndSettle();
      // PH starts on the story, as the web does; this case is made from the form.
      final form = find.text('Prefer a form? Fill it in instead');
      await tester.ensureVisible(form);
      await tester.pumpAndSettle();
      await tester.tap(form);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('case-title')),
        'Tenant case',
      );
      await tester.tap(find.text('Choose type of issue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Housing'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final note = find.widgetWithText(TextField, 'Tell us what happened.');
      await tester.scrollUntilVisible(
        note,
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(note);
      await tester.enterText(note, 'I paid a rental deposit.');
      await act('case-continue');
      await act('case-continue');
      await act('case-continue');
      await act('case-save');
      expect(find.text('Naitala ang deposito.'), findsOneWidget);
      expect(find.text('Tenant case'), findsOneWidget);
      expect(find.byKey(const Key('chat-input')), findsOneWidget);
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      // PH opens on its case details; the timeline follows them.
      expect(find.text('Case details'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Case timeline'),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('case-overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Case timeline'), findsOneWidget);
      await tester.tap(find.byKey(const Key('case-back')));
      await tester.pumpAndSettle();
      expect(find.text('Your cases'), findsOneWidget);
      expect(find.text('Tenant case'), findsOneWidget);
      // Every site has Find a lawyer; PH's says it's coming soon.
      expect(find.text('Find a lawyer'), findsOneWidget);
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      final account = find
          .descendant(
            of: find.byKey(const Key('account-page')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Complaint or privacy request'),
        200,
        scrollable: account,
      );
      expect(find.text('Complaint or privacy request'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('account-sign-out')),
        200,
        scrollable: account,
      );
      await act('account-sign-out');
      // Signed out, the app is back on its first run.
      expect(find.byKey(const Key('welcome-get-started')), findsOneWidget);
      expect(find.text('Tenant case'), findsNothing);
    },
  );
}
