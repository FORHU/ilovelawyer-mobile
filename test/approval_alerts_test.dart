import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/features/cases/client_shell.dart';
import 'package:ilovelawyer_mobile/features/notices/approval_alerts.dart';

Map<String, dynamic> alert(String id, {bool read = false, String? link}) => {
  'id': id,
  'title': 'Consultation approved $id',
  'message': 'A lawyer approved your request.',
  'link': link ?? '/cases/case-$id?tab=lawyer',
  'isRead': read,
  'createdAt': '2026-12-18T01:00:00.000Z',
};

/// A stand-in API: unread alerts for the dot, pages of alerts, and marking one read.
class FakeApi {
  final calls = <String>[];
  var rows = <Map<String, dynamic>>[];
  int pageSize = 20;
  bool fail = false;

  /// Requests that weren't what the web app sends. Checked when each test ends, because a check
  /// inside a timer's request can't use expect.
  final problems = <String>[];
  void check(bool ok, String what) {
    if (!ok) problems.add(what);
  }

  FakeApi() {
    addTearDown(() => expect(problems, isEmpty));
  }

  Future<dynamic> call(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    if (fail) throw Exception('offline');
    final uri = Uri.parse(path);
    if (method == 'PUT') {
      final id = uri.pathSegments[1];
      for (final r in rows) {
        if (r['id'] == id) r['isRead'] = true;
      }
      return null;
    }
    check(uri.path == '/notifications', uri.path);
    check(uri.queryParameters['type'] == approvalAlertType, path);
    if (uri.queryParameters['unreadOnly'] == 'true') {
      check(uri.queryParameters['limit'] == '1', path);
      final unread = rows.where((r) => r['isRead'] != true).take(1).toList();
      return {'notifications': unread, 'nextCursor': null};
    }
    check(uri.queryParameters['limit'] == '20', path);
    final cursor = uri.queryParameters['cursor'];
    final start = cursor == null
        ? 0
        : rows.indexWhere((r) => r['id'] == cursor) + 1;
    final page = rows.skip(start).take(pageSize).toList();
    return {
      'notifications': page,
      'nextCursor': page.length == pageSize && start + pageSize < rows.length
          ? page.last['id']
          : null,
    };
  }
}

void main() {
  test('only the case Lawyer tab can be opened from an alert', () {
    expect(
      approvalCaseHref('/cases/abc_1-2?tab=lawyer'),
      '/cases/abc_1-2?tab=lawyer',
    );
    for (final bad in [
      null,
      'https://evil.example/cases/a?tab=lawyer',
      '/cases/a?tab=documents',
      '/cases/a/../settings?tab=lawyer',
      '//evil.example/cases/a?tab=lawyer',
      '/cases/a?tab=lawyer&x=1',
    ]) {
      expect(approvalCaseHref(bad), isNull, reason: '$bad');
    }
  });

  test('a page reads the alerts and the next cursor', () async {
    final api = FakeApi()
      ..pageSize = 2
      ..rows = [
        alert('1'),
        alert('2', read: true),
        alert('3'),
        {'bad': 1},
      ];
    final alerts = ApprovalAlerts(api.call);
    final first = await alerts.page();
    expect(first.alerts.map((a) => a.id), ['1', '2']);
    expect(first.alerts.first.isRead, isFalse);
    expect(first.alerts.last.isRead, isTrue);
    expect(first.alerts.first.createdAt, isNotNull);
    expect(first.next, '2');
    final second = await alerts.page(cursor: first.next);
    expect(second.alerts.map((a) => a.id), ['3']);
    alerts.dispose();
  });

  testWidgets('the dot follows unread alerts for a KR client only', (
    tester,
  ) async {
    final api = FakeApi()..rows = [alert('1')];
    final alerts = ApprovalAlerts(api.call);
    addTearDown(alerts.dispose);

    alerts.sync('UK/u1', kr: false);
    await tester.pump();
    expect(alerts.account, isNull);
    expect(api.calls, isEmpty);

    alerts.sync('KR/u1', kr: true);
    await tester.pump();
    expect(alerts.unread, isTrue);

    // Read elsewhere: the next minute's check takes the dot off.
    api.rows.first['isRead'] = true;
    await tester.pump(const Duration(seconds: 59));
    expect(alerts.unread, isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(alerts.unread, isFalse);

    alerts.sync(null, kr: false);
    final before = api.calls.length;
    await tester.pump(const Duration(minutes: 3));
    expect(api.calls.length, before);
    expect(alerts.account, isNull);
  });

  testWidgets('a failed check leaves the dot as it was', (tester) async {
    final api = FakeApi()..rows = [alert('1')];
    final alerts = ApprovalAlerts(api.call);
    addTearDown(alerts.dispose);
    alerts.sync('KR/u1', kr: true);
    await tester.pump();
    api.fail = true;
    await tester.pump(const Duration(seconds: 60));
    expect(alerts.unread, isTrue);
    alerts.sync(null, kr: false);
  });

  Future<GoRouter> openApp(WidgetTester tester, ApprovalAlerts alerts) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(appBar: ClientHeader()),
        ),
        GoRoute(
          path: '/cases/:id',
          builder: (_, s) => Scaffold(
            body: Text(
              'case ${s.pathParameters['id']} ${s.uri.queryParameters['tab']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ApprovalAlertsScope(
        alerts: alerts,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('no bell for a client outside KR', (tester) async {
    final alerts = ApprovalAlerts(FakeApi().call);
    addTearDown(alerts.dispose);
    alerts.sync('PH/u1', kr: false);
    await openApp(tester, alerts);
    expect(find.byKey(const Key('approval-bell')), findsNothing);
  });

  testWidgets('pressing an alert marks it read and opens the case Lawyer tab', (
    tester,
  ) async {
    final api = FakeApi()..rows = [alert('1'), alert('2', read: true)];
    final alerts = ApprovalAlerts(api.call);
    addTearDown(alerts.dispose);
    alerts.sync('KR/u1', kr: true);
    await openApp(tester, alerts);
    expect(find.byKey(const Key('approval-bell')), findsOneWidget);
    expect(find.byKey(const Key('approval-bell-dot')), findsOneWidget);

    await tester.tap(find.byKey(const Key('approval-bell')));
    await tester.pumpAndSettle();
    expect(find.text('Consultation alerts'), findsOneWidget);
    expect(find.text('Consultation approved 1'), findsOneWidget);
    expect(find.textContaining('Unread alert'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('approval-alert-1')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('PUT /notifications/1/read'));
    expect(find.text('case case-1 lawyer'), findsOneWidget);
    expect(alerts.unread, isFalse);
    alerts.sync(null, kr: false);
  });

  testWidgets('an alert with no case link stays on the list', (tester) async {
    final api = FakeApi()
      ..rows = [alert('1', link: 'https://elsewhere.example/')];
    final alerts = ApprovalAlerts(api.call);
    addTearDown(alerts.dispose);
    alerts.sync('KR/u1', kr: true);
    await openApp(tester, alerts);
    await tester.tap(find.byKey(const Key('approval-bell')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('approval-alert-1')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('PUT /notifications/1/read'));
    expect(find.byKey(const Key('approval-alerts')), findsOneWidget);
    expect(find.textContaining('Unread alert'), findsNothing);
    alerts.sync(null, kr: false);
  });

  testWidgets('the list shows more, and a failed load can be tried again', (
    tester,
  ) async {
    final api = FakeApi()
      ..pageSize = 20
      ..rows = [for (var i = 0; i < 25; i++) alert('$i', read: true)];
    final alerts = ApprovalAlerts(api.call);
    addTearDown(alerts.dispose);
    alerts.sync('KR/u1', kr: true);
    await openApp(tester, alerts);

    api.fail = true;
    await tester.tap(find.byKey(const Key('approval-bell')));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load consultation alerts.'), findsOneWidget);
    api.fail = false;
    await tester.tap(find.byKey(const Key('approval-alerts-retry')));
    await tester.pumpAndSettle();

    final sheet = find.descendant(
      of: find.byKey(const Key('approval-alerts')),
      matching: find.byType(Scrollable),
    );
    final more = find.byKey(const Key('approval-alerts-more'));
    await tester.scrollUntilVisible(more, 200, scrollable: sheet);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('approval-alert-24')),
      200,
      scrollable: sheet,
    );
    expect(find.byKey(const Key('approval-alerts-more')), findsNothing);
    alerts.sync(null, kr: false);
  });

  testWidgets('no alerts yet says so', (tester) async {
    final alerts = ApprovalAlerts(FakeApi().call);
    addTearDown(alerts.dispose);
    alerts.sync('KR/u1', kr: true);
    await openApp(tester, alerts);
    expect(find.byKey(const Key('approval-bell-dot')), findsNothing);
    await tester.tap(find.byKey(const Key('approval-bell')));
    await tester.pumpAndSettle();
    expect(find.text('No consultation alerts yet.'), findsOneWidget);
    alerts.sync(null, kr: false);
  });
}
