import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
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
    'old case and Questions links reopen filed history and accept a correction and a practical question',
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
      Map<String, dynamic> thread() => {
        'id': 'owned-thread',
        'caseId': 'uk1',
        'title': 'Deposit dispute',
        'documents': [],
        'messages': messages,
      };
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
          expect(jsonDecode(r.body)['caseId'], 'uk1');
          result = thread();
        } else if (path.endsWith('/owned-thread/turns')) {
          expect(r.url.queryParameters['viewCaseId'], 'uk1');
          final input = jsonDecode(r.body);
          turns.add(input['text']);
          messages.add({
            'id': input['id'],
            'role': 'user',
            'text': input['text'],
          });
          messages.add({
            'id': 'reply',
            'role': 'assistant',
            'text': 'Subject: April invoice',
          });
          result = thread();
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

      final router = GoRouter.of(tester.element(find.text('Your cases')));
      for (final path in [
        '/cases/uk1',
        '/cases/uk1?tab=chat',
        '/cases/uk1/questions',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(
          find.text('The customer paid in Leeds.'),
          findsOneWidget,
          reason: path,
        );
        expect(find.byKey(const Key('conversation-input')), findsOneWidget);
        expect(find.textContaining('questions left'), findsNothing);
      }
      const correction = 'It was York. What subject should I use?';
      await tester.enterText(
        find.byKey(const Key('conversation-input')),
        correction,
      );
      await tester.pumpAndSettle();
      await tap(find.byKey(const Key('conversation-send')));
      expect(turns, [correction]);
      expect(find.text('Subject: April invoice'), findsOneWidget);
    },
  );

  testWidgets(
    'PH case wizard creates a case, opens its conversation and retains case navigation',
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
          } else if (path == '/api/client/conversations' &&
              r.method == 'POST') {
            expect(jsonDecode(r.body)['caseId'], 'abc-1');
            result = {
              'id': 'ph-thread',
              'caseId': 'abc-1',
              'title': 'Tenant case',
              'documents': [],
              'messages': [
                {
                  'id': 'reply-ph',
                  'role': 'assistant',
                  'text': 'Naitala ang deposito.',
                },
              ],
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
      expect(find.text('Your cases'), findsOneWidget);
      await tester.tap(find.text('New case'));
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
      await tester.tap(find.text('Open case file'));
      await tester.pumpAndSettle();
      expect(find.text('Case timeline'), findsOneWidget);
      await tester.tap(find.byKey(const Key('case-back')));
      await tester.pumpAndSettle();
      expect(find.text('Your cases'), findsOneWidget);
      expect(find.text('Tenant case'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Complaint or privacy request'), findsOneWidget);
      expect(find.text('Find a lawyer'), findsNothing);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('web-start')), findsOneWidget);
      expect(find.text('Tenant case'), findsNothing);
    },
  );
}
