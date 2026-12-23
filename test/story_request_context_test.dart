import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/features/lawyers/lawyers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';

void main() {
  testWidgets('both building actions preserve the new case in the app router', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(560, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final cases = [
      for (final id in ['older', 'new-case'])
        {'id': id, 'title': id, 'documents': []},
    ];
    final transport = MockClient((r) async {
      final p = r.url.path;
      requests.add('${r.method} ${r.url.path}?${r.url.query}');
      final Object response = switch (p) {
        '/api/auth/native/login' => {
          'user': {'id': 'client', 'role': 'USER'},
          'accessToken': 'synthetic',
          'refreshToken': 'synthetic',
          'tenantCode': 'UK',
          'remember': false,
        },
        '/api/client/pricing' => {
          'case': {'credits': 10},
        },
        '/api/client/cases' => cases,
        '/api/client/case-areas' => [],
        '/api/client/cases/new-case' => cases.last,
        '/api/client/cases/new-case/story/facts' => {'facts': []},
        '/api/client/cases/new-case/intake' => {
          'status': 'READY',
          'summary': 'Saved story',
          'timeline': [],
        },
        '/api/client/cases/new-case/questions' => {
          'total': 1,
          'status': 'OPEN',
          'history': [],
          'current': {'id': 'q', 'question': 'What happened next?'},
        },
        '/api/client/conversations' => {
          'id': 'thread',
          'caseId': 'new-case',
          'messages': [],
          'documents': [],
        },
        '/api/client/cases/new-case/questions/skip' => {
          'total': 1,
          'status': 'DONE',
          'skipped': 1,
          'history': [],
        },
        '/api/client/cases/new-case/evidence/drafts' => [
          {'id': 'pending', 'name': 'screenshot.png'},
        ],
        '/api/client/cases/new-case/evidence-suggestions' => {
          'suggestions': [],
        },
        '/api/client/cases/new-case/overview' => {
          'summary': 'Current overview',
          'timeline': [],
        },
        '/api/client/lawyers' => {
          'data': [
            {'id': 'lawyer-a', 'name': 'Taylor', 'available': true},
          ],
          'total': 1,
        },
        '/api/client/lawyer-requests/eligibility' => {'eligible': true},
        '/api/client/lawyer-requests/consent' => {
          'version': 'v4',
          'workflow': 'DIRECT',
          'consentText': 'Review',
        },
        '/api/client/cases/new-case/consultation-preview' => {
          'summary': 'Current legal summary',
          'summaryVersion': 'v1',
          'documents': [],
        },
        _ => {},
      };
      return http.Response(jsonEncode(response), 200);
    });
    final session = SessionController(
      api: ApiClient(origin: 'https://api.example.test', transport: transport),
      vault: _TransientVault(),
    );
    addTearDown(session.dispose);
    await session.signIn(
      tenant: 'UK',
      email: 'client@example.test',
      password: 'synthetic',
      remember: false,
    );
    await tester.pumpWidget(ClientApp(session: session));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    router.go('/cases/new-case/story');
    await tester.pumpAndSettle();
    expect(find.text('Here’s your story so far'), findsOneWidget);
    await tester.tap(find.text('Start questions'));
    await tester.pumpAndSettle();
    // The Questions step, as on the web: one question at a time, not the case conversation.
    expect(find.text('What happened next?'), findsOneWidget);
    expect(find.byKey(const Key('conversation-input')), findsNothing);
    router.pop();
    await tester.pumpAndSettle();
    // A story that was understood leaves proof to the case; its evidence page is the same route.
    router.push('/cases/new-case/evidence');
    await tester.pumpAndSettle();
    expect(find.text('screenshot.png'), findsOneWidget);
    // A screenshot's card, open as the first to explain, offers to find the original email.
    expect(find.text('Find the original email'), findsOneWidget);
    await tester.tap(find.byKey(const Key('proof-skip')));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/cases/new-case?tab=overview',
    );
    expect(
      requests.where(
        (call) => call.contains('/confirm') || call.contains('/evidence/done'),
      ),
      isEmpty,
    );
    router.go('/cases/new-case/story');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-open')));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/cases/new-case?tab=overview',
    );
    router.go('/cases/new-case/story');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-request-lawyer')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LawyersPage>(find.byType(LawyersPage)).caseId,
      'new-case',
    );
    final request = find.widgetWithText(FilledButton, 'Request a lawyer');
    await tester.ensureVisible(request);
    await tester.tap(request);
    await tester.pumpAndSettle();
    expect(find.text('Current legal summary'), findsOneWidget);
    expect(
      requests,
      contains('GET /api/client/lawyer-requests/eligibility?caseId=new-case'),
    );
    expect(requests, isNot(contains('POST /api/client/lawyer-requests?')));
  });
  for (final listed in [true, false]) {
    testWidgets('explicit saved case stays in scope when listed=$listed', (
      tester,
    ) async {
      final calls = <String>[];
      Future<dynamic> request(
        String method,
        String path, {
        Object? body,
      }) async {
        calls.add('$method $path');
        if (path == '/client/cases') {
          return <Map<String, dynamic>>[
            {'id': 'older', 'title': 'Different case'},
            if (listed) {'id': 'new-case', 'title': 'Newly saved story'},
          ];
        }
        if (path == '/client/cases/new-case') {
          return <String, dynamic>{
            'id': 'new-case',
            'title': 'Newly saved story',
          };
        }
        if (path.contains('/eligibility?')) return {'eligible': true};
        if (path.endsWith('/consultation-preview')) {
          return <String, dynamic>{
            'summary': path.contains('/older/')
                ? 'Different summary'
                : 'New story summary',
            'summaryVersion': 'v1',
            'documents': <Map<String, dynamic>>[],
          };
        }
        if (path.contains('/consent?')) {
          return <String, dynamic>{
            'version': 'v4',
            'workflow': 'DIRECT',
            'consentText': 'Review the request.',
          };
        }
        throw StateError('Unexpected route $method $path');
      }

      await tester.pumpWidget(
        MaterialApp(
          home: ConsultationRequestPage(
            request: request,
            tenant: 'UK',
            caseId: 'new-case',
            lawyer: {'id': 'lawyer-a', 'name': 'Taylor'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, contains('GET /client/cases'));
      expect(
        calls.where(
          (item) =>
              item.contains('caseId=older') || item.contains('/cases/older/'),
        ),
        isEmpty,
        reason: 'An explicit case must not silently resolve to another one.',
      );
      expect(find.text('Different summary'), findsNothing);
      expect(calls.where((item) => item.startsWith('POST ')), isEmpty);
      if (listed) {
        expect(
          calls,
          contains('GET /client/cases/new-case/consultation-preview'),
        );
        expect(find.text('New story summary'), findsOneWidget);
      }
    });
  }
}

class _TransientVault implements SessionVault {
  @override
  Future<SavedSession?> read() async => null;
  @override
  Future<void> write(SavedSession session) async {}
  @override
  Future<void> clear() async {}
}
