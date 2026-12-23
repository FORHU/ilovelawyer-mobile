import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class _Session extends ChangeNotifier implements SessionController {
  final requests = <String>[];
  @override
  bool get signedIn => true;
  @override
  int get generation => 1;
  @override
  String get tenantCode => 'UK';
  @override
  String get userId => 'user';
  @override
  Uri get apiOrigin => Uri.parse('https://api.example.test');
  @override
  Future<dynamic> request(String method, String url, {Object? body}) async {
    final path = Uri.parse(url).path;
    requests.add('$method $path');
    if (path.startsWith('/client/conversations')) {
      fail('The account conversations page is gone: $method $path');
    }
    if (path == '/client/pricing') {
      return {
        'case': {'credits': 1},
      };
    }
    if (path == '/consents') {
      return [
        {'purpose': 'SENSITIVE_INFO', 'status': 'granted'},
      ];
    }
    final record = {'id': 'case-2', 'title': 'Second case', 'documents': []};
    if (path == '/client/cases') return [record];
    if (path == '/client/cases/case-2') return record;
    if (path == '/client/cases/case-2/messages') {
      return {'messages': [], 'replying': false};
    }
    if (path == '/client/cases/case-2/intake') return {'missing': []};
    if (path.endsWith('/overview')) return {'timeline': []};
    throw const ApiException(404, 'Not found', code: 'NOT_FOUND');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  Future<void> open(WidgetTester t, _Session session) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpWidget(ClientApp(session: session, connectAccount: false));
    await t.pumpAndSettle();
  }

  GoRouter routerOf(WidgetTester t) =>
      GoRouter.of(t.element(find.byType(Scaffold).first));

  testWidgets('New case opens the story screen, as on the web', (t) async {
    final session = _Session();
    addTearDown(session.dispose);
    await open(t, session);
    await t.tap(find.byKey(const Key('new-case-button')));
    await t.pumpAndSettle();
    expect(find.text('Type it instead'), findsOneWidget);
    expect(find.text('Prefer a form? Fill it in instead'), findsOneWidget);
  });

  testWidgets(
    'Your cases has no My conversations, and the old conversations addresses open the case list',
    (t) async {
      final session = _Session();
      addTearDown(session.dispose);
      await open(t, session);
      routerOf(t).go('/cases');
      await t.pumpAndSettle();
      expect(find.text('Your cases'), findsOneWidget);
      expect(find.text('My conversations'), findsNothing);
      for (final path in [
        '/conversations',
        '/conversations/new',
        '/conversations/abc-1',
      ]) {
        routerOf(t).go(path);
        await t.pumpAndSettle();
        expect(
          routerOf(t).routeInformationProvider.value.uri.path,
          '/cases',
          reason: path,
        );
        expect(find.text('Your cases'), findsOneWidget, reason: path);
      }
    },
  );

  testWidgets('a case’s old conversation address opens its Interview tab', (
    t,
  ) async {
    final session = _Session();
    addTearDown(session.dispose);
    await open(t, session);
    routerOf(t).go('/cases/case-2/conversation');
    await t.pumpAndSettle();
    expect(
      routerOf(t).routeInformationProvider.value.uri.path,
      '/cases/case-2',
    );
    expect(find.byType(CaseInterview), findsOneWidget);
    expect(session.requests, contains('GET /client/cases/case-2/messages'));
  });
}
