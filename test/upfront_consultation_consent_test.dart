import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

class _Vault implements SessionVault {
  @override
  Future<void> clear() async {}
  @override
  Future<SavedSession?> read() async => null;
  @override
  Future<void> write(SavedSession value) async {}
}

const _base = '/client/lawyer-requests';
const _requestedLawyer = {'id': 'l', 'name': 'Kim'};
const _permissions = [
  {'purpose': 'APPROVAL_CASE', 'text': 'Case copy after approval'},
  {'purpose': 'APPROVAL_SENSITIVE', 'text': 'Sensitive information'},
];

class _Fixture {
  _Fixture({this.renew = false});
  final bool renew;
  bool submitted = false;
  bool staleOnSend = false;
  bool loseResponse = false;
  bool malformedCapability = false;
  Completer<void>? delayEmptyScope;
  bool renewed = false;
  bool approvedAfterLostRenewal = false;
  final attempts = <({String? key, Map<String, dynamic> body})>[];
  final scopes = <Map<String, dynamic>>[];

  Future<http.Response> handle(http.Request request) async {
    http.Response reply(Object data, [int code = 200]) => http.Response(
      jsonEncode(data),
      code,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final path = request.url.path.substring('/api'.length);
    if (path == '/auth/native/login') {
      return reply({
        'tenantCode': 'KR',
        'user': {'id': 'client', 'role': 'USER'},
        'remember': false,
        'accessToken': 'fixture-access',
        'refreshToken': 'fixture-refresh',
      });
    }
    expectSync(request.headers['authorization'], 'Bearer fixture-access');
    expectSync(request.headers['x-client-app'], 'user');
    expectSync(request.headers['x-client-tenant'], 'KR');
    switch (path) {
      case '/client/cases':
        return reply([
          {'id': 'c', 'title': 'Case'},
        ]);
      case '$_base/eligibility':
        return reply({'eligible': true});
      case '/client/cases/c/consultation-preview':
        return reply({
          'summary': 'Proposed summary',
          'summaryVersion': 'summary1',
          'caseAreas': ['Housing'],
          'requestSummary': 'Only this brief is sent initially',
          'documents': [
            {'id': 'a', 'name': 'Selected.txt'},
            {'id': 'b', 'name': 'Private.txt'},
          ],
        });
      case '$_base/consent':
        expectSync(
          request.url.queryParameters['requestId'],
          renew ? 'r' : null,
        );
        return reply({
          'version': 'legacy',
          'sharingVersion': 'request-v1',
          'workflow': 'KR_DIRECT',
          'permissions': [
            {'purpose': 'AREA', 'text': 'Case area now'},
          ],
          'upfrontApproval': malformedCapability
              ? null
              : {
                  'mode': 'SCOPED_V1',
                  'consentVersion': 'scoped',
                  'sharingVersion': 'approval-v1',
                  'approvalPermissions': _permissions,
                },
        });
      case '/client/lawyers/l':
        return reply({..._requestedLawyer, 'registrationNumber': 'REG'});
      case '/client/cases/c/consultation-consent-scope':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        scopes.add(body);
        expectSync(body['requestId'], renew ? 'r' : null);
        final ids = body['sharedDocumentIds'] as List;
        if (delayEmptyScope case final delayed? when ids.isEmpty) {
          await delayed.future;
        }
        return reply({
          'scopeToken': ids.isEmpty ? 'empty' : 'selected',
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 5))
              .toIso8601String(),
          'summary': 'Verified scope',
          'documents': [
            if (ids.contains('a')) {'id': 'a', 'name': 'Selected.txt'},
            if (ids.contains('b')) {'id': 'b', 'name': 'Private.txt'},
          ],
          'shareConversation': body['shareConversation'],
          'lawyer': _requestedLawyer,
        });
      case _base:
      case '$_base/r/approval-consents':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        attempts.add((key: request.headers['idempotency-key'], body: body));
        if (staleOnSend) {
          staleOnSend = false;
          return reply({'code': 'CONSULTATION_SCOPE_STALE'}, 409);
        }
        if (renew) {
          if (approvedAfterLostRenewal && renewed) {
            return reply({'code': 'NOT_FOUND'}, 404);
          }
          renewed = true;
          if (approvedAfterLostRenewal) {
            throw http.ClientException('synthetic lost response');
          }
          return reply({'id': 'r'});
        }
        submitted = true;
        if (loseResponse) {
          loseResponse = false;
          throw http.ClientException('synthetic lost response');
        }
        return reply({'id': 'r'}, 201);
      case '$_base/r':
        expectSync(renew || submitted, isTrue);
        return reply({
          'id': 'r',
          'caseId': 'c',
          'workflow': 'KR_DIRECT',
          'status': approvedAfterLostRenewal && renewed ? 'ENGAGED' : 'CLAIMED',
          'requestedLawyer': _requestedLawyer,
          'approvalConsented': !renew || renewed,
          'approvalConsentState': {
            'mode': 'SCOPED_V1',
            'status': renew && !renewed ? 'STALE' : 'VALID',
            'generationId': renewed ? 'generation-2' : 'generation-1',
            'sharedDocumentIds': ['a'],
            'shareConversation': false,
          },
        });
      case '$_base/r/messages':
        return reply({'data': [], 'unread': 0});
    }
    fail('${request.method} $path');
  }

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(560, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final session = SessionController(
      api: ApiClient(
        origin: 'https://fixture.example.test',
        transport: MockClient(handle),
      ),
      vault: _Vault(),
    );
    await session.signIn(
      tenant: 'KR',
      email: 'client@example.test',
      password: 'fixture',
      remember: false,
    );
    final evidence = EvidenceRepository(session);
    addTearDown(() {
      evidence.dispose();
      session.dispose();
    });
    await t.pumpWidget(
      EvidenceScope(
        repository: evidence,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: ConsultationRequestPage(
            request: session.request,
            tenant: 'KR',
            requestId: renew ? 'r' : null,
            caseId: renew ? null : 'c',
            lawyer: renew ? null : _requestedLawyer,
          ),
        ),
      ),
    );
    await t.pump();
  }
}

final _submit = find.byKey(const Key('submit-consultation'));
final _area = find.byKey(const Key('permission-AREA'));
final _approval = find.byKey(const Key('permission-approval-APPROVAL_CASE'));
final _sensitive = find.byKey(
  const Key('permission-approval-APPROVAL_SENSITIVE'),
);
final _selected = find.byKey(const Key('share-file-a'));
final _transcript = find.byKey(const Key('share-conversation'));

Future<void> _show(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final scrollable = find.byType(Scrollable).first;
    t.state<ScrollableState>(scrollable).position.jumpTo(0);
    await t.pump();
    await t.scrollUntilVisible(finder, 220, scrollable: scrollable);
  }
  await t.ensureVisible(finder);
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await _show(t, finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

bool _canSubmit(WidgetTester t) =>
    t.widget<FilledButton>(_submit).onPressed != null;

void main() {
  testWidgets('signed KR Send retries the exact pinned scope and key', (
    t,
  ) async {
    final fixture = _Fixture()..loseResponse = true;
    await fixture.open(t);
    await t.pumpAndSettle();
    await _tap(t, _selected);
    await _tap(t, _transcript);
    await _tap(t, _area);
    await _tap(t, _approval);
    await _show(t, _submit);
    expect(_canSubmit(t), isFalse);
    await _tap(t, _sensitive);
    await _tap(t, _submit);
    expect(_canSubmit(t), isFalse);
    await _show(t, _selected);
    expect(t.widget<CheckboxListTile>(_selected).onChanged, isNull);
    await _tap(t, find.text('Retry'));
    expect(fixture.attempts.length, 2);
    expect(fixture.attempts.first.key, isNotEmpty);
    expect(fixture.attempts.last.key, fixture.attempts.first.key);
    expect(fixture.attempts.last.body, fixture.attempts.first.body);
    expect(fixture.attempts.first.body, {
      'lawyerId': 'l',
      'caseId': 'c',
      'summaryVersion': 'summary1',
      'sharedDocumentIds': ['a'],
      'shareConversation': true,
      'consentVersion': 'scoped',
      'consentAccepted': true,
      'note': '',
      'sharing': {
        'version': 'request-v1',
        'purposes': ['AREA'],
        'names': [],
      },
      'approvalConsent': {
        'sharingVersion': 'approval-v1',
        'purposes': ['APPROVAL_CASE', 'APPROVAL_SENSITIVE'],
        'scopeToken': 'selected',
      },
    });
    expect(_submit, findsNothing);
  });

  testWidgets('scope changes and stale Send require explicit review', (
    t,
  ) async {
    final delayed = Completer<void>();
    final fixture = _Fixture()
      ..delayEmptyScope = delayed
      ..staleOnSend = true;
    await fixture.open(t);
    await _show(t, _selected);
    await t.tap(_selected);
    await t.pump();
    delayed.complete();
    await t.pumpAndSettle();
    await _tap(t, _area);
    await _tap(t, _approval);
    await _tap(t, _sensitive);
    await _tap(t, _transcript);
    await _show(t, _submit);
    expect(_canSubmit(t), isFalse);
    await _tap(t, _approval);
    await _tap(t, _sensitive);
    await _tap(t, _submit);
    expect(
      fixture.attempts.single.body['approvalConsent']['scopeToken'],
      'selected',
    );
    expect(_canSubmit(t), isFalse);
    await _show(t, _selected);
    expect(t.widget<CheckboxListTile>(_selected).value, isTrue);
    expect(fixture.attempts.length, 1);
    await _tap(t, _area);
    await _tap(t, _approval);
    await _tap(t, _sensitive);
    final observer =
        t.state(find.byType(ConsultationRequestPage)) as WidgetsBindingObserver;
    observer.didChangeAppLifecycleState(AppLifecycleState.paused);
    observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(
      find.text('Could not update this request. Try again.'),
      findsNothing,
    );
    expect(fixture.scopes.last['shareConversation'], true);
    await _show(t, _submit);
    expect(_canSubmit(t), isFalse);
    expect(fixture.attempts.length, 1);
  });

  testWidgets('stale pending KR renegotiates the accepted generation', (
    t,
  ) async {
    final fixture = _Fixture(renew: true);
    await fixture.open(t);
    await t.pumpAndSettle();
    expect(_area, findsNothing);
    await _show(t, _selected);
    expect(t.widget<CheckboxListTile>(_selected).value, isTrue);
    await _show(t, _submit);
    expect(_canSubmit(t), isFalse);
    await _tap(t, _approval);
    await _tap(t, _sensitive);
    await _tap(t, _submit);
    expect(fixture.attempts.single.body, {
      'lawyerId': 'l',
      'expectedGenerationId': 'generation-1',
      'summaryVersion': 'summary1',
      'sharedDocumentIds': ['a'],
      'shareConversation': false,
      'approvalConsent': {
        'sharingVersion': 'approval-v1',
        'purposes': ['APPROVAL_CASE', 'APPROVAL_SENSITIVE'],
        'scopeToken': 'selected',
      },
    });
    expect(_submit, findsNothing);
  });

  testWidgets('lost renewal response reconciles after lawyer approval', (
    t,
  ) async {
    final fixture = _Fixture(renew: true)..approvedAfterLostRenewal = true;
    await fixture.open(t);
    await t.pumpAndSettle();
    await _tap(t, _approval);
    await _tap(t, _sensitive);
    await _tap(t, _submit);
    await _tap(t, find.text('Retry'));
    expect(find.text('ENGAGED'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(fixture.attempts.last.body, fixture.attempts.first.body);
  });

  testWidgets('malformed advertised capability never falls back to legacy', (
    t,
  ) async {
    final fixture = _Fixture()..malformedCapability = true;
    await fixture.open(t);
    await t.pumpAndSettle();
    expect(_submit, findsNothing);
    expect(fixture.attempts, isEmpty);
  });
}
