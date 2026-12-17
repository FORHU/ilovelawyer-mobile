import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_page.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_recorder.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class _Session extends ChangeNotifier implements SessionController {
  _Session(this.account);
  final _Account account;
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
  Future<dynamic> request(String method, String path, {Object? body}) =>
      account.request(method, path, body: body);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Clip implements VoiceRecorder {
  @override
  Stream<double> get inputLevels => const Stream.empty();
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> stop() async => Uint8List.fromList([82, 73, 70, 70]);
  @override
  Future<void> dispose() async {}
}

class _Account {
  final documents = <Json>[], messages = <Json>[], turns = <Json>[];
  final requests = <String>[];
  Json? filing;
  int writes = 0;
  bool loseResponse = false;
  Json get state => {
    'id': 'account-thread',
    'caseId': 'case-1',
    'title': 'Preparing a lease',
    'messages': messages,
    'documents': documents,
    'updatedAt': '2026-12-10',
  };
  Future<dynamic> request(String method, String url, {Object? body}) async {
    final path = Uri.parse(url).path;
    requests.add('$method $url');
    if (path == '/client/dictations') {
      expect(body, isA<DictationUpload>());
      return {'id': 'voice-1'};
    }
    if (path == '/client/dictations/voice-1') {
      return {'status': 'COMPLETED', 'text': 'A lease'};
    }
    final payload = body as Json? ?? {};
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
    if (path == '/client/conversations') {
      return method == 'GET'
          ? {
              'conversations': [state],
            }
          : state;
    }
    if (path == '/client/cases') {
      return [
        {'id': 'case-2', 'title': 'Second case'},
      ];
    }
    if (path == '/client/conversations/account-thread') return state;
    if (path.endsWith('/presign')) {
      expect(payload['contentType'], 'text/plain');
      return {'uploadUrl': 'https://storage.example.test/draft', 'key': 'key'};
    }
    if (path.endsWith('/confirm')) {
      expect(payload['key'], 'key');
      final doc = {
        'id': 'file',
        'name': payload['name'],
        'ragStatus': 'PENDING',
      };
      documents.add(doc);
      return doc;
    }
    if (path.endsWith('/turns')) {
      turns.add(payload);
      if (!messages.any((m) => m['id'] == payload['id'])) {
        messages.add({
          'id': payload['id'],
          'role': 'user',
          'text': payload['text'] ?? '',
          'documentIds': payload['documentIds'] ?? [],
          'filingPending': payload['text'] == 'Wrong case',
        });
        messages.add({
          'id': 'reply-${turns.length}',
          'role': 'assistant',
          'text': 'What would you like to prepare?',
          'suggestions': ['Prepare a letter'],
          'draft': turns.length == 1 ? 'Dear landlord,' : null,
        });
      }
      if (loseResponse) {
        loseResponse = false;
        throw StateError('Response lost after commit');
      }
      return state;
    }
    if (path.endsWith('/draft')) {
      messages.firstWhere((m) => m['id'] == 'reply-1')['draft'] =
          payload['draft'];
      return state;
    }
    if (path.endsWith('/filings')) {
      filing = payload;
      messages.firstWhere(
        (m) => m['id'] == payload['turnId'],
      )['filingPending'] = false;
      return state;
    }
    if (path.startsWith('/client/cases/case-1/intake-sources/')) {
      return {
        'id': messages.first['id'],
        'role': 'user',
        'text': 'Only the filed portion.',
        'documentIds': [],
      };
    }
    if (path.endsWith('/intake-map')) {
      return {
        'nodes': [
          {'id': 'term', 'kind': 'issue', 'label': 'Lease duration'},
          {'id': 'person', 'kind': 'person', 'label': 'Landlord'},
        ],
        'edges': [
          {'from': 'term', 'to': 'person', 'label': 'involves'},
        ],
        'sources': [
          {
            'nodeId': 'term',
            'messageId': messages.first['id'],
            'quote': 'Lease?',
          },
          {
            'nodeId': 'term',
            'documentId': 'file',
            'page': 2,
            'quote': 'Two years',
          },
        ],
      };
    }
    throw StateError('Unexpected request $method $path');
  }

  Widget page(String market, {String? id, String? caseId}) {
    final storage = DocumentsRepository(
      request: request,
      apiOrigin: Uri.parse('https://api.example.test'),
      clientWebOrigin: () => Uri.parse('https://client.example.test'),
      storageClient: () => MockClient((r) async {
        expect(r.method, 'PUT');
        expect(r.bodyBytes, [65, 66]);
        writes++;
        return http.Response('', 200);
      }),
    );
    return MaterialApp(
      theme: brandTheme(),
      locale: Locale(market == 'KR' ? 'ko' : 'en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ConversationPage(
        key: ValueKey((market, id, caseId)),
        tenant: market,
        repo: ConversationRepository(request),
        cases: CaseRepository(request),
        documents: storage,
        conversationId: id,
        caseId: caseId,
        createVoiceRecorder: _Clip.new,
        pickFiles: () async => [
          XFile.fromData(
            Uint8List.fromList([65, 66]),
            name: 'lease.txt',
            path: 'lease.txt',
          ),
        ],
      ),
    );
  }
}

void main() {
  final field = find.byKey(const Key('conversation-input'));
  final send = find.byKey(const Key('conversation-send'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.pump();
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  Future<void> post(WidgetTester t, String text) async {
    await tap(t, field);
    await t.enterText(field, text);
    expect(t.widget<TextField>(field).controller!.text, text);
    await tap(t, send);
  }

  testWidgets(
    'retry on a reopened case reuses original turn and attachment IDs',
    (tester) async {
      final account = _Account();
      account.messages.addAll([
        {
          'id': 'old',
          'role': 'user',
          'text': 'Please read this.',
          'documentIds': ['old-file'],
        },
        {
          'id': 'reply-old',
          'role': 'assistant',
          'text': 'Reply unavailable.',
          'replyToId': 'old',
          'replyNeedsRetry': true,
        },
      ]);
      await tester.pumpWidget(account.page('UK', caseId: 'case-1'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Retry reply'));
      expect(account.turns.single, {
        'id': 'old',
        'text': 'Please read this.',
        'documentIds': ['old-file'],
      });
      expect(
        account.requests,
        contains(
          'POST /client/conversations/account-thread/turns?viewCaseId=case-1',
        ),
      );
    },
  );
  testWidgets(
    'a second signed-in app resumes the account thread from My conversations',
    (t) async {
      final account = _Account();
      final first = _Session(account), second = _Session(account);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await t.pumpWidget(ClientApp(session: first, connectAccount: false));
      await t.pumpAndSettle();
      await tap(t, find.text('New case'));
      await post(t, 'Planning?');
      expect(find.text('What would you like to prepare?'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      await t.pumpWidget(ClientApp(session: second, connectAccount: false));
      await t.pumpAndSettle();
      await tap(t, find.text('My conversations'));
      await tap(t, find.text('Preparing a lease'));
      expect(find.text('Planning?'), findsOneWidget);
      await post(t, 'A correction');
      expect(account.turns, hasLength(2));
      expect(
        account.requests.where((r) => r == 'POST /client/conversations'),
        hasLength(1),
      );
    },
  );
  testWidgets(
    'dictation lets the client edit the words before sending a first turn',
    (t) async {
      final account = _Account();
      await t.pumpWidget(account.page('UK'));
      await t.tap(find.byTooltip('Add by voice'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byKey(const Key('voice-stop')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('voice-text')), 'A planned lease');
      await tap(t, find.byKey(const Key('voice-continue')));
      expect(account.turns, isEmpty);
      expect(t.widget<TextField>(field).controller!.text, 'A planned lease');
      await tap(t, send);
      expect(account.turns.single['text'], 'A planned lease');
    },
  );
  for (final market in ['UK', 'KR', 'PH']) {
    testWidgets('$market short question is an independent first turn', (
      t,
    ) async {
      final account = _Account();
      await t.pumpWidget(account.page(market));
      expect(account.requests, isEmpty);
      if (market == 'PH') {
        await tap(t, find.byTooltip('Reply language'));
        await tap(
          t,
          find.widgetWithText(CheckedPopupMenuItem<String>, 'Filipino'),
        );
        expect(find.text('Ipadala'), findsOneWidget);
      }
      await post(
        t,
        market == 'KR'
            ? '도움?'
            : market == 'PH'
            ? 'Tulong?'
            : 'Help?',
      );
      expect(
        account.turns.single['language'],
        market == 'KR'
            ? 'ko'
            : market == 'PH'
            ? 'tl'
            : 'en',
      );
      expect(find.text('What would you like to prepare?'), findsOneWidget);
      expect(account.requests, [
        'POST /client/conversations',
        'POST /client/conversations/account-thread/turns',
      ]);
    });
  }
  testWidgets(
    'file alone survives a lost turn response and reopens with its current analysis status',
    (t) async {
      final account = _Account()..loseResponse = true;
      await t.pumpWidget(account.page('UK'));
      await tap(t, find.byTooltip('Attach files'));
      expect(find.text('lease.txt'), findsOneWidget);
      await tap(t, send);
      expect(find.textContaining('Try again'), findsOneWidget);
      await tap(t, send);
      expect(account.writes, 1);
      expect(account.turns.last['id'], account.turns.first['id']);
      expect(account.turns.last.containsKey('text'), isFalse);
      expect(account.turns.last['documentIds'], ['file']);
      expect(find.text('Awaiting analysis'), findsOneWidget);
      account.documents.single['ragStatus'] = 'READY';
      await t.pumpWidget(account.page('UK', id: 'account-thread'));
      await t.pumpAndSettle();
      expect(find.text('Ready to use'), findsOneWidget);
      expect(find.text('lease.txt'), findsOneWidget);
    },
  );
  testWidgets(
    'saved case conversation reopens for a correction, draft editing, filing and map sources',
    (t) async {
      final account = _Account();
      await t.pumpWidget(account.page('UK', caseId: 'case-1'));
      await t.pumpAndSettle();
      await post(t, 'Lease?');
      await t.pumpWidget(account.page('UK', id: 'account-thread'));
      await t.pumpAndSettle();
      await tap(t, find.text('Edit draft'));
      await t.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Revised letter',
      );
      await tap(t, find.text('Save'));
      expect(find.text('Revised letter'), findsOneWidget);
      await post(t, 'Correction: two years');
      expect(
        account.messages.where((m) => m['text'] == 'Correction: two years'),
        hasLength(1),
      );
      await post(t, 'Wrong case');
      expect(account.turns.last['text'], 'Wrong case');
      final choice = find.text('Another case');
      if (choice.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          choice,
          180,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
      }
      await tap(t, choice);
      await tap(t, find.text('Second case'));
      expect(account.filing, {
        'turnId': account.turns.last['id'],
        'destination': 'existing',
        'caseId': 'case-2',
      });
      await tap(t, find.byTooltip('Case map'));
      await tap(t, find.text('List'));
      await tap(t, find.text('Lease duration'));
      expect(find.text('Involves'), findsOneWidget);
      expect(find.text('Two years'), findsOneWidget);
      expect(find.textContaining('p. 2'), findsOneWidget);
      await tap(t, find.text('Original message'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Only the filed portion.'),
        ),
        findsOneWidget,
      );
      await tap(t, find.text('Close'));
      await tap(t, find.textContaining('p. 2'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Two years'),
        ),
        findsOneWidget,
      );
    },
  );
}
