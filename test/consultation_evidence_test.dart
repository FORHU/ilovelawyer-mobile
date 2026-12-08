import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';
import 'session/native_session_test.dart' show TestVault, tokens, ok;

void evidenceWidgetFixtures() {
  // The mock can run during a native frame while WidgetTester owns the
  // asynchronous test guard. Check HTTP contracts outside WidgetTester.
  void verify(Object? actual, Object? expected) {
    if (!equals(expected).matches(actual, {})) {
      throw StateError('Fixture expected $expected, received $actual');
    }
  }

  testWidgets('withdrawal retries the old grant and revokes all its receipts', (
    tester,
  ) async {
    final revision = 'a' * 64;
    final posted = <(String, Object?)>[];
    var lost = true,
        committed = false,
        reshare = false,
        revokedRemotely = false;
    List<Map<String, Object?>> files() => [
      for (final id in ['first', 'duplicate'])
        {
          'shareId': id,
          'grantId': 'old-generation',
          'revisionId': revision,
          'filename': '$id.txt',
          'availability': committed ? 'unavailable' : 'available',
          'sizeBytes': 3,
          'actions': ['open', 'download'],
          'canWithdraw': !committed,
        },
      if (reshare)
        {
          'shareId': 'new',
          'grantId': 'new-generation',
          'revisionId': revision,
          'filename': 'new.txt',
          'availability': revokedRemotely ? 'unavailable' : 'available',
          'sizeBytes': 3,
          'actions': ['open', 'download'],
          'canWithdraw': !revokedRemotely,
        },
    ];
    final session = SessionController(
      vault: TestVault(),
      api: ApiClient(
        origin: 'https://fixture.invalid',
        transport: MockClient((r) async {
          final path = r.url.path;
          if (path.endsWith('/login')) return ok(tokens('KR'));
          verify(r.headers['Authorization'], 'Bearer first');
          if (path.endsWith('/r')) {
            return ok({
              'status': 'ENGAGED',
              'requestedLawyer': {'name': 'Named lawyer', 'id': 'l'},
            });
          }
          if (path.endsWith('/messages')) {
            return ok({
              'evidenceSharing': true,
              'data': files()
                  .map((f) => {'id': f['shareId'], 'attachment': f})
                  .toList(),
            });
          }
          if (path.endsWith('/evidence')) return ok({'items': files()});
          if (path.endsWith('/withdraw')) {
            posted.add((path, jsonDecode(r.body)));
            committed = true;
            if (lost) {
              lost = false;
              throw http.ClientException('reply lost after commit');
            }
            reshare = true;
            return http.Response('', 204);
          }
          throw StateError('Unexpected $path');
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
    await tester.pumpWidget(
      EvidenceScope(
        repository: repo,
        child: MaterialApp(
          home: ConsultationRequestPage(
            request: session.request,
            tenant: 'KR',
            requestId: 'r',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text, {int at = 0}) async {
      final target = find.text(text).at(at);
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('Withdraw sharing'), findsNothing);
    await tap('Shared evidence');
    expect(find.text('Withdraw sharing'), findsNWidgets(2));
    await tap('Withdraw sharing');
    expect(find.textContaining('Named lawyer'), findsWidgets);
    await tap('Cancel');
    expect(posted, isEmpty);
    await tap('Withdraw sharing');
    await tap('Withdraw');
    expect(find.text('Open'), findsNothing);
    await tap('Retry withdrawal');
    expect(posted, hasLength(2));
    for (final (path, payload) in posted) {
      expect(path, endsWith('/evidence/first/withdraw'));
      expect(payload, {'expectedGrantId': 'old-generation'});
    }
    expect(find.text('Retry withdrawal'), findsNothing);
    expect(find.text('Open'), findsWidgets);
    expect(find.text('Withdraw sharing'), findsOneWidget);
    revokedRemotely = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsNothing);
    expect(find.text('Withdraw sharing'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
    session.dispose();
  });

  for (final tenant in ['PH', 'UK legacy', 'UK off', 'UK', 'KR']) {
    testWidgets('$tenant engagement evidence contract', (tester) async {
      final market = tenant.split(' ').first;
      final enabled = tenant == 'UK' || tenant == 'KR';
      var stale = true, lost = true, closed = false, listed = false;
      String? rejectCode;
      final keys = <String>[];
      final v1 = 'a' * 64, v2 = 'b' * 64;
      final attachment = {
        'filename': 'shared.pdf',
        'revisionId': v1,
        'messageId': 'm',
        'contentType': 'application/pdf',
        'evidenceDate': null,
        'sharedAt': '2026-12-01',
        'sharedBy': {'id': 'client', 'name': 'Client'},
        'sizeBytes': 3,
        'shareId': 's',
        'availability': 'available',
        'actions': ['open', 'download'],
      };
      final session = SessionController(
        vault: TestVault(),
        api: ApiClient(
          origin: 'https://fixture.invalid',
          transport: MockClient((r) async {
            final path = r.url.path;
            if (path.endsWith('/login')) return ok(tokens(market));
            verify(r.headers['Authorization'], 'Bearer first');
            verify(r.headers['X-Client-Tenant'], market);
            if (path.endsWith('/r')) {
              return ok({
                'status': closed ? 'CLOSED' : 'ENGAGED',
                'engagedAt': 'today',
                'requestedLawyer': {'name': 'Named lawyer', 'id': 'l'},
              });
            }
            if (path.endsWith('/messages') && r.method == 'GET') {
              return ok({
                if (tenant != 'UK off') 'evidenceSharing': enabled && !closed,
                'data': [
                  {'body': 'ordinary'},
                  {
                    'body': '',
                    'document': {'filename': 'legacy.pdf'},
                  },
                  if (!closed)
                    {'id': 'm', 'attachment': attachment}
                  else
                    {
                      'id': 'm',
                      'document': {'name': 'past share.pdf'},
                    },
                ],
              });
            }
            verify(enabled, true);
            if (path.endsWith('/eligible')) {
              verify(r.url.queryParameters['limit'], '25');
              return ok({
                'items': [
                  {
                    'filename': 'chosen.pdf',
                    'documentId': 'd',
                    'revisionId': stale ? v1 : v2,
                  },
                ],
              });
            }
            if (path.endsWith('/evidence')) {
              if (!listed) {
                return http.Response('{"code":"EVIDENCE_NOT_FOUND"}', 404);
              }
              return ok({
                'items': r.url.queryParameters['cursor'] == null
                    ? [attachment]
                    : [],
                'nextCursor': r.url.queryParameters['cursor'] == null
                    ? 'opaque/+'
                    : null,
              });
            }
            if (path.endsWith('/messages') && r.method == 'POST') {
              keys.add(r.headers['Idempotency-Key']!);
              verify(jsonDecode(r.body), {
                'documentId': 'd',
                'expectedRevisionId': stale ? v1 : v2,
              });
              if (rejectCode != null) {
                return http.Response(
                  jsonEncode({'code': rejectCode}),
                  rejectCode == 'EVIDENCE_SHARE_INPUT' ? 400 : 409,
                );
              }
              if (stale) {
                stale = false;
                return http.Response('{"code":"EVIDENCE_REVISION_STALE"}', 409);
              }
              if (lost) {
                lost = false;
                throw http.ClientException('lost reply');
              }
              return ok({'attachment': attachment});
            }
            throw StateError('Unexpected $path');
          }),
        ),
      );
      await session.signIn(
        tenant: market,
        email: 'fixture',
        password: 'fixture',
        remember: true,
      );
      final repo = EvidenceRepository(session);
      Object? requestError;
      await tester.pumpWidget(
        EvidenceScope(
          repository: repo,
          child: MaterialApp(
            home: ConsultationRequestPage(
              request: (method, path, {body}) async {
                try {
                  return await session.request(method, path, body: body);
                } catch (e) {
                  requestError = e;
                  rethrow;
                }
              },
              tenant: market,
              requestId: 'r',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (
        var frame = 0;
        frame < 40 && find.text('ENGAGED').evaluate().isEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.text('ENGAGED'),
        findsOneWidget,
        reason: requestError?.toString(),
      );
      Future<void> tap(String text) async {
        final finder = find.text(text);
        if (finder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            finder,
            text == 'Refresh' ? 240 : -240,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('ordinary'), findsOneWidget);
      expect(find.text('legacy.pdf'), findsOneWidget);
      expect(find.text('shared.pdf'), findsOneWidget);
      expect(find.text('Open'), enabled ? findsOneWidget : findsNothing);
      expect(
        find.text('Shared evidence'),
        enabled ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Share a case file'),
        enabled ? findsOneWidget : findsNothing,
      );
      if (enabled) {
        await tap('Share a case file');
        await tap('chosen.pdf');
        expect(find.text('Send to Named lawyer?'), findsOneWidget);
        await tap('Cancel');
        expect(keys, isEmpty);
        Future<void> choose() async {
          await tap('Share a case file');
          await tap('chosen.pdf');
          await tap('Send file');
        }

        await choose();
        expect(find.textContaining('Choose a file again'), findsOneWidget);
        await choose();
        await tap('Refresh');
        await tap('Retry send');
        expect(keys.length, 3);
        expect(keys.first, isNot(keys[1]));
        expect(keys[1], keys[2]);
        for (final code in ['EVIDENCE_KEY_CONFLICT', 'EVIDENCE_SHARE_INPUT']) {
          rejectCode = code;
          await choose();
          expect(find.text('Retry send'), findsNothing);
          expect(
            find.textContaining(
              code == 'EVIDENCE_KEY_CONFLICT'
                  ? 'earlier send'
                  : 'could not be verified',
            ),
            findsOneWidget,
          );
        }
        rejectCode = null;
        await tap('Shared evidence');
        expect(find.text('Open'), findsOneWidget);
        listed = true;
        await tap('Retry');
        await tap('Load more');
        expect(find.text('Load more'), findsNothing);
        await tap('Reload files');
        expect(find.text('Load more'), findsOneWidget);
        await tap('Shared evidence');
        closed = true;
        await tap('Refresh');
        expect(find.text('Share a case file'), findsNothing);
        expect(find.text('Open'), findsNothing);
        expect(find.text('ordinary'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      repo.dispose();
      session.dispose();
    });
  }
}

void main() => evidenceWidgetFixtures();
