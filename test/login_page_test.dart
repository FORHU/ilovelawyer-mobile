import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

class Logins extends Fake implements SessionController {
  Logins(this.failure);
  final ApiException? failure;
  final calls = <Map<String, Object?>>[];

  @override
  Future<void> signIn({
    required String tenant,
    required String email,
    required String password,
    required bool remember,
  }) async {
    calls.add({'email': email, 'remember': remember});
    if (failure != null) throw failure!;
  }
}

Widget host(
  Brightness brightness,
  SessionController session,
  List<String> log,
) => MaterialApp(
  theme: brandTheme(brightness: brightness),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: SessionSignInPage(
    session: session,
    initialTenant: 'UK',
    onAccount: (tenant, uri) async => log.add(uri.path),
  ),
);

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  for (final brightness in Brightness.values) {
    group('log in, ${brightness.name}', () {
      testWidgets(
        'shows the Welcome back form with Forgot password beside the label',
        (tester) async {
          await tester.pumpWidget(host(brightness, Logins(null), []));
          expect(find.text('Welcome back'), findsOneWidget);
          expect(
            find.text('Pick up your case where you left it.'),
            findsOneWidget,
          );
          expect(find.text('Keep me logged in on this device'), findsOneWidget);
          expect(find.byKey(const ValueKey('forgot-password')), findsOneWidget);
          expect(find.text('Show'), findsOneWidget);
          // No phone tab: the API has no phone log-in. The emailed code is offered (B3).
          expect(find.text('Phone'), findsNothing);
          expect(find.text('Email me a sign-in code instead'), findsOneWidget);
        },
      );

      testWidgets('a wrong password shows the banner with a way to reset it', (
        tester,
      ) async {
        final log = <String>[];
        final session = Logins(const ApiException(401, 'Invalid credentials'));
        await tester.pumpWidget(host(brightness, session, log));
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'maria@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey('password-input')),
          'wrong',
        );
        await tap(tester, find.widgetWithText(FilledButton, 'Log in'));
        expect(session.calls.single['email'], 'maria@example.com');
        expect(find.byKey(const ValueKey('signin-error')), findsOneWidget);
        expect(
          find.textContaining('don’t match', findRichText: true),
          findsOneWidget,
        );

        await tap(tester, find.byKey(const ValueKey('reset-from-error')));
        expect(log, ['/forgot-password']);
      });

      testWidgets('Forgot password opens the reset step', (tester) async {
        final log = <String>[];
        await tester.pumpWidget(host(brightness, Logins(null), log));
        await tap(tester, find.byKey(const ValueKey('forgot-password')));
        expect(log, ['/forgot-password']);
      });
    });
  }
}
