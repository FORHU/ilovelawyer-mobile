import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/settings/native_settings.dart';
import 'package:ilovelawyer_mobile/features/support/account_actions.dart';
import 'package:ilovelawyer_mobile/features/support/support_engine.dart';
import 'package:ilovelawyer_mobile/features/support/support_page.dart';

Map<String, dynamic> step(
  String id,
  String type, [
  Map<String, dynamic>? more,
]) => {'id': id, 'type': type, ...?more};

final content = {
  'version': 3,
  'settings': {
    'assistantName': 'Lexi',
    'greeting': 'Hi {firstName}, how can we help?',
    'responseTimeLine': 'We usually reply within one working day.',
  },
  'menu': [
    {
      'id': 'm1',
      'title': 'Payments',
      'subtitle': 'Charges and refunds',
      'flowId': 'payments',
      'enabled': true,
    },
    {'id': 'm2', 'title': 'My data', 'flowId': 'export', 'enabled': true},
    {
      'id': 'm3',
      'title': 'Something else',
      'flowId': 'person',
      'enabled': true,
    },
    {'id': 'm4', 'title': 'Hidden', 'flowId': 'person', 'enabled': false},
  ],
  'flows': {
    'payments': {
      'id': 'payments',
      'title': 'Payments',
      'triggers': ['payment', 'refund'],
      'relatedFlowIds': <String>[],
      'startStepId': 's1',
      'steps': {
        's1': step('s1', 'MESSAGE', {
          'text': 'Let me check your payments.',
          'next': {'kind': 'STEP', 'stepId': 's2'},
        }),
        's2': step('s2', 'ACTION', {
          'actionKey': 'CHECK_PAYMENT',
          'onSuccess': {'kind': 'STEP', 'stepId': 's3'},
          'onFailure': {'kind': 'TALK_TO_PERSON'},
        }),
        's3': step('s3', 'DID_THAT_HELP'),
      },
    },
    'export': {
      'id': 'export',
      'title': 'My data',
      'triggers': ['export'],
      'startStepId': 's1',
      'steps': {
        's1': step('s1', 'ACTION', {
          'actionKey': 'EXPORT_MY_DATA',
          'onSuccess': {'kind': 'END'},
          'onFailure': {'kind': 'END'},
        }),
      },
    },
    'person': {
      'id': 'person',
      'title': 'Something else',
      'triggers': <String>[],
      'startStepId': 's1',
      'steps': {
        's1': step('s1', 'MESSAGE', {
          'text': 'I can pass this to the team.',
          'next': {'kind': 'TALK_TO_PERSON'},
        }),
      },
    },
  },
};

class SupportApi extends Fake implements SessionController {
  SupportApi({this.tenant = 'UK', this.signed = true});
  final String tenant;
  bool signed;
  final calls = <(String, String, Object?)>[];
  Map<String, dynamic>? thread;
  Object? ticketError;
  bool hasPassword = false;
  List<Map<String, dynamic>> blocking = const [];
  bool signedOutCalled = false;

  @override
  bool get signedIn => signed;
  @override
  String? get tenantCode => signed ? tenant : null;

  Future<dynamic> answer(String method, String path, Object? body) async {
    calls.add((method, path, body));
    if (path.endsWith('/support/content')) return content;
    if (path == '/users/me' && method == 'GET') return {'name': 'Sam Lee'};
    if (path == '/client/support/ticket') return thread;
    if (path == '/client/support/ticket/messages') {
      final text = (body as Map)['body'];
      return thread = {
        'id': 't1',
        'status': 'OPEN',
        'unreadCount': 0,
        'messages': [
          ...?(thread?['messages'] as List?),
          {
            'id': 'm${calls.length}',
            'author': 'CLIENT',
            'body': text,
            'createdAt': '2026-12-15T09:00:00Z',
          },
        ],
      };
    }
    if (path == '/client/support/ticket/read') {
      thread = {...?thread, 'unreadCount': 0};
      return {};
    }
    if (path == '/support/tickets') {
      if (ticketError case final e?) throw e;
      return {};
    }
    if (path == '/client/support/actions/CHECK_PAYMENT') {
      return {
        'payments': [
          {
            'kind': 'CASE',
            'amount': {'amountMinor': 4900, 'currency': 'gbp'},
            'status': 'SUCCEEDED',
            'caseId': 'c1',
            'caseTitle': 'Deposit dispute',
          },
        ],
      };
    }
    if (path == '/client/support/actions/deletion-check') {
      return {
        'blocking': blocking,
        'hasPassword': hasPassword,
        'creditsRemaining': 0,
      };
    }
    return {};
  }

  @override
  Future<dynamic> request(String method, String path, {Object? body}) =>
      answer(method, path, body);

  @override
  Future<dynamic> accountRequest(
    String tenant,
    String method,
    String path, {
    Object? body,
  }) => answer(method, path, body);

  @override
  Future<BinaryDownload> download(
    String method,
    String path, {
    Object? body,
  }) async {
    calls.add((method, path, body));
    return BinaryDownload(Uint8List.fromList([1, 2, 3]), 'my-data.zip');
  }

  @override
  Future<void> signOut() async => signedOutCalled = true;

  bool called(String method, String path) =>
      calls.any((c) => c.$1 == method && c.$2 == path);
}

Widget app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  supportedLocales: const [Locale('en'), Locale('ko')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump();
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'a signed-in client picks a topic, the assistant checks payments, and the outcome is reported',
    (t) async {
      final api = SupportApi();
      final opened = <String>[];
      await t.pumpWidget(
        app(
          SupportPage(
            audience: SupportAudience.signedIn,
            tenant: 'UK',
            session: api,
            paced: false,
            openPath: opened.add,
          ),
        ),
      );
      await settle(t);
      expect(find.text('Hi Sam, how can we help?'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      await t.tap(find.byKey(const ValueKey('support-topic-m1')));
      await settle(t);
      expect(find.text('Let me check your payments.'), findsOneWidget);
      expect(
        api.called('POST', '/client/support/actions/CHECK_PAYMENT'),
        isTrue,
      );
      expect(
        find.text('Here are your payments from the last 30 days.'),
        findsOneWidget,
      );
      expect(find.text('£49.00'), findsOneWidget);
      await t.tap(find.text('Deposit dispute'));
      expect(opened, ['/cases/c1']);
      expect(find.text('Did that help?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('support-reply-0')));
      await settle(t);
      expect(find.text('Glad that helped.'), findsOneWidget);
      final outcomes = [
        for (final c in api.calls)
          if (c.$2 == '/client/support/outcomes')
            for (final e in ((c.$3 as Map)['events'] as List))
              (e as Map)['kind'],
      ];
      expect(outcomes, containsAll(['FLOW_STARTED', 'HELPED_YES']));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'typed questions are matched to topics, and the assistant shows its typing dots',
    (t) async {
      final api = SupportApi();
      await t.pumpWidget(
        app(
          SupportPage(
            audience: SupportAudience.signedIn,
            tenant: 'UK',
            session: api,
          ),
        ),
      );
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('support-input')),
        'I want a refund',
      );
      await t.tap(find.byKey(const ValueKey('support-send')));
      await t.pump();
      expect(find.text('I want a refund'), findsOneWidget);
      expect(find.byKey(const ValueKey('support-typing')), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text("These might be what you're after:"), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Payments'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'talking to a person opens a ticket, and team replies arrive while the thread is open',
    (t) async {
      final api = SupportApi();
      await t.pumpWidget(
        app(
          SupportPage(
            audience: SupportAudience.signedIn,
            tenant: 'UK',
            session: api,
            paced: false,
            pollEvery: const Duration(seconds: 8),
          ),
        ),
      );
      await settle(t);
      await t.tap(find.byKey(const ValueKey('support-topic-m3')));
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('ticket-message')),
        'My upload keeps failing',
      );
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('ticket-send')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ticket-send')));
      await settle(t);
      final sent =
          api.calls
                  .lastWhere((c) => c.$2 == '/client/support/ticket/messages')
                  .$3
              as Map;
      expect(sent['body'], 'My upload keeps failing');
      expect((sent['context'] as Map)['flowPath'], ['person']);
      expect(find.byKey(const ValueKey('team-thread')), findsOneWidget);
      expect(find.text('My upload keeps failing'), findsOneWidget);
      expect(
        find.text('We usually reply within one working day.'),
        findsOneWidget,
      );

      api.thread = {
        ...api.thread!,
        'status': 'ANSWERED',
        'unreadCount': 1,
        'messages': [
          ...(api.thread!['messages'] as List),
          {
            'id': 'a1',
            'author': 'ADMIN',
            'body': 'Try a smaller file, please.',
            'createdAt': '2026-12-15T10:00:00Z',
          },
        ],
      };
      await t.pump(const Duration(seconds: 9));
      await settle(t);
      expect(find.text('Try a smaller file, please.'), findsOneWidget);
      expect(api.called('POST', '/client/support/ticket/read'), isTrue);

      await t.enterText(
        find.byKey(const ValueKey('team-input')),
        'Thanks, that worked',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('team-send')));
      await settle(t);
      final reply =
          api.calls
                  .lastWhere((c) => c.$2 == '/client/support/ticket/messages')
                  .$3
              as Map;
      expect(reply['body'], 'Thanks, that worked');
      expect(reply.containsKey('context'), isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an open conversation shows first, with its unread replies', (
    t,
  ) async {
    final api = SupportApi()
      ..thread = {
        'id': 't1',
        'status': 'ANSWERED',
        'unreadCount': 1,
        'messages': [
          {
            'id': 'a1',
            'author': 'ADMIN',
            'body': 'We refunded you.',
            'createdAt': '2026-12-15T10:00:00Z',
          },
        ],
      };
    await t.pumpWidget(
      app(
        SupportPage(
          audience: SupportAudience.signedIn,
          tenant: 'UK',
          session: api,
          paced: false,
        ),
      ),
    );
    await settle(t);
    expect(find.text('We refunded you.'), findsOneWidget);
    expect(api.called('POST', '/client/support/ticket/read'), isTrue);
    await t.tap(find.byKey(const ValueKey('team-back')));
    await settle(t);
    expect(find.byKey(const ValueKey('support-team-card')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a client downloads their data from the chat', (t) async {
    final api = SupportApi()..hasPassword = true;
    final saved = <String>[];
    await t.pumpWidget(
      app(
        SupportPage(
          audience: SupportAudience.signedIn,
          tenant: 'UK',
          session: api,
          paced: false,
          save: (bytes, name) async {
            saved.add('$name:${bytes.length}');
            return true;
          },
        ),
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('support-topic-m2')));
    await settle(t);
    expect(
      t
          .widget<FilledButton>(find.byKey(const ValueKey('export-download')))
          .onPressed,
      isNull,
    );
    await t.enterText(
      find.byKey(const ValueKey('account-action-password')),
      'Secret1!',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('export-download')));
    await settle(t);
    final export = api.calls.lastWhere((c) => c.$2 == '/users/me/export');
    expect(export.$3, {'password': 'Secret1!'});
    expect(saved, ['my-data.zip:3']);
    expect(find.text('Your data is saved.'), findsOneWidget);
    expect(
      find.text('Is there anything else I can help with?'),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a visitor who is not signed in sends a help request', (t) async {
    final api = SupportApi(signed: false);
    await t.pumpWidget(
      app(
        SupportPage(
          audience: SupportAudience.signedOut,
          tenant: 'PH',
          session: api,
          paced: false,
        ),
      ),
    );
    await settle(t);
    expect(api.called('GET', '/support/content'), isTrue);
    expect(find.text('Hi, how can we help?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('support-topic-m3')));
    await settle(t);
    final send = find.byKey(const ValueKey('visitor-send'));
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    await t.enterText(
      find.byKey(const ValueKey('visitor-email')),
      'visitor@example.com',
    );
    await t.enterText(
      find.byKey(const ValueKey('visitor-message')),
      "I can't sign in",
    );
    await t.pump();
    await t.ensureVisible(send);
    await t.tap(send);
    await settle(t);
    final body =
        api.calls.lastWhere((c) => c.$2 == '/support/tickets').$3 as Map;
    expect(body['email'], 'visitor@example.com');
    expect(body['message'], "I can't sign in");
    expect(body['turnstileToken'], '');
    expect((body['context'] as Map)['flowPath'], ['person']);
    expect(find.byKey(const ValueKey('visitor-sent')), findsOneWidget);
    expect(api.called('POST', '/support/outcomes'), isTrue);
  });

  testWidgets(
    'a failed check or too many messages are told apart on the visitor form',
    (t) async {
      final api = SupportApi(signed: false)
        ..ticketError = const ApiException(
          400,
          'Bad request',
          code: 'CAPTCHA_FAILED',
        );
      await t.pumpWidget(
        app(ContactPage(tenant: 'UK', session: api, onHelpTopics: () {})),
      );
      await settle(t);
      expect(find.text('ilovelawyer@forhu.ai'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('visitor-email')),
        'visitor@example.com',
      );
      await t.enterText(find.byKey(const ValueKey('visitor-message')), 'Help');
      await t.pump();
      final send = find.byKey(const ValueKey('visitor-send'));
      await t.ensureVisible(send);
      await t.pumpAndSettle();
      await t.tap(send);
      await settle(t);
      expect(
        find.text(
          "We couldn't check that you're not a robot. Please try again.",
        ),
        findsOneWidget,
      );
      api.ticketError = const ApiException(429, 'Too many');
      await t.ensureVisible(send);
      await t.pumpAndSettle();
      await t.tap(send);
      await settle(t);
      expect(
        find.text(
          "That's a lot of messages. Please wait a few minutes and try again.",
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Korean clients close their account from Settings, in Korean', (
    t,
  ) async {
    final api = SupportApi(tenant: 'KR');
    await t.pumpWidget(
      app(
        NativeSettingsPage(tenant: 'KR', section: 'account', session: api),
        locale: const Locale('ko'),
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('settings-close-account')));
    await settle(t);
    expect(find.text('계정 해지'), findsWidgets);
    expect(find.text('계정을 삭제하기 전에'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('close-continue')));
    await settle(t);
    expect(find.text('계정 삭제를 예약할까요?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('close-schedule')));
    await settle(t);
    expect(api.called('DELETE', '/users/me'), isTrue);
    expect(api.signedOutCalled, isTrue);
  });

  testWidgets('an open lawyer request stops the closure and is listed', (
    t,
  ) async {
    final api = SupportApi(tenant: 'PH')
      ..blocking = [
        {
          'id': 'r1',
          'caseId': 'c9',
          'caseTitle': 'Unpaid wages',
          'status': 'ACCEPTED',
          'action': 'END',
        },
      ];
    await t.pumpWidget(app(CloseAccountPage(session: api, ko: false)));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('close-continue')));
    await settle(t);
    expect(find.byKey(const ValueKey('close-result')), findsOneWidget);
    expect(find.text('Unpaid wages'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'End'), findsOneWidget);
    expect(api.called('DELETE', '/users/me'), isFalse);
  });

  testWidgets('UK Settings points account closure to support', (t) async {
    final api = SupportApi();
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => NativeSettingsPage(
            tenant: 'UK',
            section: 'account',
            session: api,
          ),
        ),
        GoRoute(
          path: '/support',
          builder: (_, s) => Text('support ${s.uri.query}'),
        ),
      ],
    );
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await settle(t);
    expect(
      find.text(
        'Self-service account closure is currently unavailable. Contact support for help with your account.',
      ),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('settings-close-account')));
    await settle(t);
    expect(find.text('support from=/settings'), findsOneWidget);
    expect(
      api.called('GET', '/client/support/actions/deletion-check'),
      isFalse,
    );
  });
}
