import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_sign_in_page.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets('changing the sign-in market lays out the new locale', (t) async {
    final session = SessionController.production();
    addTearDown(session.dispose);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SessionSignInPage(initialTenant: 'KR', session: session),
      ),
    );
    await t.pumpAndSettle();
    for (final market in ['United Kingdom', 'Philippines', 'South Korea']) {
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text(market).last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: market);
    }
  });
}
