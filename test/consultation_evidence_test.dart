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
