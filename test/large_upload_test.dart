import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

final origin = Uri.parse('https://api.example.test/api');

/// A picked file's path. On a phone or a desktop, XFile.fromData takes its name from the path's
/// last part, split on the platform's own separator, and leaves out the name it was given.
String pickedPath(String name) =>
    '${Platform.pathSeparator}files${Platform.pathSeparator}$name';

XFile tenBytes([String name = 'video.mp4']) => XFile.fromData(
  Uint8List.fromList(List.generate(10, (i) => i)),
  name: name,
  path: pickedPath(name),
  mimeType: 'video/mp4',
);

/// The API's answer for a 10-byte file sent in 4-byte parts.
Map<String, dynamic> partsGrant() => {
  'items': [
    {
      'key': 'big-key',
      'multipart': {
        'uploadId': 'up-1',
        'partSize': 4,
        'parts': [
          for (var n = 1; n <= 3; n++)
            {'partNumber': n, 'url': 'https://storage.example.test/part$n'},
        ],
      },
    },
  ],
};

DocumentsRepository repository({
  required Future<dynamic> Function(String, String, Object?) api,
  required Future<http.Response> Function(http.Request) storage,
}) => DocumentsRepository(
  apiOrigin: origin,
  clientWebOrigin: () => origin,
  largeFiles: 4,
  partRetryDelay: Duration.zero,
  request: (method, path, {body}) => api(method, path, body),
  storageClient: () => MockClient(storage),
);

void main() {
  test(
    'a file over the limit goes up in parts and is added to the case',
    () async {
      final calls = <String>[];
      final bodies = <String, Object?>{};
      final received = <String, List<int>>{};
      var failures = 0;
      final repo = repository(
        api: (method, path, body) async {
          calls.add(path);
          bodies[path] = body;
          if (path.endsWith('/uploads/presign')) return partsGrant();
          if (path.endsWith('/uploads/multipart/complete')) return null;
          if (path.endsWith('/uploads/confirm')) {
            return [
              {'id': 'doc-1', 'status': 'PROCESSING'},
            ];
          }
          fail('unexpected $path');
        },
        storage: (request) async {
          final part = request.url.pathSegments.last;
          // The second part fails once and goes again.
          if (part == 'part2' && failures++ == 0) {
            return http.Response('', 500);
          }
          received[part] = request.bodyBytes;
          return http.Response('', 200, headers: {'etag': '"tag-$part"'});
        },
      );
      final progress = <int>[];
      final item = PendingEvidence(tenBytes(), 'Video', folderId: 'f1');
      final doc = await repo.upload(
        'c1',
        item,
        UploadControl(),
        progress: (sent, total) {
          expect(total, 10);
          progress.add(sent);
        },
        confirming: () {},
      );
      expect(doc, {'id': 'doc-1', 'status': 'PROCESSING'});
      expect(received, {
        'part1': [0, 1, 2, 3],
        'part2': [4, 5, 6, 7],
        'part3': [8, 9],
      });
      expect(progress.last, 10);
      expect(calls, [
        '/client/cases/c1/uploads/presign',
        '/client/cases/c1/uploads/multipart/complete',
        '/client/cases/c1/uploads/confirm',
      ]);
      expect(bodies['/client/cases/c1/uploads/presign'], {
        'files': [
          {
            'filename': 'video.mp4',
            'contentType': 'video/mp4',
            'fileSize': 10,
            'folderId': 'f1',
          },
        ],
      });
      expect(bodies['/client/cases/c1/uploads/multipart/complete'], {
        'key': 'big-key',
        'uploadId': 'up-1',
        'parts': [
          {'partNumber': 1, 'etag': '"tag-part1"'},
          {'partNumber': 2, 'etag': '"tag-part2"'},
          {'partNumber': 3, 'etag': '"tag-part3"'},
        ],
      });
      expect(bodies['/client/cases/c1/uploads/confirm'], {
        'items': [
          {
            'key': 'big-key',
            'name': 'video.mp4',
            'contentType': 'video/mp4',
            'fileSize': 10,
            'folderId': 'f1',
            'category': 'Video',
          },
        ],
      });
    },
  );

  test('a part that fails three times drops the upload', () async {
    final calls = <String>[];
    Object? cancelled;
    final repo = repository(
      api: (method, path, body) async {
        calls.add(path);
        if (path.endsWith('/uploads/presign')) return partsGrant();
        if (path.endsWith('/uploads/cancel')) cancelled = body;
        return null;
      },
      storage: (request) async => request.url.pathSegments.last == 'part3'
          ? http.Response('', 503)
          : http.Response('', 200, headers: {'etag': 'ok'}),
    );
    await expectLater(
      repo.upload(
        'c1',
        PendingEvidence(tenBytes(), null),
        UploadControl(),
        progress: (_, _) {},
        confirming: () {},
      ),
      throwsA(
        isA<DocumentActionException>().having(
          (e) => e.problem,
          'problem',
          DocumentProblem.storageFailed,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, isNot(contains('/client/cases/c1/uploads/confirm')));
    expect(cancelled, {
      'items': [
        {'key': 'big-key', 'uploadId': 'up-1'},
      ],
    });
  });

  test(
    'a lost confirmation is asked again without sending the file twice',
    () async {
      var presigns = 0, puts = 0, confirms = 0;
      final repo = repository(
        api: (method, path, body) async {
          if (path.endsWith('/uploads/presign')) {
            presigns++;
            return partsGrant();
          }
          if (path.endsWith('/uploads/confirm') && ++confirms == 1) {
            throw StateError('response lost');
          }
          return [
            {'id': 'doc-1'},
          ];
        },
        storage: (request) async {
          puts++;
          return http.Response('', 200, headers: {'etag': 'ok'});
        },
      );
      final item = PendingEvidence(tenBytes(), null);
      Future<Map<String, dynamic>?> send() => repo.upload(
        'c1',
        item,
        UploadControl(),
        progress: (_, _) {},
        confirming: () {},
      );
      await expectLater(send(), throwsStateError);
      expect(await send(), {'id': 'doc-1'});
      expect((presigns, puts, confirms), (1, 3, 2));
    },
  );

  test('a small file still goes the single-upload way', () async {
    final calls = <String>[];
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => origin,
      request: (method, path, {body}) async {
        calls.add(path);
        if (path.endsWith('/presign')) {
          return {'key': 'k', 'uploadUrl': 'https://storage.example.test/put'};
        }
        return {'id': 'doc-1'};
      },
      storageClient: () => MockClient((_) async => http.Response('', 200)),
    );
    await repo.upload(
      'c1',
      PendingEvidence(tenBytes(), null),
      UploadControl(),
      progress: (_, _) {},
      confirming: () {},
    );
    expect(calls, [
      '/client/cases/c1/documents/presign',
      '/client/cases/c1/documents',
    ]);
  });

  Future<List<String>> pickWith(WidgetTester tester, String answer) async {
    final presigned = <String>[];
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => origin,
      largeFiles: 4,
      request: (method, path, {body}) async {
        if (path.endsWith('/folders')) return {'folders': []};
        if (method == 'GET') return {'documents': []};
        if (path.endsWith('/documents/presign')) {
          presigned.add((body as Map)['filename'] as String);
          return {'key': 'k', 'uploadUrl': 'https://storage.example.test/put'};
        }
        if (path.endsWith('/uploads/presign')) {
          presigned.add(
            (((body as Map)['files'] as List).first as Map)['filename']
                as String,
          );
          return partsGrant();
        }
        if (path.endsWith('/uploads/confirm')) {
          return [
            {'id': 'big'},
          ];
        }
        return {'id': 'small'};
      },
      storageClient: () => MockClient(
        (_) async => http.Response('', 200, headers: {'etag': 'ok'}),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CaseDocuments(
          caseId: 'c1',
          repository: repo,
          pickFiles: () async => [
            tenBytes(),
            XFile.fromData(
              Uint8List.fromList([1, 2]),
              name: 'note.txt',
              path: pickedPath('note.txt'),
              mimeType: 'text/plain',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('documents-upload')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('large-upload-prompt')), findsOneWidget);
    expect(find.textContaining('This file is 10 B'), findsOneWidget);
    await tester.tap(find.byKey(Key(answer)));
    await tester.pumpAndSettle();
    return presigned;
  }

  testWidgets('Not now on the large-file prompt keeps only the small file', (
    tester,
  ) async {
    expect(await pickWith(tester, 'large-upload-skip'), ['note.txt']);
  });

  testWidgets('Upload on the large-file prompt sends both files', (
    tester,
  ) async {
    expect(await pickWith(tester, 'large-upload-go'), [
      'video.mp4',
      'note.txt',
    ]);
  });
}
