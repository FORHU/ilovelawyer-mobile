import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// The case chat with an answer being written, against a fake API. [cancelStatus] is the
/// replyStatus the cancel route answers with; null makes the cancel fail.
Future<List<String>> pumpWriting(
  WidgetTester tester, {
  String? cancelStatus = 'CANCELLED',
}) async {
  final calls = <String>[];
  var replying = true;
  final repo = CaseRepository((method, path, {body}) async {
    calls.add('$method $path');
    if (path.endsWith('/cancel')) {
      if (cancelStatus == null) throw Exception('offline');
      replying = false;
      return {'messageId': 'm2', 'replyStatus': cancelStatus};
    }
    if (method != 'GET') return {};
    if (path.endsWith('/questions') ||
        path.endsWith('/intake') ||
        path.endsWith('/lawyer-readiness')) {
      return null;
    }
    if (path.startsWith('/client/lawyer-requests')) return {'data': []};
    return {
      'replying': replying,
      'messages': [
        {'id': 'm1', 'role': 'user', 'text': 'Hi', 'replyStatus': 'DONE'},
        {'id': 'a1', 'role': 'assistant', 'text': 'Hello'},
        {
          'id': 'm2',
          'role': 'user',
          'text': 'My landlord kept the deposit',
          'replyStatus': replying ? 'PENDING' : 'CANCELLED',
        },
      ],
    };
  });
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(brightness: Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CaseInterview(id: 'c1', repo: repo, tenant: 'UK'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return calls;
}

void main() {
  testWidgets(
    'Stop shows while an answer is written and cancels that message',
    (tester) async {
      final calls = await pumpWriting(tester);
      expect(find.byKey(const Key('chat-send')), findsNothing);
      await tester.tap(find.byKey(const Key('chat-stop-answer')));
      await tester.pump();
      await tester.pump();
      expect(calls, contains('POST /client/cases/c1/messages/m2/cancel'));
      expect(find.byKey(const Key('chat-stop-answer')), findsNothing);
      expect(find.byKey(const Key('chat-send')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('says so when the answer had already finished', (tester) async {
    await pumpWriting(tester, cancelStatus: 'DONE');
    await tester.tap(find.byKey(const Key('chat-stop-answer')));
    await tester.pump();
    await tester.pump();
    expect(find.text('That answer had already finished.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('says so when the answer had already failed', (tester) async {
    await pumpWriting(tester, cancelStatus: 'FAILED');
    await tester.tap(find.byKey(const Key('chat-stop-answer')));
    await tester.pump();
    await tester.pump();
    expect(find.text('That answer had already failed.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed stop keeps the button and says to try again', (
    tester,
  ) async {
    await pumpWriting(tester, cancelStatus: null);
    await tester.tap(find.byKey(const Key('chat-stop-answer')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Couldn\'t stop it. Try again.'), findsOneWidget);
    expect(find.byKey(const Key('chat-stop-answer')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
