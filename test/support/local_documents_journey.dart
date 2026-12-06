import 'dart:convert';
import 'dart:io';
import 'package:http/io_client.dart';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';

class _VolatileVault implements SessionVault {
  SavedSession? value;
  @override
  Future<SavedSession?> read() async => value;
  @override
  Future<void> write(SavedSession session) async {
    value = session;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

/// Uses loopback-only, disposable API and storage fixtures configured by the local harness.
http.Client _localTransport(bool androidEmulator) {
  if (!androidEmulator) return http.Client();
  // Preserve the exact signed HTTP Host. Only TCP routing changes, like adb reverse;
  // Android 10.0.2.2 maps to the host loopback interface.
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    if (uri.host != '127.0.0.1' ||
        !{48731, 48732, 48736, 48737}.contains(uri.port)) {
      throw StateError(
        'Unexpected destination outside the loopback test harness.',
      );
    }
    return Socket.startConnect('10.0.2.2', uri.port);
  };
  return IOClient(client);
}

Future<void> verifyLocalDocumentsJourney(
  String tenant, {
  bool androidEmulator = false,
}) async {
  final origin = Uri.parse('http://127.0.0.1:48731');
  final transport = _localTransport(androidEmulator);
  final session = SessionController(
    api: ApiClient(origin: origin.toString(), transport: transport),
    vault: _VolatileVault(),
  );
  try {
    final fixture = await transport.get(
      Uri.http('127.0.0.1:48732', '/fixture/$tenant'),
    );
    expect(fixture.statusCode, 200);
    final account = jsonDecode(fixture.body) as Map;
    final caseId = account['caseId'] as String;
    await session.signIn(
      tenant: tenant,
      email: account['email'] as String,
      password: account['password'] as String,
      remember: false,
    );
    final cases = await session.request('GET', '/client/cases');
    expect((cases as List).any((c) => c['id'] == caseId), isTrue);
    final tag = DateTime.now().microsecondsSinceEpoch;
    final filename = 'mobile-fixture-$tag.txt';
    final bytes = utf8.encode(
      'Fictional rental receipt generated for the $tenant mobile integration test.',
    );
    var opened = false;
    final repo = DocumentsRepository(
      request: session.request,
      storageClient: () => _localTransport(androidEmulator),
      apiOrigin: origin,
      clientWebOrigin: () => Uri.parse("http://127.0.0.1:48737"),
      launchOriginal: (uri) async {
        expect(uri.origin, "http://127.0.0.1:48737");
        final res = await transport.get(uri);
        expect(res.statusCode, 200);
        expect(res.bodyBytes, bytes);
        opened = true;
        return true;
      },
    );
    final folder = await repo.createFolder(caseId, 'Mobile QA $tag');
    final selected = XFile.fromData(
      Uint8List.fromList(bytes),
      name: filename,
      path: filename,
      mimeType: 'text/plain',
    );
    var sent = 0;
    await repo.upload(
      caseId,
      PendingEvidence(selected, folder),
      UploadControl(),
      progress: (n, total) {
        sent = n;
        expect(total, bytes.length);
      },
      confirming: () {},
    );
    expect(sent, bytes.length);
    final library = await repo.load(caseId);
    final doc = library.files.singleWhere((f) => f.name == filename);
    expect(doc.folder, folder);
    await repo.openOriginal(caseId, doc.id);
    expect(opened, true);
    await repo.move(caseId, doc.id, null);
    final updated = await repo.load(caseId);
    expect(updated.folders, contains(folder));
    expect(updated.files.singleWhere((f) => f.id == doc.id).folder, isNull);
  } finally {
    await session.signOut();
    session.dispose();
    transport.close();
  }
}
