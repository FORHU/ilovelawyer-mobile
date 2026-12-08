import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';

final origin = Uri.parse('https://api.example.test/api');
XFile sample() => XFile.fromData(
  Uint8List.fromList([10, 20]),
  name: 'bank.txt',
  path: 'bank.txt',
  mimeType: 'text/plain',
);
Future<void> upload(
  DocumentsRepository repository,
  PendingEvidence item,
  UploadControl control,
) => repository.upload(
  'case1',
  item,
  control,
  progress: (_, _) {},
  confirming: () {},
);
void main() {
  testWidgets(
    'repeated picker paths share a pending upload and same-name files stay distinct',
    (tester) async {
      XFile file(String directory, int byte) => XFile.fromData(
        Uint8List.fromList([byte]),
        path: '/$directory/bank.txt',
        name: 'bank.txt',
      );
      final lostConfirmation = Completer<void>();
      final overlappingPick = Completer<List<XFile>>();
      final registered = <String, Map<String, dynamic>>{};
      final confirmations = <String>[];
      final uploaded = <int>[];
      var grants = 0, picks = 0;
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => origin,
        storageClient: () => MockClient((request) async {
          uploaded.add(request.bodyBytes.single);
          return http.Response('', 200);
        }),
        request: (method, path, {body}) async {
          if (path.endsWith('/folders')) return {'folders': []};
          if (path.endsWith('/presign')) {
            return {
              'key': 'key-${++grants}',
              'uploadUrl': 'https://storage.example.test/put',
            };
          }
          if (method == 'GET') return {'documents': registered.values.toList()};
          final key = (body as Map)['key'] as String;
          confirmations.add(key);
          if (registered.containsKey(key)) {
            throw StateError('Upload grant already consumed');
          }
          final doc = registered[key] = {
            'id': key,
            'name': 'bank.txt',
            'status': 'READY',
          };
          if (confirmations.length == 1) await lostConfirmation.future;
          return doc;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDocuments(
            caseId: 'c1',
            repository: repo,
            pickFiles: () async => ++picks == 1
                ? [file('a', 10), file('a', 10), file('b', 20)]
                : await overlappingPick.future,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add files'));
      await tester.pump();
      expect(confirmations, ['key-1']);
      await tester.tap(find.text('Add files'));
      await tester.pump();
      lostConfirmation.completeError(StateError('Lost acknowledgement'));
      await tester.pumpAndSettle();
      overlappingPick.complete([file('a', 10), file('b', 20)]);
      await tester.pumpAndSettle();
      expect(uploaded, [10, 20]);
      await tester.tap(find.byTooltip('Retry upload'));
      await tester.pumpAndSettle();
      expect(grants, 2);
      expect(uploaded, [10, 20]);
      expect(confirmations, ['key-1', 'key-2', 'key-1']);
      expect(registered, hasLength(2));
    },
  );

  test(
    'story file retries a lost staging response without confirming it',
    () async {
      var grants = 0, puts = 0, saves = 0;
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => origin,
        storageClient: () => MockClient((_) async {
          puts++;
          return http.Response('', 200);
        }),
        request: (method, path, {body}) async {
          expect(method, 'POST');
          switch (path) {
            case '/client/cases/story-case/evidence/drafts':
              grants++;
              return {
                'id': 'the-draft',
                'uploadUrl': 'https://storage.example.com/proof',
              };
            case '/client/cases/story-case/evidence/drafts/the-draft/uploaded':
              if (++saves == 1) throw StateError('response lost');
              return {'id': 'original'};
            default:
              fail(path);
          }
        },
      );
      final file = PendingEvidence(sample(), null), control = UploadControl();
      await expectLater(
        repo.stageStoryFile('story-case', file, control),
        throwsStateError,
      );
      await repo.stageStoryFile('story-case', file, control);
      expect([grants, puts, saves], [1, 1, 2]);
    },
  );
  test(
    'suggested proof retry acknowledges the same original and suggestion',
    () async {
      var grants = 0, puts = 0, attempts = 0;
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => origin,
        request: (m, p, {body}) async {
          if (p.endsWith('/evidence/drafts')) {
            grants++;
            expect((body as Map)['suggestionId'], 'receipt');
            return {
              'id': 'draft-1',
              'uploadUrl': 'https://storage.example.test/put',
            };
          }
          expect(p, '/client/cases/c/evidence/drafts/draft-1/uploaded');
          if (++attempts == 1) throw StateError('Dropped response');
          return {};
        },
        storageClient: () => MockClient((r) async {
          puts++;
          expect(r.bodyBytes, [10, 20]);
          return http.Response('', 200);
        }),
      );
      final item = PendingEvidence(sample(), null);
      Future<void> stage() => repo.upload(
        'c',
        item,
        UploadControl(),
        progress: (_, _) {},
        confirming: () {},
        suggestionId: 'receipt',
      );
      await expectLater(stage(), throwsStateError);
      await stage();
      expect([grants, puts, attempts], [1, 1, 2]);
    },
  );
  test(
    'records after direct PUT; a lost confirmation retries the same grant without reuploading',
    () async {
      final calls = <String>[];
      var confirmations = 0;
      final repository = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => Uri.parse("https://client.example.test"),
        request: (method, path, {body}) async {
          calls.add(path);
          if (path.endsWith('/presign')) {
            expect(body, {
              'filename': 'bank.txt',
              'contentType': 'text/plain',
              'fileSize': 2,
            });
            return {
              'uploadUrl': 'https://storage.example.test/put',
              'key': 'key1',
            };
          }
          expect(body, {
            'key': 'key1',
            'name': 'bank.txt',
            'contentType': 'text/plain',
            'fileSize': 2,
            'category': 'Finance',
          });
          if (++confirmations == 1) throw StateError('Lost acknowledgement');
          return {'id': 'doc1'};
        },
        storageClient: () => MockClient((req) async {
          calls.add('put');
          expect(req.method, 'PUT');
          expect(req.url.host, 'storage.example.test');
          expect(req.headers.keys, isNot(contains('authorization')));
          expect(req.headers['content-type'], 'text/plain');
          expect(req.bodyBytes, [10, 20]);
          return http.Response('', 200);
        }),
      );
      final item = PendingEvidence(sample(), 'Finance');
      await expectLater(
        upload(repository, item, UploadControl()),
        throwsStateError,
      );
      await upload(repository, item, UploadControl());
      expect(calls, [
        '/client/cases/case1/documents/presign',
        'put',
        '/client/cases/case1/documents',
        '/client/cases/case1/documents',
      ]);
    },
  );
  test('cancel while awaiting grant does not send or register bytes', () async {
    final control = UploadControl();
    var requests = 0;
    final repository = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => Uri.parse("https://client.example.test"),
      request: (method, path, {body}) async {
        requests++;
        control.cancel();
        return {
          'uploadUrl': 'https://storage.example.test/upload',
          'key': 'key',
        };
      },
      storageClient: () => throw StateError('Unexpected storage I/O'),
    );
    await expectLater(
      upload(repository, PendingEvidence(sample(), null), control),
      throwsA(isA<DocumentActionException>()),
    );
    expect(requests, 1);
  });
  test('failed storage transfer never registers a case document', () async {
    final calls = <String>[];
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => Uri.parse("https://client.example.test"),
      request: (method, path, {body}) async {
        calls.add(path);
        return {
          'uploadUrl': 'https://storage.example.test/upload',
          'key': 'key',
        };
      },
      storageClient: () => MockClient((req) async => http.Response('', 503)),
    );
    await expectLater(
      upload(repo, PendingEvidence(sample(), null), UploadControl()),
      throwsA(isA<DocumentActionException>()),
    );
    expect(calls, ['/client/cases/case1/documents/presign']);
  });
  test(
    'new original link per open; rejects cross-origin and protected lawyer links',
    () async {
      var count = 0;
      final urls = <Uri>[];
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => Uri.parse("https://client.example.test"),
        request: (method, path, {body}) async {
          expect(path, '/client/cases/c1/documents/d1/url');
          final paths = [
            '/files/first',
            '/files/next',
            'https://elsewhere.example/files/wrong',
            '/api/auth/approved-original/c1/d1',
          ];
          return {'url': paths[count++]};
        },
        launchOriginal: (uri) async {
          urls.add(uri);
          return true;
        },
      );
      await repo.openOriginal('c1', 'd1');
      await repo.openOriginal('c1', 'd1');
      for (var i = 0; i < 2; i++) {
        await expectLater(
          repo.openOriginal('c1', 'd1'),
          throwsA(isA<DocumentActionException>()),
        );
      }
      expect(urls.map((u) => u.toString()), [
        'https://client.example.test/files/first',
        'https://client.example.test/files/next',
      ]);
    },
  );
  testWidgets(
    'create a folder, upload inside it, move file to Unfiled, retain the now-empty folder',
    (tester) async {
      final folders = <String>[];
      final docs = <Map<String, dynamic>>[];
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => Uri.parse("https://client.example.test"),
        request: (method, path, {body}) async {
          final data = body as Map?;
          if (path.endsWith('/folders')) {
            if (method == 'GET') return {'folders': folders};
            folders.add(data!['name'] as String);
            return {'name': data['name']};
          }
          if (path.endsWith('/presign')) {
            return {
              'uploadUrl': 'https://storage.example.test/put',
              'key': 'key',
            };
          }
          if (path.endsWith('/category')) {
            docs.single['category'] = data!['category'];
            return {};
          }
          if (path.endsWith('/documents')) {
            docs.add({
              'id': 'd1',
              'name': data!['name'],
              'category': data['category'],
              'status': 'READY',
            });
            return docs.single;
          }
          return {'documents': docs};
        },
        storageClient: () => MockClient((r) async => http.Response('', 200)),
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDocuments(
            caseId: 'c1',
            repository: repo,
            pickFiles: () async => [sample()],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create folder'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Folder name',
        ),
        'Income',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add files'));
      await tester.pumpAndSettle();
      expect(docs.single['category'], 'Income');
      expect(find.text('bank.txt'), findsOneWidget);
      await tester.tap(find.byTooltip('Move bank.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Unfiled'));
      await tester.pumpAndSettle();
      expect(docs.single['category'], null);
      expect(find.text('No files here yet.'), findsOneWidget);
      expect(folders, ['Income']);
    },
  );

  testWidgets(
    '320px Korean folder entry and offline refresh preserve existing evidence',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool offline = false;
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => Uri.parse('https://client.example.test'),
        request: (method, path, {body}) async {
          if (offline) throw StateError('Offline');
          if (path.endsWith('/folders')) return {'folders': <String>[]};
          return {
            'documents': [
              {'id': 'a', 'name': 'record.jpg', 'status': 'READY'},
            ],
          };
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDocuments(caseId: 'first', repository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('record.jpg'), findsOneWidget);
      await tester.tap(find.text('폴더 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == '폴더 이름',
        ),
        '영수증',
      );
      expect(find.text('영수증'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      offline = true;
      await tester.tap(find.byTooltip('자료 새로고침'));
      await tester.pumpAndSettle();
      expect(find.text('사건 자료를 불러올 수 없습니다.'), findsOneWidget);
      expect(find.text('record.jpg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
