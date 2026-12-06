import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';

void main() {
  test(
    'dictation transmits binary multipart bytes with the current tenant and bearer session',
    () async {
      final audio = Uint8List.fromList([0, 128, 255]);
      final client = ApiClient(
        origin: 'https://api.example.com',
        transport: MockClient((request) async {
          expect(request.url.path, '/api/client/dictations');
          expect(request.method, 'POST');
          expect(request.followRedirects, false);
          expect(request.headers['Authorization'], 'Bearer example');
          expect(request.headers['X-Client-Tenant'], 'KR');
          expect(
            request.headers['Content-Type'],
            startsWith('multipart/form-data; boundary='),
          );
          final bytes = latin1.decode(request.bodyBytes);
          expect(bytes, contains('name="audio"; filename="dictation.wav"'));
          expect(bytes, contains('content-type: audio/wav'));
          expect(bytes, contains(latin1.decode(audio)));
          return http.Response('{"id":"job1"}', 202);
        }),
      );
      final upload = DictationUpload(audio);
      for (var i = 0; i < 2; i++) {
        expect(
          await client.send(
            'POST',
            '/client/dictations',
            tenant: 'KR',
            accessToken: 'example',
            body: upload,
          ),
          {'id': 'job1'},
        );
      }
      client.close();
    },
  );
}
