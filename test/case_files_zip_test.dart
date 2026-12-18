import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'session/native_session_test.dart' show TestVault, tokens;

/// A signed-in session whose export route answers with [respond].
Future<SessionController> signedIn(
  Future<http.StreamedResponse> Function(http.BaseRequest) respond,
) async {
  final session = SessionController(
    vault: TestVault(),
    api: ApiClient(
      origin: 'https://fixture.invalid',
      transport: MockClient.streaming((request, _) async {
        if (request.url.path.endsWith('/login')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode(tokens('UK')))),
            200,
          );
        }
        return respond(request);
      }),
    ),
  );
  await session.signIn(
    tenant: 'UK',
    email: 'fixture',
    password: 'fixture',
    remember: true,
  );
  return session;
}

void main() {
  test(
    'streams the case files zip with no length and reports progress',
    () async {
      final session = await signedIn((request) async {
        expect(request.url.path, '/api/client/cases/c1/export');
        expect(request.url.queryParameters, {'format': 'zip', 'lang': 'en'});
        return http.StreamedResponse(
          Stream.fromIterable([
            [80, 75, 3, 4],
            [1, 2, 3],
          ]),
          200,
          headers: {'content-type': 'application/zip'},
        );
      });
      final bytes = <int>[], seen = <int>[], done = Completer<void>();
      await session.readCaseFiles(
        'c1',
        'en',
        abort: done.future,
        write: (chunk) async => bytes.addAll(chunk),
        progress: seen.add,
      );
      expect(bytes, [80, 75, 3, 4, 1, 2, 3]);
      expect(seen, [4, 7]);
      done.complete();
      session.dispose();
    },
  );

  test('refuses an answer that is not a zip', () async {
    final session = await signedIn(
      (_) async => http.StreamedResponse(
        Stream.value([1]),
        200,
        headers: {'content-type': 'text/html'},
      ),
    );
    final done = Completer<void>();
    await expectLater(
      session.readCaseFiles(
        'c1',
        'en',
        abort: done.future,
        write: (_) async {},
      ),
      throwsA(isA<ApiException>()),
    );
    done.complete();
    session.dispose();
  });

  test('a rate-limited export reports 429', () async {
    final session = await signedIn(
      (_) async => http.StreamedResponse(const Stream.empty(), 429),
    );
    final done = Completer<void>();
    await expectLater(
      session.readCaseFiles(
        'c1',
        'en',
        abort: done.future,
        write: (_) async {},
      ),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 429),
      ),
    );
    done.complete();
    session.dispose();
  });

  test('a connection that breaks partway fails the download', () async {
    final session = await signedIn((_) async {
      final parts = StreamController<List<int>>();
      parts.add([80, 75, 3, 4]);
      parts.addError(http.ClientException('Connection closed'));
      unawaited(parts.close());
      return http.StreamedResponse(
        parts.stream,
        200,
        headers: {'content-type': 'application/zip'},
      );
    });
    final done = Completer<void>();
    await expectLater(
      session.readCaseFiles(
        'c1',
        'en',
        abort: done.future,
        write: (_) async {},
      ),
      throwsA(anything),
    );
    done.complete();
    session.dispose();
  });
}
