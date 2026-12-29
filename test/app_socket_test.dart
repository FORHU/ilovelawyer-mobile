import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/app_socket.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

class FakeConnection implements LiveConnection {
  void Function()? connected, disconnected, refused;
  void Function(String, Object?)? event;
  bool started = false, disposed = false;
  @override
  void onConnect(void Function() handler) => connected = handler;
  @override
  void onDisconnect(void Function() handler) => disconnected = handler;
  @override
  void onConnectError(void Function() handler) => refused = handler;
  @override
  void onEvent(void Function(String, Object?) handler) => event = handler;
  @override
  void connect() => started = true;
  @override
  void dispose() => disposed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connects for the signed-in account and passes its events on', () async {
    String? account = 'UK/u1';
    final opened = <FakeConnection>[];
    var refreshes = 0;
    final socket = AppSocket(
      account: () => account,
      open: () => FakeConnection().also(opened.add),
      refresh: () async => refreshes++,
    );
    final events = <LiveEvent>[];
    final sub = socket.events.listen(events.add);
    socket.sync();
    expect(opened, hasLength(1));
    expect(opened.single.started, isTrue);
    expect(socket.connected, isFalse);

    opened.single.connected!();
    expect(socket.connected, isTrue);
    opened.single.event!('chat:done', {'caseId': 'c1'});
    await Future<void>.delayed(Duration.zero);
    expect(events.single.name, 'chat:done');
    expect(events.single.data, {'caseId': 'c1'});

    // The same account keeps its connection.
    socket.sync();
    expect(opened, hasLength(1));

    // A refused connection renews the token once at a time.
    opened.single.refused!();
    opened.single.refused!();
    await Future<void>.delayed(Duration.zero);
    expect(socket.connected, isFalse);
    expect(refreshes, 1);

    // Another account gets its own connection; the old one's events are dropped.
    account = 'UK/u2';
    socket.sync();
    expect(opened, hasLength(2));
    expect(opened.first.disposed, isTrue);
    opened.first.event!('chat:done', {'caseId': 'old'});
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(1));

    // Signing out closes it.
    account = null;
    socket.sync();
    expect(opened.last.disposed, isTrue);
    expect(opened, hasLength(2));

    await sub.cancel();
    socket.dispose();
  });

  test('drops the connection in the background and reconnects in front', () {
    final opened = <FakeConnection>[];
    final socket = AppSocket(
      account: () => 'KR/u1',
      open: () => FakeConnection().also(opened.add),
    )..sync();
    opened.single.connected!();
    socket.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(opened.single.disposed, isTrue);
    expect(socket.connected, isFalse);
    socket.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(opened, hasLength(2));
    expect(opened.last.started, isTrue);
    socket.dispose();
  });

  testWidgets('the case chat reloads as soon as its answer is done', (
    tester,
  ) async {
    var loads = 0;
    var replying = true;
    final repo = CaseRepository((method, path, {body}) async {
      if (method != 'GET') return {};
      if (path.endsWith('/questions') ||
          path.endsWith('/intake') ||
          path.endsWith('/lawyer-readiness')) {
        return null;
      }
      if (path.startsWith('/client/lawyer-requests')) return {'data': []};
      if (path.endsWith('/messages?account=true')) loads++;
      return {
        'replying': replying,
        'messages': [
          {
            'id': 'm1',
            'role': 'user',
            'text': 'Hi',
            'replyStatus': replying ? 'PENDING' : 'DONE',
          },
          if (!replying)
            {'id': 'a1', 'role': 'assistant', 'text': 'Hello there'},
        ],
      };
    });
    final connection = FakeConnection();
    final socket = AppSocket(account: () => 'UK/u1', open: () => connection)
      ..sync();
    connection.connected!();
    await tester.pumpWidget(
      LiveUpdates(
        socket: socket,
        child: MaterialApp(
          theme: brandTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CaseInterview(id: 'c1', repo: repo, tenant: 'UK'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final before = loads;
    expect(find.text('Hello there'), findsNothing);

    // Another case's answer changes nothing here.
    connection.event!('chat:done', {'caseId': 'other'});
    await tester.pump();
    await tester.pump();
    expect(loads, before);

    replying = false;
    connection.event!('chat:done', {'caseId': 'c1', 'messageId': 'm1'});
    await tester.pump();
    await tester.pump();
    expect(loads, before + 1);
    expect(find.text('Hello there'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    socket.dispose();
  });
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
