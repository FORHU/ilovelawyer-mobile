import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

const base = '/client/cases/c1';

/// The case's documents and nested folders over a fake API that keeps what's done to them.
class FolderApi {
  final folders = <String, Map<String, dynamic>>{};
  final docs = <Map<String, dynamic>>[];
  final calls = <String>[];
  final bodies = <String, Object?>{};
  var ids = 0;

  Map<String, dynamic> folder(String name, {String? parent, String? id}) =>
      folders[id ??= 'f${++ids}'] = {
        'id': id,
        'name': name,
        'parentId': parent,
        'status': 'ACTIVE',
        'origin': 'USER',
      };

  Map<String, dynamic> doc(
    String name, {
    String? folderId,
    String status = 'READY',
    String? failureReason,
  }) {
    final d = {
      'id': 'd${++ids}',
      'name': name,
      'status': status,
      'folderId': folderId,
      'failureReason': failureReason,
      'state': 'ACTIVE',
    };
    docs.add(d);
    return d;
  }

  Iterable<String> under(String id) sync* {
    yield id;
    for (final f in folders.values.where((f) => f['parentId'] == id)) {
      yield* under(f['id'] as String);
    }
  }

  Map<String, dynamic> dto(Map<String, dynamic> f) {
    final inside = under(f['id'] as String).toSet();
    return {
      ...f,
      'documentCount': docs.where((d) => inside.contains(d['folderId'])).length,
      'totalBytes': 0,
    };
  }

  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    bodies['$method $path'] = body;
    final data = body as Map?;
    final uri = Uri.parse(path);
    final p = uri.path;
    if (method == 'GET' && p == base) {
      return {
        'title': 'Deposit dispute',
        'documents': [
          for (final d in docs)
            if (d['state'] == 'ACTIVE')
              {...d, 'folderName': folders[d['folderId']]?['name']},
        ],
      };
    }
    if (p == '$base/documents/folders') return {'folders': <String>[]};
    if (method == 'GET' && p == '$base/folders') {
      final parent = uri.queryParameters['parentId'];
      return [
        for (final f in folders.values)
          if (f['status'] == 'ACTIVE' &&
              f['parentId'] == (parent == 'root' ? null : parent))
            dto(f),
      ];
    }
    if (p == '$base/folders/archived') {
      return [
        for (final f in folders.values)
          if (f['status'] == 'ARCHIVED' &&
              folders[f['parentId']]?['status'] != 'ARCHIVED')
            dto(f),
      ];
    }
    if (method == 'POST' && p == '$base/folders') {
      return dto(folder(data!['name'] as String, parent: data['parentId']));
    }
    final folderMatch = RegExp(
      '^$base/folders/([^/]+)(/(path|archive|unarchive))?\$',
    ).firstMatch(p);
    if (folderMatch != null) {
      final id = folderMatch.group(1)!;
      final f = folders[id]!;
      switch ((method, folderMatch.group(3))) {
        case ('GET', 'path'):
          final chain = <Map<String, dynamic>>[];
          for (Map<String, dynamic>? at = f; at != null;) {
            chain.insert(0, at);
            at = folders[at['parentId']];
          }
          return [
            for (final c in chain)
              {'id': c['id'], 'name': c['name'], 'parentId': c['parentId']},
          ];
        case ('PATCH', null):
          if (data!.containsKey('name')) f['name'] = data['name'];
          if (data.containsKey('parentId')) f['parentId'] = data['parentId'];
          return dto(f);
        case ('POST', final action?):
          final status = action == 'archive' ? 'ARCHIVED' : 'ACTIVE';
          final inside = under(id).toSet();
          for (final i in inside) {
            folders[i]!['status'] = status;
          }
          for (final d in docs.where((d) => inside.contains(d['folderId']))) {
            d['state'] = status;
          }
          return {'failed': []};
        case ('DELETE', null):
          if (f['status'] != 'ARCHIVED') throw StateError('not archived');
          final inside = under(id).toSet();
          folders.removeWhere((k, _) => inside.contains(k));
          docs.removeWhere((d) => inside.contains(d['folderId']));
          return null;
      }
    }
    if (p == '$base/documents/move') {
      for (final d in docs.where(
        (d) => (data!['ids'] as List).contains(d['id']),
      )) {
        d['folderId'] = data!['folderId'];
      }
      return {'succeeded': data!['ids'], 'failed': []};
    }
    if (p == '$base/documents/presign') {
      return {'uploadUrl': 'https://storage.example.test/put', 'key': 'k'};
    }
    if (method == 'POST' && p == '$base/documents') {
      return doc(data!['name'] as String);
    }
    final docMatch = RegExp(
      '^$base/documents/([^/]+)(/retry)?\$',
    ).firstMatch(p);
    if (docMatch != null) {
      final id = docMatch.group(1)!;
      if (method == 'DELETE') {
        docs.removeWhere((d) => d['id'] == id);
        return null;
      }
      final d = docs.singleWhere((d) => d['id'] == id);
      d['status'] = 'PENDING';
      d['failureReason'] = null;
      return d;
    }
    throw StateError('unexpected $method $path');
  }

  DocumentsRepository get repo => DocumentsRepository(
    request: request,
    apiOrigin: Uri.parse('https://api.example.test/api'),
    clientWebOrigin: () => Uri.parse('https://client.example.test'),
    storageClient: () => MockClient((_) async => http.Response('', 200)),
  );
}

XFile sample(String name) => XFile.fromData(
  Uint8List.fromList([1, 2]),
  name: name,
  path: name,
  mimeType: 'text/plain',
);

Future<void> pumpDocuments(
  WidgetTester tester,
  FolderApi api, {
  List<XFile> Function()? pick,
}) async {
  // These tests read each file's folder and status line, which the List view shows.
  SharedPreferences.setMockInitialValues({'documentsView:c1': 'list'});
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CaseDocuments(
                  caseId: 'c1',
                  repository: api.repo,
                  inCaseWorkspace: true,
                  pickFiles: () async => pick?.call() ?? [],
                ),
              ),
            ),
            child: const Text('documents'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('documents'));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> name(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('folder-name')), text);
  await tester.pump();
  await tap(tester, find.byKey(const ValueKey('folder-name-save')));
}

Future<void> menu(WidgetTester tester, String key, String item) async {
  await tap(tester, find.byKey(ValueKey(key)));
  await tap(tester, find.text(item).last);
}

String listName(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('documents-list-name')))
    .data!;

void main() {
  testWidgets('folders nest: make one, go in, make another, upload into it', (
    tester,
  ) async {
    final api = FolderApi();
    await pumpDocuments(tester, api, pick: () => [sample('bank.txt')]);
    expect(listName(tester), 'All documents (0)');

    await tap(tester, find.byKey(const ValueKey('folder-create')));
    await name(tester, 'Evidence');
    expect(api.bodies['POST $base/folders'], {
      'name': 'Evidence',
      'parentId': null,
    });
    final evidence = api.folders.values.single['id'] as String;
    await tap(tester, find.byKey(ValueKey('folder-$evidence')));
    expect(listName(tester), 'Evidence (0)');
    expect(find.byKey(const ValueKey('crumb-root')), findsOneWidget);
    expect(
      find.text(
        'This folder is empty. Upload files here or move files into it.',
      ),
      findsOneWidget,
    );

    await tap(tester, find.byKey(const ValueKey('folder-create')));
    await name(tester, 'Letters');
    expect(api.bodies['POST $base/folders'], {
      'name': 'Letters',
      'parentId': evidence,
    });
    final letters = api.folders.values.last['id'] as String;
    await tap(tester, find.byKey(ValueKey('folder-$letters')));
    expect(listName(tester), 'Letters (0)');
    expect(find.byKey(ValueKey('crumb-$evidence')), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('documents-upload')));
    expect(api.bodies['POST $base/documents/move'], {
      'ids': [api.docs.single['id']],
      'folderId': letters,
    });
    expect(listName(tester), 'Letters (1)');
    expect(find.text('bank.txt'), findsOneWidget);

    // Up a level by the breadcrumb: the subfolder counts the file.
    await tap(tester, find.byKey(ValueKey('crumb-$evidence')));
    expect(listName(tester), 'Evidence (0)');
    expect(find.byKey(ValueKey('folder-$letters')), findsOneWidget);
    // And back to the top, where every file is listed with its folder.
    await tap(tester, find.byKey(const ValueKey('crumb-root')));
    expect(listName(tester), 'All documents (1)');
    expect(find.textContaining('Letters · Ready'), findsOneWidget);
  });

  testWidgets('back goes up a folder before it leaves Documents', (
    tester,
  ) async {
    final api = FolderApi();
    final outer = api.folder('Evidence');
    api.folder('Letters', parent: outer['id']);
    await pumpDocuments(tester, api);
    await tap(tester, find.text('Evidence'));
    await tap(tester, find.text('Letters'));
    expect(listName(tester), 'Letters (0)');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(listName(tester), 'Evidence (0)');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(listName(tester), 'All documents (0)');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('documents'), findsOneWidget);
  });

  testWidgets('a folder name can’t hold a slash', (tester) async {
    await pumpDocuments(tester, FolderApi());
    await tap(tester, find.byKey(const ValueKey('folder-create')));
    await tester.enterText(find.byKey(const ValueKey('folder-name')), 'a/b');
    await tester.pump();
    expect(find.text('A folder name can’t contain / or \\.'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey('folder-name-save')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('a folder can be renamed, moved, archived, restored and deleted', (
    tester,
  ) async {
    final api = FolderApi();
    final a = api.folder('Receipts')['id'] as String;
    final b = api.folder('Photos')['id'] as String;
    final kitchen = api.doc('kitchen.jpg', folderId: b)['id'] as String;
    api.doc('lease.pdf');
    await pumpDocuments(tester, api);
    expect(find.text('Photos'), findsOneWidget);

    await menu(tester, 'folder-menu-$b', 'Rename');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('folder-name')))
          .controller!
          .text,
      'Photos',
    );
    await name(tester, 'Damage photos');
    expect(api.bodies['PATCH $base/folders/$b'], {'name': 'Damage photos'});
    expect(find.text('Damage photos'), findsOneWidget);

    await menu(tester, 'folder-menu-$b', 'Move to…');
    // The folder being moved isn't offered as a place to put it.
    expect(find.byKey(ValueKey('folder-picker-$b')), findsNothing);
    await tap(tester, find.byKey(ValueKey('folder-picker-$a')));
    await tap(tester, find.byKey(const ValueKey('folder-picker-here')));
    expect(api.bodies['PATCH $base/folders/$b'], {'parentId': a});
    expect(find.text('Damage photos'), findsNothing);
    expect(find.byKey(ValueKey('folder-$a')), findsOneWidget);

    await menu(tester, 'folder-menu-$a', 'Archive folder');
    expect(
      find.text(
        'The folder, its subfolders and 1 files in them move to Archived folders. You can restore them later.',
      ),
      findsOneWidget,
    );
    await tap(tester, find.byKey(const ValueKey('folder-confirm')));
    expect(api.calls, contains('POST $base/folders/$a/archive'));
    expect(find.byKey(ValueKey('folder-$a')), findsNothing);
    expect(find.text('kitchen.jpg'), findsNothing);
    expect(listName(tester), 'All documents (1)');
    expect(find.text('Archived folders (1)'), findsOneWidget);

    await tap(tester, find.text('Archived folders (1)'));
    await tap(tester, find.byKey(ValueKey('restore-$a')));
    expect(api.calls, contains('POST $base/folders/$a/unarchive'));
    expect(find.byKey(ValueKey('folder-$a')), findsOneWidget);
    expect(find.byKey(ValueKey('file-$kitchen')), findsOneWidget);
    expect(find.text('Archived folders (1)'), findsNothing);

    await menu(tester, 'folder-menu-$a', 'Archive folder');
    await tap(tester, find.byKey(const ValueKey('folder-confirm')));
    await tap(tester, find.text('Archived folders (1)'));
    await tap(tester, find.byKey(ValueKey('delete-folder-$a')));
    expect(find.text('Delete “Receipts”?'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('folder-confirm')));
    expect(api.calls, contains('DELETE $base/folders/$a'));
    expect(api.folders, isEmpty);
    expect(find.textContaining('Archived folders'), findsNothing);
    expect(listName(tester), 'All documents (1)');
  });

  testWidgets('a file moves through the folder browser', (tester) async {
    final api = FolderApi();
    final outer = api.folder('Evidence')['id'] as String;
    final inner = api.folder('Letters', parent: outer)['id'] as String;
    final file = api.doc('notice.pdf')['id'] as String;
    await pumpDocuments(tester, api);
    await menu(tester, 'file-menu-$file', 'Move to folder');
    // It's at the top level already, so that's not a move.
    Finder here() => find.byKey(const ValueKey('folder-picker-here'));
    expect(tester.widget<FilledButton>(here()).onPressed, isNull);
    await tap(tester, find.byKey(ValueKey('folder-picker-$outer')));
    await tap(tester, find.byKey(ValueKey('folder-picker-$inner')));
    await tap(tester, find.byKey(const ValueKey('folder-picker-up')));
    expect(find.byKey(ValueKey('folder-picker-$inner')), findsOneWidget);
    await tap(tester, here());
    expect(api.bodies['POST $base/documents/move'], {
      'ids': [file],
      'folderId': outer,
    });
    expect(find.text('Moved.'), findsOneWidget);
    expect(find.textContaining('Evidence · Ready'), findsOneWidget);
  });

  testWidgets('a failed file says why and is read again; a file is removed', (
    tester,
  ) async {
    final api = FolderApi();
    final failed =
        api.doc(
              'scan.heic',
              status: 'FAILED',
              failureReason: 'UNSUPPORTED',
            )['id']
            as String;
    final ok = api.doc('lease.pdf')['id'] as String;
    await pumpDocuments(tester, api);
    expect(find.text('This file format is not supported.'), findsOneWidget);

    await menu(tester, 'file-menu-$failed', 'Retry reading');
    expect(api.calls, contains('POST $base/documents/$failed/retry'));
    expect(find.text('This file format is not supported.'), findsNothing);
    expect(find.textContaining('Unfiled · Pending'), findsOneWidget);

    await tap(tester, find.byKey(ValueKey('file-menu-$ok')));
    expect(find.text('Retry reading'), findsNothing);
    await tap(tester, find.text('Remove').last);
    expect(
      find.text('Remove this document? The overview will need updating.'),
      findsOneWidget,
    );
    await tap(tester, find.byKey(const ValueKey('file-remove-confirm')));
    expect(api.calls, contains('DELETE $base/documents/$ok'));
    expect(find.text('lease.pdf'), findsNothing);
    expect(listName(tester), 'All documents (1)');
  });

  test(
    'an upload into a folder is moved there once, even when retried',
    () async {
      final api = FolderApi();
      var moves = 0;
      final repo = DocumentsRepository(
        request: (method, path, {body}) async {
          if (path.endsWith('/documents/move') && ++moves == 1) {
            throw StateError('lost');
          }
          return api.request(method, path, body: body);
        },
        apiOrigin: Uri.parse('https://api.example.test/api'),
        clientWebOrigin: () => Uri.parse('https://client.example.test'),
        storageClient: () => MockClient((_) async => http.Response('', 200)),
      );
      final item = PendingEvidence(sample('a.txt'), null, folderId: 'f9');
      Future<void> send() => repo.upload(
        'c1',
        item,
        UploadControl(),
        progress: (_, _) {},
        confirming: () {},
      );
      await expectLater(send(), throwsStateError);
      await send();
      await send();
      expect(api.docs, hasLength(1));
      expect(api.docs.single['folderId'], 'f9');
      expect(moves, 2);
    },
  );
}
