import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// Answers Google sign-in from a script of responses, one per call.
class GoogleAccounts extends Fake implements SessionController {
  GoogleAccounts(this.google, {this.link});
  final List<Object> google;
  final List<Object>? link;
  final googleCalls = <Map<String, Object?>>[];
  final linkCalls = <Map<String, Object?>>[];

  /// The acceptedTerms of each Google call, in order.
  final termsSent = <bool>[];

  @override
  Future<bool> signInWithGoogle({
    required String tenant,
    required String idToken,
    required bool remember,
    bool acceptedTerms = false,
    bool confirmedAdult = false,
  }) async {
    termsSent.add(acceptedTerms);
    googleCalls.add({
      'tenant': tenant,
      'idToken': idToken,
      'remember': remember,
      'confirmedAdult': confirmedAdult,
    });
    final next = google.removeAt(0);
    if (next is ApiException) throw next;
    return next as bool;
  }

  @override
  Future<void> linkGoogle({
    required String tenant,
    required String idToken,
    required String password,
    required bool remember,
  }) async {
    linkCalls.add({
      'tenant': tenant,
      'idToken': idToken,
      'password': password,
      'remember': remember,
    });
    final next = link!.removeAt(0);
    if (next is ApiException) throw next;
  }
}

const linkRequired = ApiException(
  409,
  'conflict',
  code: 'GOOGLE_LINK_REQUIRED',
  details: {'code': 'GOOGLE_LINK_REQUIRED', 'email': 'client@example.com'},
);
const ageRequired = ApiException(428, 'age', code: 'AGE_CONFIRMATION_REQUIRED');
const termsRequired = ApiException(
  428,
  'terms',
  code: 'TERMS_ACCEPTANCE_REQUIRED',
);

Widget app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

final googleButton = find.byKey(const ValueKey('google-sign-in'));

void main() {
  testWidgets(
    'UK sign-in connects Google to the password account after the client enters its password',
    (tester) async {
      final session = GoogleAccounts(
        [linkRequired],
        link: [const ApiException(401, 'bad'), true],
      );
      var tokens = 0;
      await tester.pumpWidget(
        app(
          SessionSignInPage(
            session: session,
            initialTenant: 'UK',
            googleIdToken: () async => 'id-${++tokens}',
          ),
        ),
      );
      await tap(tester, find.text('Keep me logged in on this device'));
      await tap(tester, googleButton);
      expect(session.googleCalls.single, {
        'tenant': 'UK',
        'idToken': 'id-1',
        'remember': true,
        'confirmedAdult': false,
      });
      expect(find.text('Connect Google'), findsWidgets);
      expect(
        find.textContaining('client@example.com', findRichText: true),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).last, 'wrong');
      await tap(tester, find.widgetWithText(FilledButton, 'Connect Google'));
      expect(find.text('Incorrect password.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'Right-Pass-1');
      await tap(tester, find.widgetWithText(FilledButton, 'Connect Google'));
      expect(session.linkCalls.last, {
        'tenant': 'UK',
        'idToken': 'id-1',
        'password': 'Right-Pass-1',
        'remember': true,
      });
      expect(find.byType(AlertDialog), findsNothing);
      expect(tokens, 1);
    },
  );

  testWidgets(
    'KR sign-in asks 18+ in Korean before creating a Google account, then retries the same token',
    (tester) async {
      final session = GoogleAccounts([ageRequired, true]);
      await tester.pumpWidget(
        app(
          SessionSignInPage(
            session: session,
            initialTenant: 'KR',
            googleIdToken: () async => 'kr-token',
          ),
        ),
      );
      await tap(tester, find.text('Google로 계속하기'));
      expect(find.text('한 단계만 더 남았습니다'), findsOneWidget);
      final next = find.widgetWithText(FilledButton, '계속');
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      await tap(tester, find.text('본인은 만 18세 이상임을 확인합니다.'));
      await tap(tester, next);
      expect(session.googleCalls.map((c) => c['confirmedAdult']), [
        false,
        true,
      ]);
      expect(session.googleCalls.map((c) => c['idToken']).toSet(), {
        'kr-token',
      });
    },
  );

  testWidgets('declining the 18+ step creates nothing and shows no error', (
    tester,
  ) async {
    final session = GoogleAccounts([ageRequired]);
    await tester.pumpWidget(
      app(
        SessionSignInPage(
          session: session,
          initialTenant: 'KR',
          googleIdToken: () async => 'kr-token',
        ),
      ),
    );
    await tap(tester, googleButton);
    // The 18+ check is a small sheet; its × declines.
    await tap(tester, find.byKey(const Key('brand-sheet-close')));
    expect(session.googleCalls, hasLength(1));
    expect(find.text('한 단계만 더 남았습니다'), findsNothing);
  });

  testWidgets('Google needs a market first on the sign-in page', (
    tester,
  ) async {
    final session = GoogleAccounts([]);
    var asked = false;
    await tester.pumpWidget(
      app(
        SessionSignInPage(
          session: session,
          googleIdToken: () async {
            asked = true;
            return 'token';
          },
        ),
      ),
    );
    await tap(tester, googleButton);
    expect(asked, false);
    expect(session.googleCalls, isEmpty);
  });

  testWidgets(
    'KR sign-up sends the ticked 18+ box with the token, and a closed chooser does nothing',
    (tester) async {
      final session = GoogleAccounts([true]);
      String? token;
      await tester.pumpWidget(
        app(
          AccountFlowPage(
            session: session,
            tenant: 'KR',
            path: Uri.parse('/signup'),
            onTerms: (_, _) async => true,
            onSignIn: () {},
            googleIdToken: () async => token,
          ),
        ),
      );
      await tap(tester, find.text('Google로 계속하기'));
      expect(session.googleCalls, isEmpty);

      token = 'signup-token';
      await tap(tester, find.text('본인은 만 18세 이상임을 확인합니다.'));
      await tap(tester, find.text('Google로 계속하기'));
      expect(session.googleCalls.single, {
        'tenant': 'KR',
        'idToken': 'signup-token',
        'remember': true,
        'confirmedAdult': true,
      });
      expect(find.byType(AlertDialog), findsNothing);
      // The Terms box wasn't ticked, so a new account would be asked for them first.
      expect(session.termsSent, [false]);
    },
  );

  testWidgets(
    'sign-in asks a new Google account to agree to the Terms, then retries the same token',
    (tester) async {
      final session = GoogleAccounts([termsRequired, ageRequired, true]);
      final shown = <String>[];
      await tester.pumpWidget(
        app(
          SessionSignInPage(
            session: session,
            initialTenant: 'KR',
            onTerms: (market) async {
              shown.add(market);
              return true;
            },
            googleIdToken: () async => 'kr-token',
          ),
        ),
      );
      await tap(tester, googleButton);
      expect(shown, ['KR']);
      expect(session.termsSent, [false, true]);
      // Then the 18+ step, keeping the Terms already agreed.
      await tap(tester, find.text('본인은 만 18세 이상임을 확인합니다.'));
      await tap(tester, find.widgetWithText(FilledButton, '계속'));
      expect(session.termsSent, [false, true, true]);
      expect(session.googleCalls.map((c) => c['idToken']).toSet(), {
        'kr-token',
      });
    },
  );

  testWidgets('closing the Terms without agreeing creates nothing', (
    tester,
  ) async {
    final session = GoogleAccounts([termsRequired]);
    await tester.pumpWidget(
      app(
        SessionSignInPage(
          session: session,
          initialTenant: 'UK',
          onTerms: (_) async => false,
          googleIdToken: () async => 'uk-token',
        ),
      ),
    );
    await tap(tester, googleButton);
    expect(session.termsSent, [false]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.text('Agree to the Terms of Service to create an account.'),
      findsNothing,
    );
  });

  testWidgets(
    'sign-up sends the Terms already agreed on the form with the token',
    (tester) async {
      final session = GoogleAccounts([true]);
      var shown = 0;
      await tester.pumpWidget(
        app(
          AccountFlowPage(
            session: session,
            tenant: 'UK',
            path: Uri.parse('/signup'),
            onTerms: (_, _) async {
              shown++;
              return true;
            },
            onSignIn: () {},
            googleIdToken: () async => 'uk-token',
          ),
        ),
      );
      await tap(tester, find.text('I agree to the Terms of Service.'));
      expect(shown, 1);
      await tap(tester, googleButton);
      expect(session.termsSent, [true]);
    },
  );

  testWidgets('PH sign-up explains an account from another market', (
    tester,
  ) async {
    final session = GoogleAccounts([
      const ApiException(409, 'site', code: 'WRONG_SITE'),
    ]);
    var terms = false;
    await tester.pumpWidget(
      app(
        AccountFlowPage(
          session: session,
          tenant: 'PH',
          path: Uri.parse('/signup'),
          onTerms: (_, _) async => terms = true,
          onSignIn: () {},
          googleIdToken: () async => 'ph-token',
        ),
      ),
    );
    await tap(tester, googleButton);
    expect(
      find.text('This account belongs to another market.'),
      findsOneWidget,
    );
    expect(session.googleCalls.single['confirmedAdult'], false);
    await tap(
      tester,
      find.text(
        'A new account asks you to agree to the Terms of Service first.',
      ),
    );
    expect(terms, true);
  });
}
