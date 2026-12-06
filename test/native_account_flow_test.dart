import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class Accounts extends Fake implements SessionController {
  final calls = <(String, String, String, Object?)>[];
  @override
  Future<dynamic> accountRequest(
    String tenant,
    String method,
    String path, {
    Object? body,
  }) async {
    calls.add((tenant, method, path, body));
    return path.startsWith('/auth/native/reset-password/validate')
        ? {'valid': true}
        : {};
  }
}

void main() {
  testWidgets(
    'Korean signup requires individual choices and then verifies the email in the app',
    (tester) async {
      final api = Accounts();
      var signed = false;
      var terms = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AccountFlowPage(
            session: api,
            tenant: 'KR',
            path: Uri.parse('/signup'),
            onTerms: (_, _) async {
              terms = true;
            },
            onSignIn: () {
              signed = true;
            },
          ),
        ),
      );
      await tester.enterText(find.byType(TextFormField).at(0), 'Sample User');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Person@Example.com',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'FixturePassword1!',
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('이용약관 보기'));
      expect(terms, true);
      await tap(find.byType(FilledButton));
      expect(api.calls, isEmpty);
      await tap(find.byType(CheckboxListTile).at(0));
      await tap(find.byType(CheckboxListTile).at(1));
      await tap(find.byType(FilledButton));
      expect(api.calls.map((x) => x.$3), [
        '/auth/native/signup',
        '/auth/native/send-otp',
      ]);
      expect((api.calls.first.$4 as Map)['confirmedAdult'], true);
      expect((api.calls.first.$4 as Map)['email'], 'person@example.com');
      await tester.enterText(find.byType(TextFormField).at(1), '123456');
      await tap(find.byType(FilledButton));
      expect(api.calls.last.$3, '/auth/native/verify-otp');
      await tap(find.byType(FilledButton));
      expect(signed, true);
    },
  );
  testWidgets(
    'UK client can paste a reset email URL and change password without leaving Flutter',
    (tester) async {
      final api = Accounts();
      await tester.pumpWidget(
        MaterialApp(
          home: AccountFlowPage(
            session: api,
            tenant: 'UK',
            path: Uri.parse('/forgot-password'),
            onTerms: (_, _) async {},
            onSignIn: () {},
          ),
        ),
      );
      await tester.enterText(
        find.byType(TextFormField).first,
        'user@example.com',
      );
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'https://uk-client.ilovelawyer.com/reset-password?token=test-reset',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'BetterFakePass9!',
      );
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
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
}
