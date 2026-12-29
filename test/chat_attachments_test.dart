import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/chat_attachments.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A picked file: on a device its name comes from its path.
XFile file(String name) =>
    XFile.fromData(Uint8List.fromList([1, 2, 3]), name: name, path: name);

/// A case whose documents the uploads add to; the reading status is set per test.
class FakeCase {
  final docs = <Map<String, dynamic>>[];
  final calls = <(String, String, Object?)>[];
  final messages = <Map<String, dynamic>>[];

  /// The status a new upload starts in, and the names whose upload fails.
  String startStatus = 'PENDING';
  final failing = <String>{};
  Object? sendError;

  Future<Map<String, dynamic>?> upload(
    PendingEvidence item,
    UploadControl control,
    void Function(int, int) progress,
  ) async {
    progress(1, 2);
    if (failing.contains(item.file.name)) throw StateError('storage down');
    final doc = {
      'id': 'doc-${docs.length + 1}',
      'name': item.file.name,
      'status': startStatus,
    };
    docs.add(doc);
    return {...doc};
  }

  void readAll([String status = 'READY']) {
    for (final d in docs) {
      if (d['status'] == 'PENDING') d['status'] = status;
    }
  }

  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add((method, path, body));
    if (path == '/client/cases/c1') return {'id': 'c1', 'documents': docs};
    if (path.endsWith('/messages') && method == 'POST') {
      if (sendError != null) throw sendError!;
      final b = body as Map;
      messages.add({
        'id': 'm${messages.length}',
        'role': 'user',
        'text': b['text'],
        'documentIds': b['documentIds'] ?? [],
        'replyStatus': 'DONE',
      });
      return {'messageId': 'm'};
    }
    if (path.endsWith('/messages?account=true')) {
      return {'replying': false, 'messages': messages};
    }
    if (path.endsWith('/questions')) return null;
    if (path.endsWith('/lawyer-readiness')) {
      return {'enabled': false, 'ready': false};
    }
    if (path.startsWith('/client/lawyer-requests')) return {'data': []};
    return {};
  }

  Map? lastSent() =>
      calls.lastWhere((c) => c.$1 == 'POST' && c.$2.endsWith('/messages')).$3
          as Map?;
}

Future<void> pump(
  WidgetTester tester,
  FakeCase api, {
  List<XFile> Function(AttachSource)? pick,
  String tenant = 'UK',
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(brightness: Brightness.dark),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CaseInterview(
          id: 'c1',
          repo: CaseRepository(api.request),
          tenant: tenant,
          placeKnown: true,
          uploadFile: api.upload,
          pickFiles: (source) async => pick?.call(source) ?? const [],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder key(String k) => find.byKey(Key(k));
Finder valueKey(String k) => find.byKey(ValueKey(k));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> attachFiles(WidgetTester tester) async {
  await tap(tester, key('chat-attach'));
  await tap(tester, key('attach-files'));
}

/// Lets the reading poll run (it waits 3 seconds).
Future<void> poll(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

bool sendEnabled(WidgetTester tester) =>
    tester.widget<IconButton>(key('chat-send')).onPressed != null;

void main() {
  group('the attachments', () {
    ChatAttachments make(FakeCase api) => ChatAttachments(
      caseId: 'c1',
      request: api.request,
      upload: api.upload,
      pollEvery: const Duration(milliseconds: 10),
    );

    test('wait for reading, then go by id', () async {
      final api = FakeCase();
      final a = make(api);
      addTearDown(a.dispose);
      await a.addFiles([file('lease.pdf'), file('photo.jpg')]);
      expect(a.busy, isTrue);
      expect(a.sendableIds, isEmpty);
      api.readAll();
      await a.refresh();
      expect(a.busy, isFalse);
      expect(a.sendableIds, ['doc-1', 'doc-2']);
      expect(a.names, {'doc-1': 'lease.pdf', 'doc-2': 'photo.jpg'});
    });

    test('no more than five go with one message', () async {
      final api = FakeCase()..startStatus = 'READY';
      final a = make(api);
      addTearDown(a.dispose);
      final left = await a.addFiles([
        for (var i = 0; i < 7; i++) file('$i.pdf'),
      ]);
      expect(left, 2);
      expect(a.items.length, maxAttachedDocuments);
      expect(a.full, isTrue);
    });

    test('a failed upload can be tried again or removed', () async {
      final api = FakeCase()
        ..startStatus = 'READY'
        ..failing.add('big.pdf');
      final a = make(api);
      addTearDown(a.dispose);
      await a.addFiles([file('big.pdf')]);
      final failed = a.items.single;
      expect(failed.status, AttachmentStatus.failed);
      expect(failed.uploadFailed, isTrue);
      api.failing.clear();
      await a.retry(failed);
      expect(failed.status, AttachmentStatus.ready);
      a.remove(failed);
      expect(a.isEmpty, isTrue);
    });

    test(
      'a file that can’t be read stays to explain, and isn’t sent',
      () async {
        final api = FakeCase();
        final a = make(api);
        addTearDown(a.dispose);
        await a.addFiles([file('scan.pdf'), file('note.pdf')]);
        api.docs.first['status'] = 'FAILED';
        api.docs.last['status'] = 'READY';
        await a.refresh();
        expect(a.sendableIds, ['doc-2']);
        a.sent();
        expect([for (final x in a.items) x.name], ['scan.pdf']);
      },
    );

    test('a message of files alone names them', () {
      final a = ChatAttachments(
        caseId: 'c1',
        request: FakeCase().request,
        upload: FakeCase().upload,
      );
      addTearDown(a.dispose);
      a.addExisting('d1', 'lease.pdf');
      a.addExisting('d2', 'photo.jpg');
      expect(attachedOnlyText(a.sendable), '[Attached: lease.pdf, photo.jpg]');
    });
  });

  testWidgets('a client attaches files and sends them with a message', (
    tester,
  ) async {
    final api = FakeCase();
    await pump(
      tester,
      api,
      pick: (_) => [file('lease.pdf'), file('photo.jpg')],
    );
    await attachFiles(tester);
    expect(find.text('lease.pdf · Reading…'), findsOneWidget);
    expect(find.text('Uploading…'), findsOneWidget);
    expect(sendEnabled(tester), isFalse);

    api.readAll();
    await poll(tester);
    expect(find.text('lease.pdf'), findsOneWidget);
    expect(sendEnabled(tester), isTrue);

    await tester.enterText(find.byType(TextField), 'Here is the lease');
    await tap(tester, key('chat-send'));
    expect(api.lastSent(), {
      'text': 'Here is the lease',
      'documentIds': ['doc-1', 'doc-2'],
    });
    // Gone from the composer, shown on the message (and they're case documents now).
    expect(valueKey('attachment-0'), findsNothing);
    expect(find.text('Here is the lease'), findsOneWidget);
    expect(find.text('lease.pdf'), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
    expect(api.docs.length, 2);
  });

  testWidgets('files alone send their names as the message', (tester) async {
    final api = FakeCase()..startStatus = 'READY';
    await pump(tester, api, pick: (_) => [file('receipt.jpg')]);
    await attachFiles(tester);
    await tap(tester, key('chat-send'));
    expect(api.lastSent(), {
      'text': '[Attached: receipt.jpg]',
      'documentIds': ['doc-1'],
    });
  });

  testWidgets(
    'a file of a type the case can’t take is turned away before it uploads',
    (tester) async {
      final api = FakeCase()..startStatus = 'READY';
      await pump(tester, api, pick: (_) => [file('clip.mov'), file('ok.pdf')]);
      await attachFiles(tester);
      expect(
        find.textContaining(
          'clip.mov isn\'t a type we can read. We accept PDF,',
        ),
        findsOneWidget,
      );
      expect([for (final d in api.docs) d['name']], ['ok.pdf']);
      // The notice sits over the message box until it goes.
      ScaffoldMessenger.of(
        tester.element(find.byType(TextField)),
      ).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'See attached');
      await tap(tester, key('chat-send'));
      expect(api.lastSent()!['documentIds'], ['doc-1']);
    },
  );

  testWidgets('a failed upload shows, and is removed before sending', (
    tester,
  ) async {
    final api = FakeCase()
      ..startStatus = 'READY'
      ..failing.add('huge.mp4');
    await pump(tester, api, pick: (_) => [file('huge.mp4'), file('ok.pdf')]);
    await attachFiles(tester);
    expect(find.text('Couldn’t upload huge.mp4'), findsOneWidget);
    // A failed file doesn't hold the message back, and isn't sent.
    expect(sendEnabled(tester), isTrue);
    await tap(tester, valueKey('attachment-remove-0'));
    expect(find.text('Couldn’t upload huge.mp4'), findsNothing);
    await tester.enterText(find.byType(TextField), 'See attached');
    await tap(tester, key('chat-send'));
    expect(api.lastSent()!['documentIds'], ['doc-1']);
  });

  testWidgets('a file that couldn’t be read is shown and not sent', (
    tester,
  ) async {
    final api = FakeCase();
    await pump(tester, api, pick: (_) => [file('blurry.jpg')]);
    await attachFiles(tester);
    api.readAll('FAILED');
    await poll(tester);
    expect(find.text('Couldn’t read blurry.jpg'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hello');
    await tap(tester, key('chat-send'));
    expect(api.lastSent(), {'text': 'Hello'});
    // Still there to explain, until removed.
    expect(find.text('Couldn’t read blurry.jpg'), findsOneWidget);
  });

  testWidgets('a client attaches a file already on the case', (tester) async {
    final api = FakeCase();
    api.docs.addAll([
      {'id': 'old-1', 'name': 'contract.pdf', 'status': 'READY'},
      {'id': 'old-2', 'name': 'still-reading.pdf', 'status': 'PENDING'},
    ]);
    await pump(tester, api);
    await tap(tester, key('chat-attach'));
    await tap(tester, key('attach-case'));
    expect(find.text('still-reading.pdf'), findsNothing);
    await tap(tester, valueKey('attach-doc-old-1'));
    await tap(tester, key('attach-docs-done'));
    expect(find.text('contract.pdf'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'The contract');
    await tap(tester, key('chat-send'));
    expect(api.lastSent()!['documentIds'], ['old-1']);
  });

  testWidgets('a file the API hasn’t finished reading says so', (tester) async {
    final api = FakeCase()
      ..startStatus = 'READY'
      ..sendError = const ApiException(
        409,
        'not ready',
        code: 'DOCUMENTS_NOT_READY',
      );
    await pump(tester, api, pick: (_) => [file('a.pdf')]);
    await attachFiles(tester);
    await tap(tester, key('chat-send'));
    expect(
      find.text('A file is still being read. Try again in a moment.'),
      findsOneWidget,
    );
    // Kept, to send again.
    expect(find.text('a.pdf'), findsOneWidget);
  });

  testWidgets('sent messages name their files from the case', (tester) async {
    final api = FakeCase();
    api.docs.add({'id': 'd9', 'name': 'payslip.pdf', 'status': 'READY'});
    api.messages.add({
      'id': 'm0',
      'role': 'user',
      'text': 'My payslip',
      'documentIds': ['d9', 'gone'],
      'replyStatus': 'DONE',
    });
    await pump(tester, api);
    expect(find.text('payslip.pdf'), findsOneWidget);
    expect(find.text('Document'), findsOneWidget);
  });

  testWidgets('Korean clients see the attachments in Korean', (tester) async {
    final api = FakeCase()..failing.add('a.pdf');
    await pump(
      tester,
      api,
      pick: (_) => [file('a.pdf')],
      tenant: 'KR',
      locale: const Locale('ko'),
    );
    await tap(tester, key('chat-attach'));
    expect(find.text('파일 선택'), findsOneWidget);
    await tap(tester, key('attach-files'));
    expect(find.text('a.pdf을(를) 업로드하지 못했습니다'), findsOneWidget);
  });
}
