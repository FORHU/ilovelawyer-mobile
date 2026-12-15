import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence_file_card.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'session/native_session_test.dart' show TestVault, tokens;

void main() {
  const path = '/client/lawyer-requests/r/evidence/s/file?download=1';
  test(
    'downloads the authenticated Philippine summary using its story language and response length',
    () async {
      final session = SessionController(
        vault: TestVault(),
        api: ApiClient(
          origin: 'https://fixture.invalid',
          transport: MockClient.streaming((request, _) async {
            if (request.url.path.endsWith('/login')) {
              return http.StreamedResponse(
                Stream.value(utf8.encode(jsonEncode(tokens('PH')))),
                200,
              );
            }
            expect(request.url.path, '/api/client/cases/123/export');
            expect(request.url.query, 'lang=story');
            expect(request.headers['Authorization'], 'Bearer first');
            return http.StreamedResponse(
              Stream.value([37, 80, 68, 70]),
              200,
              contentLength: 4,
              headers: {'content-type': 'application/pdf'},
            );
          }),
        ),
      );
      await session.signIn(
        tenant: 'PH',
        email: 'fixture',
        password: 'fixture',
        remember: true,
      );
      final bytes = <int>[], done = Completer<void>();
      await session.readCaseSummary(
        '123',
        'story',
        abort: done.future,
        write: (chunk) async => bytes.addAll(chunk),
      );
      expect(utf8.decode(bytes), '%PDF');
      done.complete();
      session.dispose();
    },
  );

  for (final status in [
    'INTAKE_STALE',
    'INTAKE_RUNNING',
    'INTAKE_FAILED',
    'INTAKE_EMPTY',
  ]) {
    test(
      'case summary surfaces the authenticated export status $status',
      () async {
        final api = ApiClient(
          origin: 'https://fixture.invalid',
          transport: MockClient.streaming(
            (_, _) async => http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({'code': status}))),
              409,
            ),
          ),
        );
        final stop = Completer<void>();
        await expectLater(
          api.sendStream(
            '/client/cases/c/export',
            tenant: 'UK',
            accessToken: 'test',
            abort: stop.future,
          ),
          throwsA(
            isA<ApiException>().having((error) => error.code, 'code', status),
          ),
        );
        stop.complete();
        api.close();
      },
    );
  }

  for (final scenario in [
    'refresh',
    'redirect',
    'not found',
    'range',
    'storage',
    'short',
    'excess',
    'failed',
    'cancel',
    'signout',
    'too large',
    'second 401',
  ]) {
    test('bounded file stream: $scenario', () async {
      int reads = 0, refreshes = 0;
      final first = Completer<void>(),
          resume = Completer<void>(),
          cancel = Completer<void>();
      final written = <int>[];
      final session = SessionController(
        api: ApiClient(
          origin: 'https://fixture.invalid',
          transport: MockClient.streaming((request, body) async {
            expect(request.followRedirects, false);
            expect(request.headers['X-Client-Tenant'], 'UK');
            expect(request.headers['X-Client-App'], 'user');
            http.StreamedResponse json(Object data) => http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode(data))),
              200,
            );
            if (request.url.path.endsWith('/login')) return json(tokens('UK'));
            if (request.url.path.endsWith('/logout')) return json({});
            if (request.url.path.endsWith('/refresh')) {
              refreshes++;
              return json(tokens('UK', access: 'second'));
            }
            expect(request.url.toString(), 'https://fixture.invalid/api$path');
            reads++;
            expect(
              request.headers['Authorization'],
              refreshes > 0 ? 'Bearer second' : 'Bearer first',
            );
            if (scenario == 'second 401' ||
                scenario == 'refresh' && reads == 1) {
              return http.StreamedResponse(const Stream.empty(), 401);
            }
            final status = {
              'not found': 404,
              'range': 416,
              'storage': 503,
            }[scenario];
            if (status != null) {
              return http.StreamedResponse(const Stream.empty(), status);
            }
            if (scenario == 'redirect') {
              return http.StreamedResponse(
                const Stream.empty(),
                302,
                headers: {'location': 'https://elsewhere.invalid'},
              );
            }
            Stream<List<int>> bytes() async* {
              yield [1];
              if (scenario == 'short') return;
              if (scenario == 'failed') throw const FormatException();
              if (['cancel', 'signout'].contains(scenario)) await resume.future;
              yield scenario == 'excess' ? [2, 3] : [2];
            }

            return http.StreamedResponse(bytes(), 200);
          }),
        ),
        vault: TestVault(),
      );
      await session.signIn(
        tenant: 'UK',
        email: 'fixture',
        password: 'fixture',
        remember: true,
      );
      final result = session.readFile(
        path,
        abort: cancel.future,
        expectedSize: scenario == 'too large' ? 1024 * 1024 * 101 : 2,
        write: (bytes) async {
          written.addAll(bytes);
          if (!first.isCompleted) first.complete();
        },
      );
      if (scenario == 'refresh') {
        await result;
        expect(written, [1, 2]);
        expect(refreshes, 1);
        expect(reads, 2);
      } else {
        final check = expectLater(result, throwsA(anything));
        if (['cancel', 'signout'].contains(scenario)) {
          await first.future;
          if (scenario == 'signout') {
            await session.signOut();
          } else {
            cancel.complete();
          }
          resume.complete();
        }
        await check;
        expect(written, anyOf(isEmpty, [1]));
        expect(
          reads,
          scenario == 'too large'
              ? 0
              : scenario == 'second 401'
              ? 2
              : 1,
        );
        expect(refreshes, scenario == 'second 401' ? 1 : 0);
      }
      session.dispose();
    });
  }
  test(
    'Pre-handler refresh preserves the confirmed message body and key',
    () async {
      final copies = <String>[], keys = <String>[];
      final session = SessionController(
        vault: TestVault(),
        api: ApiClient(
          origin: 'https://fixture.invalid',
          transport: MockClient((request) async {
            if (request.url.path.endsWith('/login')) {
              return http.Response(jsonEncode(tokens('KR')), 200);
            }
            if (request.url.path.endsWith('/refresh')) {
              return http.Response(
                jsonEncode(tokens('KR', access: 'new')),
                200,
              );
            }
            expect(request.url.path, '/api/client/lawyer-requests/r/messages');
            copies.add(request.body);
            keys.add(request.headers['Idempotency-Key']!);
            return request.headers['Authorization'] == 'Bearer first'
                ? http.Response('{}', 401)
                : http.Response('{}', 200);
          }),
        ),
      );
      await session.signIn(
        tenant: 'KR',
        email: 'fixture',
        password: 'fixture',
        remember: true,
      );
      await session.requestWithKey(
        'POST',
        '/client/lawyer-requests/r/messages',
        body: {'documentId': 'd', 'expectedRevisionId': 'a' * 64},
        idempotencyKey: 'fixture-key',
      );
      expect(copies.length, 2);
      expect(copies.first, copies.last);
      expect(keys, ['fixture-key', 'fixture-key']);
      session.dispose();
    },
  );
  test('safe Unicode evidence filenames', () {
    expect(evidenceFilename('../폴더/증거.txt'), '증거.txt');
    expect(evidenceFilename('..'), 'document');
    expect(evidenceFilename('a:b?.pdf'), 'a_b_.pdf');
  });
}
