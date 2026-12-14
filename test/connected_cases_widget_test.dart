import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/cases/after_answer.dart';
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
    'a location saved during Questions reaches the UK case and Interview on return',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var started = false, answered = false, outside = false;
      const terms = {
        'id': 'terms',
        'question': 'How much was the deposit?',
        'chips': [],
      };
      const goal = {
        'id': 'goal',
        'question': 'What outcome do you want?',
        'chips': [],
      };
      Map<String, dynamic> caseRecord() => {
        'id': 'uk1',
        'title': 'Deposit dispute',
        'documents': [],
        'where': started && !outside ? 'Leeds' : '',
        'ukJurisdiction': started && !outside ? 'England and Wales' : null,
        'outsideUk': outside,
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
          result = [caseRecord()];
        } else if (path.endsWith('/cases/uk1')) {
          result = caseRecord();
        } else if (path.endsWith('/questions') ||
            path.endsWith('/questions/answer')) {
          if (r.method == 'POST') started = true;
          if (path.endsWith('/answer')) answered = true;
          result = {
            'status': 'OPEN',
            'total': 2,
            'answered': answered ? 1 : 0,
            'skipped': 0,
            'current': answered ? goal : terms,
            'history': [
              if (answered) {...terms, 'answer': '£700', 'value': '£700'},
            ],
          };
        } else if (path.endsWith('/messages')) {
          result = {
            'messages': [
              {
                'id': 'prior',
                'role': 'ai',
                'text': 'Where was the tenancy?',
                'suggestions': ukParts,
              },
            ],
          };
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

      await tap(find.text('Deposit dispute'));
      expect(find.byType(PlacePicker), findsOneWidget);
      await tap(find.text('2 questions left to finish your case.'));
      expect(find.text('How much was the deposit?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '£700');
      await tap(find.byTooltip('Send answer'));
      await tap(find.text('Case details'));
      await tap(find.text('Case overview'));
      expect(find.text('Timeline'), findsOneWidget);
      expect(find.textContaining('Leeds, England and Wales'), findsOneWidget);
      expect(find.text('1 question left to finish your case.'), findsOneWidget);
      await tap(find.text('Interview'));
      expect(find.byType(PlacePicker), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Scotland'), findsNothing);
      outside = true;
      await tap(find.text('1 question left to finish your case.'));
      await tap(find.text('Your case'));
      expect(find.textContaining('Outside the UK'), findsOneWidget);
      expect(find.byType(PlacePicker), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Scotland'), findsNothing);
    },
  );

  testWidgets(
    'PH case wizard creates a case, renders interview availability and retains case navigation',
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
            result = {'messages': [{'id': 'reply-ph', 'role': 'ai', 'text': 'Naitala ang deposito.'}]};
          } else if (path == '/api/client/cases/abc-1/questions') {
            result = {'status': 'DONE', 'total': 0};
          } else if (path == '/api/client/cases/abc-1') {
            result = saved.single;
          } else if (path.endsWith('/overview')) {
            result = {'summary': null, 'timeline': []};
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
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Timeline'), findsOneWidget);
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
