import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';

class TestVault implements SessionVault {
  SavedSession? saved;
  @override
  Future<SavedSession?> read() async => saved;
  @override
  Future<void> write(SavedSession value) async {
    saved = value;
  }

  @override
  Future<void> clear() async {
    saved = null;
  }
}

http.Response ok(Object data) => http.Response(jsonEncode(data), 200);
Map<String, dynamic> tokens(
  String market, {
  String id = 'fixture-client',
  String access = 'first',
  String refresh = 'fixture-refresh',
  bool remember = true,
}) => {
  'tenantCode': market,
  'user': {'id': id, 'role': 'USER'},
  'accessToken': access,
  'refreshToken': refresh,
  'remember': remember,
};
void main() {
  late TestVault vault;
  setUp(() => vault = TestVault());
  SessionController create(
    Future<http.Response> Function(http.Request) handler, {
    String origin = 'https://test.invalid',
    bool native = true,
  }) => SessionController(
    api: ApiClient(origin: origin, transport: MockClient(handler)),
    vault: vault,
    supportsNativeAuth: native,
  );
  Future<void> login(
    SessionController c,
    String tenant, {
    bool remember = true,
  }) => c.signIn(
    tenant: tenant,
    email: ' client@example.invalid ',
    password: 'test-only',
    remember: remember,
  );
  for (final market in ['KR', 'UK', 'PH']) {
    test('sign in, authorize, restore and logout $market', () async {
      final seen = <String>[];
      final c = create((r) async {
        seen.add(r.url.path);
        expect(r.headers['X-Client-Tenant'], market);
        expect(r.headers['X-Client-App'], 'user');
        expect(r.followRedirects, false);
        switch (r.url.path) {
          case '/api/auth/native/login':
            expect(jsonDecode(r.body)['email'], 'client@example.invalid');
            return ok(tokens(market));
          case '/api/auth/native/refresh':
            expect(jsonDecode(r.body)['refreshToken'], 'fixture-refresh');
            return ok(tokens(market, refresh: 'rotated', access: 'new'));
          case '/api/auth/native/logout':
            expect(jsonDecode(r.body)['refreshToken'], 'rotated');
            return ok({});
          case '/api/client/cases':
            expect(r.headers['authorization'], 'Bearer first');
            return ok([]);
          default:
            fail('Unexpected path ${r.url.path}');
        }
      });
      await login(c, market);
      expect(c.signedIn, true);
      expect(vault.saved?.tenant, market);
      expect(vault.saved?.refreshToken, 'fixture-refresh');
      expect(await c.request('GET', '/client/cases'), isEmpty);
      final d = create((r) async {
        expect(r.headers['X-Client-Tenant'], market);
        if (r.url.path.endsWith('/refresh')) {
          return ok(tokens(market, refresh: 'rotated', access: 'new'));
        }
        expect(r.url.path.endsWith('/logout'), true);
        expect(jsonDecode(r.body)['refreshToken'], 'rotated');
        return ok({});
      });
      await d.restore();
      expect(d.signedIn, true);
      expect(d.userId, 'fixture-client');
      expect(vault.saved?.refreshToken, 'rotated');
      await d.signOut();
      expect(vault.saved, isNull);
      expect(d.signedIn, false);
      expect(seen.length, 2);
    });
  }
  test(
    'wrong tenant response and browser mode cannot establish a session',
    () async {
      final c = create((_) async => ok(tokens('PH')));
      await expectLater(login(c, 'KR'), throwsA(isA<ApiException>()));
      expect(c.signedIn, false);
      expect(vault.saved, isNull);
      final browser = create(
        (_) async => fail('network should remain unused'),
        native: false,
      );
      await expectLater(login(browser, 'KR'), throwsA(isA<ApiException>()));
      await browser.restore();
      expect(browser.signedIn, false);
    },
  );
  test(
    'one refresh for parallel 401s; JSON writes are not replayed on network failure',
    () async {
      final result = Completer<http.Response>();
      int rotations = 0, posts = 0;
      final c = create((r) async {
        if (r.url.path.endsWith('/login')) return ok(tokens('UK'));
        if (r.url.path.endsWith('/refresh')) {
          rotations++;
          return result.future;
        }
        if (r.method == 'POST') {
          posts++;
          throw http.ClientException('offline');
        }
        if (r.headers['authorization'] == 'Bearer first') {
          return http.Response('{}', 401);
        }
        return ok({'accepted': true});
      });
      await login(c, 'UK');
      final reads = Future.wait([
        c.request('GET', '/client/cases'),
        c.request('GET', '/client/cases'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(rotations, 1);
      result.complete(ok(tokens('UK', access: 'second', refresh: 'new')));
      expect((await reads).length, 2);
      expect(vault.saved?.refreshToken, 'new');
      await expectLater(
        c.request('POST', '/client/cases', body: {}),
        throwsA(isA<ApiException>()),
      );
      expect(posts, 1);
    },
  );
  test('logout during a rotation cannot restore the old session', () async {
    final rotating = Completer<void>();
    final reply = Completer<http.Response>();
    final c = create((r) async {
      if (r.url.path.endsWith('/login')) return ok(tokens('KR'));
      if (r.url.path.endsWith('/refresh')) {
        rotating.complete();
        return reply.future;
      }
      if (r.url.path.endsWith('/logout')) return ok({});
      return http.Response('{}', 401);
    });
    await login(c, 'KR');
    final read = expectLater(
      c.request('GET', '/client/cases'),
      throwsA(isA<ApiException>()),
    );
    await rotating.future;
    await c.signOut();
    reply.complete(ok(tokens('KR', access: 'second', refresh: 'new')));
    await read;
    expect(c.signedIn, false);
    expect(vault.saved, isNull);
  });
  test(
    'restoration rejects changed account and preserves saved data on network outage',
    () async {
      vault.saved = const SavedSession('PH', 'a', 'refresh');
      final offline = create(
        (_) async => throw http.ClientException('offline'),
      );
      await offline.restore();
      expect(offline.restoreError, isNotNull);
      expect(offline.signedIn, false);
      expect(vault.saved?.userId, 'a');
      final mismatch = create((_) async => ok(tokens('PH', id: 'b')));
      await mismatch.restore();
      expect(mismatch.signedIn, false);
      expect(vault.saved, isNull);
    },
  );
  test(
    'temporary sessions remain in memory and foreign hosts cannot receive authenticated requests',
    () async {
      int calls = 0;
      final c = create((r) async {
        calls++;
        return ok(tokens('KR', remember: false));
      });
      await login(c, 'KR', remember: false);
      expect(c.signedIn, true);
      expect(vault.saved, isNull);
      for (final path in [
        'https://somewhere.invalid/',
        '//somewhere.invalid/private',
        '/\\somewhere.invalid',
        '/api/%2Felsewhere',
      ]) {
        await expectLater(c.request('GET', path), throwsA(isA<ApiException>()));
      }
      expect(calls, 1);
      final insecure = create(
        (_) async => fail('refuse insecure production host'),
        origin: 'http://api.example.invalid',
      );
      await expectLater(login(insecure, 'KR'), throwsA(isA<ApiException>()));
    },
  );
  test(
    'requests authorized before session revocation cannot return case data later',
    () async {
      final started = Completer<void>();
      final lateReply = Completer<http.Response>();
      final c = create((r) async {
        if (r.url.path.endsWith('/login')) return ok(tokens('PH'));
        if (r.url.path.endsWith('/slow')) {
          started.complete();
          return lateReply.future;
        }
        return http.Response('{}', 401);
      });
      await login(c, 'PH');
      final lateRequest = expectLater(
        c.request('GET', '/client/slow'),
        throwsA(isA<ApiException>()),
      );
      await started.future;
      await expectLater(
        c.request('GET', '/client/cases'),
        throwsA(isA<ApiException>()),
      );
      lateReply.complete(ok({'shouldNotRender': true}));
      await lateRequest;
      expect(c.signedIn, false);
    },
  );

  for (final market in ['KR', 'UK', 'PH']) {
    test(
      'Google sign-in on $market sends the ID token and keeps the session',
      () async {
        final bodies = <Map<String, dynamic>>[];
        final c = create((r) async {
          expect(r.url.path, '/api/auth/native/google');
          expect(r.headers['X-Client-Tenant'], market);
          bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
          return ok({...tokens(market, remember: false), 'isNewAccount': true});
        });
        final created = await c.signInWithGoogle(
          tenant: market,
          idToken: 'google-id-token',
          remember: false,
          acceptedTerms: true,
          confirmedAdult: market == 'KR',
        );
        expect(created, true);
        expect(bodies.single, {
          'idToken': 'google-id-token',
          'remember': false,
          'acceptedTerms': true,
          if (market == 'KR') 'confirmedAdult': true,
        });
        expect(c.signedIn, true);
        expect(c.tenantCode, market);
        expect(vault.saved, isNull);
      },
    );
  }

  test(
    'Google link-required carries the account email; linking signs in',
    () async {
      final c = create((r) async {
        switch (r.url.path) {
          case '/api/auth/native/google':
            return http.Response(
              jsonEncode({
                'message': 'Email already registered',
                'code': 'GOOGLE_LINK_REQUIRED',
                'email': 'client@example.invalid',
              }),
              409,
            );
          case '/api/auth/native/google/link':
            expect(jsonDecode(r.body), {
              'idToken': 'google-id-token',
              'password': 'test-only',
              'remember': true,
            });
            return ok(tokens('PH'));
        }
        fail(r.url.path);
      });
      try {
        await c.signInWithGoogle(
          tenant: 'PH',
          idToken: 'google-id-token',
          remember: true,
        );
        fail('expected GOOGLE_LINK_REQUIRED');
      } on ApiException catch (e) {
        expect(e.code, 'GOOGLE_LINK_REQUIRED');
        expect(e.details?['email'], 'client@example.invalid');
      }
      expect(c.signedIn, false);
      await c.linkGoogle(
        tenant: 'PH',
        idToken: 'google-id-token',
        password: 'test-only',
        remember: true,
      );
      expect(c.signedIn, true);
      expect(vault.saved?.tenant, 'PH');
    },
  );

  test(
    'Google sign-in sends acceptedTerms only once the Terms were agreed',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final c = create((r) async {
        bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({'message': 'Terms', 'code': 'TERMS_ACCEPTANCE_REQUIRED'}),
          428,
        );
      });
      await expectLater(
        c.signInWithGoogle(tenant: 'UK', idToken: 't', remember: true),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'TERMS_ACCEPTANCE_REQUIRED',
          ),
        ),
      );
      expect(bodies.single.containsKey('acceptedTerms'), false);
      expect(c.signedIn, false);
    },
  );

  test('Google sign-in refuses a session for another market', () async {
    final c = create((r) async => ok(tokens('UK')));
    await expectLater(
      c.signInWithGoogle(tenant: 'KR', idToken: 't', remember: true),
      throwsA(isA<ApiException>()),
    );
    expect(c.signedIn, false);
  });
}
