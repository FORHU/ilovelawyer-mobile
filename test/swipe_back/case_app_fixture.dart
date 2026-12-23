import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

/// The whole app, signed in to UK with one case, uk1, and its Interview (the case chat).
/// Sign-in lands on Home; this goes on to Cases and returns the app's router.
/// Wide enough for Documents' header buttons in the tests' block-letter font.
Future<GoRouter> pumpSignedInApp(
  WidgetTester tester, {
  double width = 520,
}) async {
  tester.view.physicalSize = Size(width, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final record = {'id': 'uk1', 'title': 'Deposit dispute', 'documents': []};
  final chat = {
    'replying': false,
    'messages': [
      {'id': 'earlier', 'role': 'user', 'text': 'The customer paid in Leeds.'},
    ],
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
    } else if (path.endsWith('/cases/uk1/messages')) {
      result = chat;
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
  await tester.pumpWidget(ClientApp(session: session));
  // Signed out it opens on the welcome, whose story loop never settles.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await session.signIn(
    tenant: 'UK',
    email: 'qa@example.test',
    password: 'fixture',
    remember: false,
  );
  await tester.pumpAndSettle();
  final router = GoRouter.of(
    tester.element(find.byKey(const Key('client-tabs'))),
  );
  router.go('/cases');
  await tester.pumpAndSettle();
  expect(find.text('Your cases'), findsOneWidget);
  return router;
}

/// A drag in from the screen's left edge, as a thumb does on an iPhone.
Future<void> swipeBackFromEdge(WidgetTester tester) async {
  await tester.dragFrom(const Offset(4, 420), const Offset(320, 0));
  await tester.pumpAndSettle();
}
