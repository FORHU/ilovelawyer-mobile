import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence_file_card.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import '../test/consultation_evidence_test.dart' show evidenceWidgetFixtures;
import '../test/session/native_session_test.dart' show TestVault, tokens;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  evidenceWidgetFixtures();
  testWidgets('Private bytes, cancellation and system Save', (tester) async {
    const preview = 'Evidence fixture · 증거';
    final bytes = utf8.encode(preview),
        partial = Completer<void>(),
        resume = Completer<void>();
    final fileReads = <String>[];
    var mode = 'short', headReads = 0;
    var denyAfterPicker = false;
    final session = SessionController(
      vault: TestVault(),
      api: ApiClient(
        origin: 'https://fixture.invalid',
        transport: MockClient.streaming((request, _) async {
          if (request.url.path.endsWith('/login')) {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode(tokens('KR')))),
              200,
            );
          }
          expect(
            request.url.path,
            '/api/client/lawyer-requests/r/evidence/s/file',
          );
          expect(request.headers['Authorization'], 'Bearer first');
          if (request.method == 'HEAD') {
            headReads++;
            return http.StreamedResponse(
              const Stream.empty(),
              denyAfterPicker && headReads >= 2 ? 404 : 200,
            );
          }
          fileReads.add(request.url.query);
          Stream<List<int>> chunks() async* {
            yield bytes.sublist(0, 2);
            if (mode == 'short') return;
            if (mode == 'pause') {
              partial.complete();
              await resume.future;
            }
            yield bytes.sublist(2);
          }

          return http.StreamedResponse(chunks(), 200);
        }),
      ),
    );
    await session.signIn(
      tenant: 'KR',
      email: 'fixture',
      password: 'fixture',
      remember: true,
    );
    final repo = EvidenceRepository(session);
    final cache = await getTemporaryDirectory();
    Future<Set<String>> privateDirs() async =>
        (await cache
                .list()
                .where(
                  (e) => e.path
                      .split(Platform.pathSeparator)
                      .last
                      .startsWith('shared-evidence-'),
                )
                .map((e) => e.path)
                .toList())
            .toSet();
    final existing = await privateDirs();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EvidenceFileCard(
            repo: repo,
            path: '/client/lawyer-requests/r',
            read: true,
            file: SharedFile.fromJson({
              'shareId': 's',
              'grantId': 'generation',
              'revisionId': 'a' * 64,
              'filename': '증거-evidence-fixture.txt',
              'contentType': 'text/plain',
              'availability': 'available',
              'actions': ['open', 'download'],
              'sizeBytes': bytes.length,
            }),
          ),
        ),
      ),
    );
    Future<void> waitFor(String text) async {
      final end = DateTime.now().add(const Duration(seconds: 90));
      while (find.text(text).evaluate().isEmpty &&
          DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 180));
      }
      expect(find.text(text), findsOneWidget);
    }

    await tester.tap(find.text('Open'));
    await waitFor('Incomplete file. Try again.');
    expect(await privateDirs(), existing);
    mode = 'pause';
    await tester.tap(find.text('Open'));
    await tester.pump();
    await partial.future;
    await tester.tap(find.text('Cancel download'));
    resume.complete();
    await waitFor('Canceled.');
    expect(await privateDirs(), existing);
    mode = 'complete';
    await tester.tap(find.text('Open'));
    await waitFor(preview);
    await tester.tap(find.text('Close preview'));
    await tester.pump();
    expect(await privateDirs(), existing);
    if (const bool.fromEnvironment('MOBILE_EVIDENCE_SAVE_QA')) {
      // In the system picker, cancel the first export and confirm the second.
      await tester.tap(find.text('Save'));
      await waitFor('Save canceled.');
      expect(await privateDirs(), existing);
      await tester.tap(find.text('Save'));
      await waitFor('File saved.');
      expect(await privateDirs(), existing);
      expect(fileReads, ['', '', '', 'download=1', 'download=1']);
      if (Platform.isAndroid) {
        expect(headReads, 3);
        headReads = 0;
        denyAfterPicker = true;
        await tester.tap(find.text('Save'));
        await waitFor('File unavailable');
        await waitFor('Canceled.');
        expect(headReads, 2);
        expect(find.text('Save'), findsNothing);
        expect(await privateDirs(), existing);
      }
    }
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
    session.dispose();
  });
}
