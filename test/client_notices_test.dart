import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/notices/client_notices.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class NoticeApi extends Fake implements SessionController {
  NoticeApi(this.tenant);
  final String tenant;
  bool signed = true;
  String user = 'u1';
  final listeners = <VoidCallback>[];
  final calls = <(String, String, Object?)>[];
  Map<String, dynamic> me = {
    'role': 'USER',
    'privacyNoticeNeedsReview': false,
    'privacyNoticeCurrentVersion': null,
  };
  List<Map<String, dynamic>> notices = [];
  Object? seenError;

  @override
  bool get signedIn => signed;
  @override
  String? get tenantCode => signed ? tenant : null;
  @override
  String? get userId => signed ? user : null;
  @override
  void addListener(VoidCallback listener) => listeners.add(listener);
  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);
  void notify() {
    for (final l in [...listeners]) {
      l();
    }
  }

  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add((method, path, body));
    if (path == '/users/me') return me;
    if (path == '/users/me/ai-model-notices') return {'notices': notices};
    if (path == '/users/me/privacy-notice-seen') {
      if (seenError case final e?) throw e;
      return {'privacyNoticeNeedsReview': false};
    }
    return {};
  }

  int count(String path) => calls.where((c) => c.$2 == path).length;
}

Future<List<String>> pump(
  WidgetTester t,
  NoticeApi api, {
  String? version = 'ph-v2',
}) async {
  final opened = <String>[];
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => ClientNotices(
        session: api,
        openPath: opened.add,
        privacyVersion: (_, _) async => version,
        pollEvery: const Duration(seconds: 30),
        child: child!,
      ),
      home: const Scaffold(body: Text('home')),
    ),
  );
  await t.pump();
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  return opened;
}

void main() {
  test(
    'the bundled privacy notice versions are the ones this app shows',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(await bundledPrivacyVersion('PH', 'en'), startsWith('ph-client-'));
      expect(await bundledPrivacyVersion('UK', 'en'), startsWith('uk-client-'));
      expect(await bundledPrivacyVersion('KR', 'ko'), isNull);
    },
  );

  testWidgets(
    'a PH client sees the AI provider notice once, and again when it changes',
    (t) async {
      final api = NoticeApi('PH')
        ..notices = [
          {
            'audience': 'clients',
            'model': 'DeepSeek V3',
            'effectiveAfter': '2026-12-20T00:00:00Z',
            'active': false,
          },
          {
            'audience': 'lawyers',
            'model': 'Lawyer only',
            'effectiveAfter': '2026-12-20T00:00:00Z',
            'active': false,
          },
        ];
      final opened = await pump(t, api);
      expect(
        find.text('AI provider notice for Philippine clients'),
        findsOneWidget,
      );
      expect(
        find.textContaining('DeepSeek V3: May be enabled on or after'),
        findsOneWidget,
      );
      expect(find.textContaining('Lawyer only'), findsNothing);
      await t.tap(find.text('Read the privacy notice'));
      await t.pumpAndSettle();
      expect(opened, ['/privacy?market=PH']);

      // The same notices at the next check: nothing new.
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(api.count('/users/me/ai-model-notices'), 2);
      expect(
        find.text('AI provider notice for Philippine clients'),
        findsNothing,
      );

      api.notices = [
        {
          'audience': 'clients',
          'model': 'DeepSeek V3',
          'effectiveAfter': '2026-12-20T00:00:00Z',
          'active': true,
        },
      ];
      await t.pump(const Duration(seconds: 31));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('DeepSeek V3: Enabled.'), findsOneWidget);
      // It closes by itself.
      await t.pump(aiNoticeDuration + const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('DeepSeek V3: Enabled.'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('UK and KR clients are not asked about AI providers', (t) async {
    final api = NoticeApi('UK')
      ..notices = [
        {
          'audience': 'clients',
          'model': 'DeepSeek V3',
          'effectiveAfter': '2026-12-20T00:00:00Z',
          'active': true,
        },
      ];
    await pump(t, api);
    expect(api.count('/users/me/ai-model-notices'), 0);
    expect(
      find.text('AI provider notice for Philippine clients'),
      findsNothing,
    );
  });

  testWidgets('a changed privacy notice is shown and marked seen on dismiss', (
    t,
  ) async {
    final api = NoticeApi('UK')
      ..me = {
        'role': 'USER',
        'privacyNoticeNeedsReview': true,
        'privacyNoticeCurrentVersion': 'ph-v2',
      };
    final opened = await pump(t, api);
    expect(
      find.text('Please review the current privacy notice.'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('privacy-notice-read')));
    await t.pump();
    expect(opened, ['/privacy?market=UK']);

    api.seenError = const ApiException(500, 'down');
    await t.tap(find.byKey(const ValueKey('privacy-notice-dismiss')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('privacy-notice-error')), findsOneWidget);

    api.seenError = null;
    await t.tap(find.byKey(const ValueKey('privacy-notice-dismiss')));
    await t.pumpAndSettle();
    expect(api.calls.last.$2, '/users/me/privacy-notice-seen');
    expect(api.calls.last.$3, {'version': 'ph-v2'});
    expect(
      find.text('Please review the current privacy notice.'),
      findsNothing,
    );
  });

  testWidgets(
    'a revision this app cannot show is not asked about, and signing out hides the banner',
    (t) async {
      final api = NoticeApi('UK')
        ..me = {
          'role': 'USER',
          'privacyNoticeNeedsReview': true,
          'privacyNoticeCurrentVersion': 'uk-v9',
        };
      await pump(t, api, version: 'uk-v8');
      expect(
        find.text('Please review the current privacy notice.'),
        findsNothing,
      );

      api
        ..user = 'u2'
        ..me = {
          'role': 'USER',
          'privacyNoticeNeedsReview': true,
          'privacyNoticeCurrentVersion': 'uk-v8',
        };
      api.notify();
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        find.text('Please review the current privacy notice.'),
        findsOneWidget,
      );

      api.signed = false;
      api.notify();
      await t.pumpAndSettle();
      expect(
        find.text('Please review the current privacy notice.'),
        findsNothing,
      );
    },
  );
}
