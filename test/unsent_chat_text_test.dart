import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/unsent_text.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  final field = find.byKey(const Key('chat-input'));

  test('blank text is forgotten', () {
    final unsent = UnsentText()..write('new', 'Half a message');
    expect(unsent.read('new'), 'Half a message');
    unsent.write('new', '  ');
    expect(unsent.read('new'), isNull);
    unsent
      ..write('new', 'Again')
      ..clear();
    expect(unsent.read('new'), isNull);
  });

  testWidgets('going back from the chat keeps what was typed for next time', (
    tester,
  ) async {
    Future<dynamic> request(String method, String path, {Object? body}) async {
      if (method == 'GET' &&
          path == '/client/cases/case-1/messages?account=true') {
        return {'replying': false, 'messages': []};
      }
      throw StateError('No request expected: $method $path');
    }

    final unsent = UnsentText();
    // The case's Interview tab: its chat box.
    Widget chat() => Scaffold(
      body: CaseInterview(
        id: 'case-1',
        tenant: 'UK',
        repo: CaseRepository(request),
        unsent: unsent,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => chat())),
              child: const Text('Open chat'),
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Open chat'));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(field, 'My landlord kept the deposit');
    await back();
    expect(field, findsNothing);
    await open();
    expect(
      tester.widget<TextField>(field).controller!.text,
      'My landlord kept the deposit',
    );
    // Emptied by hand, the box opens empty next time.
    await tester.enterText(field, '');
    await back();
    await open();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });
}
