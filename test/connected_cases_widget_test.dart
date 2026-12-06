import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
      expect(find.text('The AI chat is coming soon'), findsOneWidget);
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
