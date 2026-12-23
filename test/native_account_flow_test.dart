import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class Accounts extends Fake implements SessionController {
  Accounts({this.failures = const {}, this.verifyFailure});

  /// A refusal for an account path (without its query), answered once.
  final Map<String, ApiException> failures;
  final ApiException? verifyFailure;
  final calls = <(String, String, String, Object?)>[];
  final verified = <Map<String, Object?>>[];
  @override
  Future<dynamic> accountRequest(
    String tenant,
    String method,
    String path, {
    Object? body,
  }) async {
    calls.add((tenant, method, path, body));
    final refusal = failures[path];
    if (refusal != null) throw refusal;
    return path.startsWith('/auth/native/reset-password/validate')
        ? {'valid': true}
        : {};
  }

  @override
  Future<void> verifyEmail({
    required String tenant,
    required String email,
    required String code,
    bool remember = true,
  }) async {
    verified.add({
      'tenant': tenant,
      'email': email,
      'code': code,
      'remember': remember,
    });
    if (verifyFailure != null) throw verifyFailure!;
  }
}

Future<void> pumpPage(
  WidgetTester tester,
  Accounts api, {
  required String tenant,
  required String path,
  Future<bool> Function()? terms,
  VoidCallback? onSignIn,
  VoidCallback? onPrivacy,
}) => tester.pumpWidget(
  MaterialApp(
    home: AccountFlowPage(
      session: api,
      tenant: tenant,
      path: Uri.parse(path),
      onTerms: (_, _) => (terms ?? () async => true)(),
      onSignIn: onSignIn ?? () {},
      onPrivacy: onPrivacy,
    ),
  ),
);

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Name, email and password on the sign-up form.
Future<void> fillSignup(
  WidgetTester tester, {
  String password = 'FixturePassword1!',
}) async {
  await tester.enterText(find.byType(TextFormField).at(0), 'Sample User');
  await tester.enterText(
    find.byType(TextFormField).at(1),
    'Person@Example.com',
  );
  await tester.enterText(find.byType(TextFormField).at(2), password);
  await tester.pump();
}

final submit = find.byType(FilledButton);
final termsCheck = find.byKey(const ValueKey('terms-check'));
final adultCheck = find.byKey(const ValueKey('adult-check'));

bool ticked(WidgetTester tester, Finder f) =>
    tester.widget<CheckboxListTile>(f).value == true;

void main() {
  testWidgets(
    'Korean sign-up reads the Terms, confirms 18+, then the code signs in',
    (tester) async {
      final api = Accounts();
      var privacy = false;
      await pumpPage(
        tester,
        api,
        tenant: 'KR',
        path: '/signup',
        onPrivacy: () => privacy = true,
      );
      await fillSignup(tester);
      await tap(tester, submit);
      expect(api.calls, isEmpty);
      expect(find.text('이용약관에 동의해야 합니다.'), findsOneWidget);

      // Agreeing at the end of the Terms ticks the box.
      await tap(tester, termsCheck);
      expect(ticked(tester, termsCheck), true);
      await tap(tester, submit);
      expect(api.calls, isEmpty);
      expect(find.text('계정을 만들려면 만 18세 이상임을 확인해 주세요.'), findsOneWidget);

      final note = find.textContaining('개인정보처리방침', findRichText: true);
      await tester.ensureVisible(note);
      await tester.tapOnText(find.textRange.ofSubstring('개인정보처리방침'));
      await tester.pumpAndSettle();
      expect(privacy, true);

      await tap(tester, adultCheck);
      await tap(tester, submit);
      expect(api.calls.map((x) => x.$3), [
        '/auth/native/signup',
        '/auth/native/send-otp',
      ]);
      final body = api.calls.first.$4 as Map;
      expect(body['confirmedAdult'], true);
      expect(body['acceptedTerms'], true);
      expect(body['email'], 'person@example.com');
      expect(find.text('다른 이메일 사용'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('code-input')),
        '123456',
      );
      // Six digits in: the code checks by itself.
      await tester.pumpAndSettle();
      expect(api.verified.single, {
        'tenant': 'KR',
        'email': 'person@example.com',
        'code': '123456',
        'remember': true,
      });
    },
  );

  testWidgets(
    'UK sign-up also asks 18+, keeps the Terms box until they are read, and checks the confirmation',
    (tester) async {
      final api = Accounts();
      var agree = false;
      await pumpPage(
        tester,
        api,
        tenant: 'UK',
        path: '/signup',
        terms: () async => agree,
      );
      expect(
        find.text('I confirm that I am 18 years of age or older.'),
        findsOneWidget,
      );
      expect(find.textContaining('stored outside Korea'), findsNothing);

      // Closed without agreeing: still unticked.
      await tap(tester, termsCheck);
      expect(ticked(tester, termsCheck), false);
      agree = true;
      await tap(tester, termsCheck);
      expect(ticked(tester, termsCheck), true);
      await tap(tester, adultCheck);

      // A password that breaks the rule is refused on the form, with nothing sent.
      await fillSignup(tester, password: 'short');
      await tap(tester, submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('Use at least 10 characters'), findsOneWidget);
      expect(api.calls, isEmpty);

      await tester.enterText(
        find.byType(TextFormField).at(2),
        'FixturePassword1!',
      );
      await tap(tester, submit);
      expect(api.calls.first.$3, '/auth/native/signup');
      expect((api.calls.first.$4 as Map)['confirmedAdult'], true);
    },
  );

  testWidgets(
    'from the Welcome, sign-up opens on the form with Google under it',
    (tester) async {
      final api = Accounts();
      var signIn = false;
      await pumpPage(
        tester,
        api,
        tenant: 'PH',
        path: '/signup?flow=start&next=/cases/new',
        onSignIn: () => signIn = true,
      );
      expect(find.text('Create your account'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(3));
      expect(find.byKey(const ValueKey('google-sign-in')), findsOneWidget);
      expect(find.text('Private until you share · '), findsOneWidget);
      await tap(tester, find.text('Sign in'));
      expect(signIn, true);
    },
  );

  testWidgets(
    '"Use a different email" frees the address and goes back to the form',
    (tester) async {
      final api = Accounts();
      await pumpPage(tester, api, tenant: 'UK', path: '/signup');
      await fillSignup(tester);
      await tap(tester, termsCheck);
      await tap(tester, adultCheck);
      await tap(tester, submit);
      expect(find.text('Send a new code in 3:00'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('leave-verify')));
      expect(api.calls.last.$3, '/auth/native/cancel-signup');
      expect(api.calls.last.$4, {'email': 'person@example.com'});
      expect(find.text('Create your account'), findsOneWidget);
      expect(find.text('Sample User'), findsOneWidget);
    },
  );

  testWidgets('an email already registered says so plainly', (tester) async {
    final api = Accounts(
      failures: {
        '/auth/native/signup': const ApiException(
          409,
          'This action conflicts with the current state.',
          details: {'message': 'Email already in use'},
        ),
      },
    );
    await pumpPage(tester, api, tenant: 'UK', path: '/signup');
    await fillSignup(tester);
    await tap(tester, termsCheck);
    await tap(tester, adultCheck);
    await tap(tester, submit);
    expect(
      find.textContaining('An account with this email already exists.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'from Sign In, the code step sends a code at once, keeps Sign In’s choice and leads back',
    (tester) async {
      final api = Accounts();
      var signIn = false;
      await pumpPage(
        tester,
        api,
        tenant: 'UK',
        path: '/verify-email?email=person@example.com&remember=false',
        onSignIn: () => signIn = true,
      );
      await tester.pump();
      expect(api.calls.map((x) => x.$3), ['/auth/native/send-otp']);
      expect(
        find.text(
          'Verify your email to finish signing in. We sent a new code to your inbox.',
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('code-input')),
        '654321',
      );
      // Six digits in: the code checks by itself.
      await tester.pumpAndSettle();
      expect(api.verified.single['remember'], false);

      await tap(tester, find.text('Back to sign in'));
      expect(signIn, true);
    },
  );

  testWidgets('too many wrong codes clears the code and allows a new one', (
    tester,
  ) async {
    final api = Accounts(
      verifyFailure: const ApiException(
        400,
        'Check the information and try again.',
        details: {
          'message': 'Too many incorrect attempts. Request a new code.',
        },
      ),
    );
    await pumpPage(
      tester,
      api,
      tenant: 'UK',
      path: '/verify-email?email=person@example.com',
    );
    await tester.pump();
    expect(find.text('Send a new code in 3:00'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('code-input')), '111111');
    // Six digits in: the code checks by itself.
    await tester.pumpAndSettle();
    expect(
      find.text('Too many incorrect attempts. Request a new code.'),
      findsOneWidget,
    );
    expect(find.text('111111'), findsNothing);
    expect(find.text('Send a new code'), findsOneWidget);
  });

  testWidgets(
    'Forgot password asks for one email, then says to check it and can send again',
    (tester) async {
      final api = Accounts();
      var back = false;
      await pumpPage(
        tester,
        api,
        tenant: 'UK',
        path: '/forgot-password',
        onSignIn: () => back = true,
      );
      expect(find.text('Forgot your password?'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Maria@Example.com');
      await tap(tester, find.widgetWithText(FilledButton, 'Send reset link'));
      expect(find.text('Check your email'), findsOneWidget);
      expect(
        find.textContaining('maria@example.com has an account'),
        findsOneWidget,
      );

      await tap(tester, find.byKey(const ValueKey('send-reset-again')));
      expect(
        api.calls.where((c) => c.$3 == '/auth/native/forgot-password'),
        hasLength(2),
      );
      expect(
        find.text('We sent it again to maria@example.com.'),
        findsOneWidget,
      );

      await tap(tester, find.byKey(const ValueKey('back-to-login')));
      expect(back, true);
    },
  );

  testWidgets(
    'UK client can paste a reset email URL and change password without leaving Flutter',
    (tester) async {
      final api = Accounts();
      await pumpPage(tester, api, tenant: 'UK', path: '/forgot-password');
      await tester.enterText(
        find.byType(TextFormField).first,
        'user@example.com',
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('paste-reset-link')));
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'https://uk-client.ilovelawyer.com/reset-password?token=test-reset',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'BetterFakePass9!',
      );
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.calls.map((x) => x.$3), [
        '/auth/native/forgot-password',
        '/auth/native/reset-password/validate?token=test-reset',
        '/auth/native/reset-password',
      ]);
      expect(
        find.text(
          'Your password has been changed. Sign in with your new password.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('a sent code holds Resend back for 3 minutes, shown as m:ss', (
    tester,
  ) async {
    final api = Accounts();
    await pumpPage(
      tester,
      api,
      tenant: 'UK',
      path: '/verify-email?email=person@example.com',
    );
    TextButton resend() =>
        tester.widget<TextButton>(find.byKey(const ValueKey('resend-code')));
    await tester.pump();
    expect(api.calls.map((x) => x.$3), ['/auth/native/send-otp']);
    expect(find.text('Send a new code in 3:00'), findsOneWidget);
    expect(resend().onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Send a new code in 2:59'), findsOneWidget);
    await tester.pump(const Duration(seconds: 178));
    expect(find.text('Send a new code in 0:01'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Send a new code'), findsOneWidget);
    expect(resend().onPressed, isNotNull);
  });

  testWidgets('Korean countdown', (tester) async {
    final api = Accounts();
    await pumpPage(
      tester,
      api,
      tenant: 'KR',
      path: '/verify-email?email=person@example.com',
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('1:59 후 새 코드 보내기'), findsOneWidget);
  });

  test('formatCountdown', () {
    expect([180, 61, 9, 0].map(formatCountdown), [
      '3:00',
      '1:01',
      '0:09',
      '0:00',
    ]);
  });
}
