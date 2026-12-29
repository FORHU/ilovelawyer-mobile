import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/notices/push_notifications.dart';

class _Messaging implements PushMessaging {
  bool allow = true;
  final topics = <String>{};
  bool deleted = false;
  final foregroundEvents = StreamController<PushData>.broadcast();
  final openedEvents = StreamController<PushData>.broadcast();
  final refresh = StreamController<String>.broadcast();
  PushData? first;
  int asks = 0;
  @override
  Future<bool> requestPermission() async {
    asks++;
    return allow;
  }

  @override
  Future<bool> permitted() async => allow;
  @override
  Future<String?> token() async => 'fcm-token-0123456789-abcdef';
  @override
  Stream<String> get tokenRefresh => refresh.stream;
  @override
  Stream<PushData> get foreground => foregroundEvents.stream;
  @override
  Stream<PushData> get opened => openedEvents.stream;
  @override
  Future<PushData?> initialMessage() async => first;
  @override
  Future<void> subscribe(String topic) async => topics.add(topic);
  @override
  Future<void> unsubscribe(String topic) async => topics.remove(topic);
  @override
  Future<void> deleteToken() async => deleted = true;
}

void main() {
  late _Messaging messaging;
  late List<String> calls;
  late List<Object?> bodies;
  (String, String)? account;
  late List<String> opened, notices;
  late int arrived;

  PushRegistrar registrar() => PushRegistrar(
    messaging: messaging,
    request: (method, path, {body}) async {
      calls.add('$method $path');
      bodies.add(body);
      return null;
    },
    account: () => account,
    locale: () => 'ko',
    onOpen: opened.add,
    onNoticesChanged: notices.add,
    onNotification: () => arrived++,
    platform: 'ANDROID',
    installationId: () async => '7f0c2a1e-6d1b-4c55-9d2e-3c7a3e2b1f00',
  );

  setUp(() {
    messaging = _Messaging();
    calls = [];
    bodies = [];
    account = ('KR', 'u1');
    opened = [];
    notices = [];
    arrived = 0;
  });

  test(
    'registers the phone for the signed-in client and their market',
    () async {
      final r = registrar();
      await r.start();
      expect(calls, ['PUT /client/push-devices']);
      expect(bodies.single, {
        'installationId': '7f0c2a1e-6d1b-4c55-9d2e-3c7a3e2b1f00',
        'token': 'fcm-token-0123456789-abcdef',
        'platform': 'ANDROID',
        'locale': 'ko',
      });
      expect(messaging.topics, {'kr-clients'});
      await r.sync();
      expect(calls.length, 1);
    },
  );

  test('registers nothing when the client turns notifications down', () async {
    messaging.allow = false;
    await registrar().start();
    expect(calls, isEmpty);
    expect(messaging.topics, isEmpty);
  });

  test('signing out removes the phone and its token', () async {
    final r = registrar();
    await r.start();
    await r.signOut();
    expect(
      calls.last,
      'DELETE /client/push-devices/7f0c2a1e-6d1b-4c55-9d2e-3c7a3e2b1f00',
    );
    expect(messaging.topics, isEmpty);
    expect(messaging.deleted, isTrue);
  });

  test('a tap opens only an app page, and only for this client', () async {
    final r = registrar();
    await r.start();
    messaging.openedEvents.add({
      'link': '/cases/c1?tab=lawyer',
      'tenant': 'KR',
      'userId': 'u1',
    });
    messaging.openedEvents.add({
      'link': 'https://evil.example',
      'tenant': 'KR',
      'userId': 'u1',
    });
    messaging.openedEvents.add({
      'link': '/cases/c2',
      'tenant': 'KR',
      'userId': 'someone-else',
    });
    await Future<void>.delayed(Duration.zero);
    expect(opened, ['/cases/c1?tab=lawyer', '/cases']);
  });

  test(
    'a notices broadcast asks for the notices again; a notice rings the bell',
    () async {
      final r = registrar();
      await r.start();
      messaging.foregroundEvents.add({
        'type': 'notices-changed',
        'kind': 'privacy',
        'tenant': 'KR',
      });
      messaging.foregroundEvents.add({
        'type': 'notices-changed',
        'kind': 'ai',
        'tenant': 'PH',
      });
      messaging.foregroundEvents.add({
        'type': 'KR_CONSULTATION_APPROVED',
        'tenant': 'KR',
        'userId': 'u1',
      });
      await Future<void>.delayed(Duration.zero);
      expect(notices, ['privacy']);
      expect(arrived, 1);
    },
  );

  test('the notification that started the app opens its page', () async {
    messaging.first = {'link': '/settings', 'tenant': 'KR', 'userId': 'u1'};
    await registrar().start();
    expect(opened, ['/settings']);
  });

  test('a build without Firebase values has no push', () {
    expect(PushConfig.fromEnvironment.complete, isFalse);
  });

  test('a no is asked once, and nothing registers at the next sync', () async {
    messaging.allow = false;
    final r = registrar();
    await r.start();
    account = ('KR', 'u2');
    await r.sync();
    expect(messaging.asks, 1);
    expect(calls, isEmpty);
  });

  test(
    'allowed later in the phone settings, the next sync registers',
    () async {
      messaging.allow = false;
      final r = registrar();
      await r.start();
      messaging.allow = true;
      account = ('KR', 'u2');
      await r.sync();
      expect(messaging.asks, 1);
      expect(calls, ['PUT /client/push-devices']);
    },
  );

  test('a session that ends without sign-out drops the token', () async {
    final r = registrar();
    await r.start();
    account = null;
    await r.sync();
    expect(messaging.deleted, isTrue);
    expect(messaging.topics, isEmpty);
  });
}
