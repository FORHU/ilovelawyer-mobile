import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/lawyer_invite.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

typedef Json = Map<String, dynamic>;

const current = 'GET /client/lawyer-invites?caseId=c1';
final now = DateTime.utc(2026, 12, 15, 12);
final later = now.add(const Duration(days: 10)).toIso8601String();
final earlier = now.subtract(const Duration(days: 1)).toIso8601String();

/// A scripted API: [answers] by "METHOD path" (a function answers from the body), recording calls.
class Api {
  Api(this.answers);
  final Map<String, Object?> answers;
  final calls = <(String, Object?)>[];
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add(('$method $path', body));
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    if (answer is Object? Function(Object?)) return answer(body);
    return answer;
  }

  Object? bodyOf(String call) => calls.lastWhere((c) => c.$1 == call).$2;
  bool sent(String call) => calls.any((c) => c.$1 == call);
}

Json invite(String status, {String? email, String? expiresAt}) => {
  'status': status,
  'email': email,
  'expiresAt': expiresAt ?? later,
  'acceptedAt': null,
  'revokedAt': null,
};

class Seen {
  final shared = <String>[];
  final copied = <String>[];
}

Future<Seen> show(
  WidgetTester tester,
  Api api, {
  bool canShare = true,
  Locale locale = const Locale('en'),
  String tenant = 'UK',
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final seen = Seen();
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            InviteOwnLawyerCard(
              request: api.request,
              caseId: 'c1',
              tenant: tenant,
              now: () => now,
              share: (text) async {
                if (canShare) seen.shared.add(text);
                return canShare;
              },
              copy: (text) async => seen.copied.add(text),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return seen;
}

Finder key(String k) => find.byKey(ValueKey(k));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump();
}

/// Ends the test without the pending invite's poll still waiting.
Future<void> done(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  test('an expired or revoked invite offers a new one', () {
    LawyerInvite of(Json json) => LawyerInvite.from(json);
    expect(inviteState(null, now), InviteState.offer);
    expect(inviteState(of(invite('PENDING')), now), InviteState.pending);
    // Still PENDING to the API, but past its expiry: nobody opened it.
    expect(
      inviteState(of(invite('PENDING', expiresAt: earlier)), now),
      InviteState.offer,
    );
    expect(inviteState(of(invite('REVOKED')), now), InviteState.offer);
    expect(inviteState(of(invite('EXPIRED')), now), InviteState.offer);
    expect(inviteState(of(invite('ACCEPTED')), now), InviteState.accepted);
  });

  test('the link opens the site’s lawyer app at the case preview', () {
    expect(lawyerSite('KR').toString(), 'https://kr-dev.ilovelawyer.com');
    expect(
      inviteUrl(Uri.parse('https://uk.ilovelawyer.com'), 'a b'),
      'https://uk.ilovelawyer.com/invite/a%20b',
    );
  });

  testWidgets('a client shares an invite link', (tester) async {
    var created = false;
    final api = Api({
      current: (_) => created ? invite('PENDING') : null,
      'POST /client/lawyer-invites/link': (_) {
        created = true;
        return {'token': 'tok1', 'expiresAt': later};
      },
    });
    final seen = await show(tester, api);
    expect(find.text('Invite your own lawyer'), findsOneWidget);
    await tap(tester, key('invite-share-link'));
    expect(api.bodyOf('POST /client/lawyer-invites/link'), {'caseId': 'c1'});
    expect(seen.shared, ['https://uk-dev.ilovelawyer.com/invite/tok1']);
    expect(seen.copied, isEmpty);
    // Now pending, with the link kept on the card to copy or share again.
    expect(
      find.text('Anyone with the link can join as your lawyer.'),
      findsOneWidget,
    );
    expect(
      find.text('https://uk-dev.ilovelawyer.com/invite/tok1'),
      findsOneWidget,
    );
    await tap(tester, key('invite-link-copy'));
    expect(seen.copied, ['https://uk-dev.ilovelawyer.com/invite/tok1']);
    expect(find.text('Copied!'), findsOneWidget);
    await done(tester);
  });

  testWidgets('without a share sheet the link is copied instead', (
    tester,
  ) async {
    final api = Api({
      current: null,
      'POST /client/lawyer-invites/link': {'token': 'tok2', 'expiresAt': later},
    });
    final seen = await show(tester, api, canShare: false, tenant: 'PH');
    await tap(tester, key('invite-share-link'));
    expect(seen.copied, ['https://ph-dev.ilovelawyer.com/invite/tok2']);
    await tap(tester, key('invite-copy-link'));
    expect(seen.copied.length, 2);
    expect(find.text('Copied!'), findsWidgets);
  });

  testWidgets('a client invites a lawyer by email and can revoke it', (
    tester,
  ) async {
    Json? live;
    final api = Api({
      current: (_) => live,
      'POST /client/lawyer-invites/email': (Object? body) {
        live = invite('PENDING', email: (body as Json)['email'] as String);
        return {'token': 'tok3', 'expiresAt': later};
      },
      'POST /client/lawyer-invites/revoke': (_) {
        live = invite('REVOKED', email: live!['email'] as String);
        return null;
      },
    });
    await show(tester, api);
    await tester.enterText(key('invite-email'), 'not an email');
    await tap(tester, key('invite-send'));
    expect(find.text('Enter the lawyer’s email address.'), findsOneWidget);
    expect(api.sent('POST /client/lawyer-invites/email'), isFalse);

    await tester.enterText(key('invite-email'), ' lawyer@firm.example ');
    await tap(tester, key('invite-send'));
    expect(api.bodyOf('POST /client/lawyer-invites/email'), {
      'caseId': 'c1',
      'email': 'lawyer@firm.example',
    });
    expect(find.text('Invited lawyer@firm.example'), findsOneWidget);
    expect(key('invite-email'), findsNothing);

    await tap(tester, key('invite-revoke'));
    expect(api.bodyOf('POST /client/lawyer-invites/revoke'), {'caseId': 'c1'});
    // Revoked folds back into a new offer.
    expect(key('invite-share-link'), findsOneWidget);
    expect(key('invite-email'), findsOneWidget);
  });

  testWidgets('an invite nobody opened before it expired is offered again', (
    tester,
  ) async {
    final api = Api({
      current: invite('PENDING', email: 'old@firm.example', expiresAt: earlier),
    });
    await show(tester, api);
    expect(find.textContaining('old@firm.example'), findsNothing);
    expect(key('invite-share-link'), findsOneWidget);
  });

  testWidgets('a lawyer who accepted has joined', (tester) async {
    await show(tester, Api({current: invite('ACCEPTED')}));
    expect(find.text('Your lawyer has joined this case.'), findsOneWidget);
    expect(key('invite-share-link'), findsNothing);
    expect(key('invite-revoke'), findsNothing);
  });

  testWidgets('failures say so and leave the card usable', (tester) async {
    final api = Api({
      current: null,
      'POST /client/lawyer-invites/link': const ApiException(500, 'down'),
      'POST /client/lawyer-invites/email': const ApiException(400, 'bad'),
    });
    final seen = await show(tester, api);
    await tap(tester, key('invite-copy-link'));
    expect(
      find.text('Couldn’t create the invite link. Try again.'),
      findsOneWidget,
    );
    expect(seen.copied, isEmpty);
    await tester.enterText(key('invite-email'), 'lawyer@firm.example');
    await tap(tester, key('invite-send'));
    expect(find.text('Couldn’t send the invite. Try again.'), findsOneWidget);
    expect(key('invite-send'), findsOneWidget);
  });

  testWidgets('Korean clients see the card in Korean', (tester) async {
    await show(
      tester,
      Api({current: invite('PENDING', email: 'lawyer@firm.example')}),
      locale: const Locale('ko'),
      tenant: 'KR',
    );
    expect(find.text('직접 변호사 초대하기'), findsOneWidget);
    expect(find.text('lawyer@firm.example 초대함'), findsOneWidget);
    expect(find.text('초대 취소'), findsOneWidget);
    await done(tester);
  });
}
