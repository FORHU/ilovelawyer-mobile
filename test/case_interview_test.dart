import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/after_answer.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_intake.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// The case chat against a fake API: [messages] is what GET .../messages returns; every call is
/// recorded. [readiness], [questions] and [requests] answer the lawyer offer's reads.
Future<List<String>> pumpInterview(
  WidgetTester tester,
  List<Map<String, dynamic>> Function() messages, {
  String tenant = 'KR',
  String? place,
  Map<String, dynamic> readiness = const {
    'enabled': true,
    'ready': false,
    'unavailable': false,
    'blockedBy': null,
  },
  Map<String, dynamic>? questions,
  List<Map<String, dynamic>> requests = const [],
}) async {
  final calls = <String>[];
  final repo = CaseRepository((method, path, {body}) async {
    calls.add('$method $path${body is Map ? ' $body' : ''}');
    if (path == '/client/dictations') return {'id': 'job-1'};
    if (path == '/client/dictations/job-1') {
      return {'status': 'COMPLETED', 'text': 'I paid it in March'};
    }
    if (method != 'GET') return {};
    if (path.endsWith('/questions')) return questions;
    if (path.endsWith('/lawyer-readiness')) return readiness;
    if (path.startsWith('/client/lawyer-requests')) return {'data': requests};
    return {'replying': false, 'messages': messages()};
  });
  // The stop button's ring pulses forever; reduced motion holds it so pumpAndSettle can finish.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(brightness: Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CaseInterview(
          id: 'c1',
          repo: repo,
          tenant: tenant,
          placeKnown: place?.isNotEmpty == true,
          createRecorder: _Recorder.new,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return calls;
}

class _Recorder implements VoiceRecorder {
  final levels = StreamController<double>.broadcast();
  @override
  Stream<double> get inputLevels => levels.stream;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> stop() async => Uint8List.fromList(List.filled(64, 1));
  @override
  Future<void> dispose() async => levels.close();
}

void main() {
  testWidgets(
    'the mic records in the message box and sends what was said on stop',
    (tester) async {
      final calls = await pumpInterview(tester, () => []);
      await tester.tap(find.byKey(const Key('chat-mic')));
      await tester.pumpAndSettle();
      expect(find.text('Listening'), findsOneWidget);
      expect(find.text('Up to 3 min'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-mic-stop')));
      await tester.pumpAndSettle();
      expect(
        calls,
        contains('POST /client/cases/c1/messages {text: I paid it in March}'),
      );
      expect(find.text('Listening'), findsNothing);
    },
  );

  testWidgets('opens with the AI asking what happened', (tester) async {
    await pumpInterview(tester, () => []);
    expect(
      find.textContaining('What happened? Tell me in your own words'),
      findsOneWidget,
    );
  });

  testWidgets('an empty chat offers ways to start, sent with one tap', (
    tester,
  ) async {
    final calls = await pumpInterview(tester, () => []);
    await tester.tap(find.text('Add a date or event'));
    await tester.pumpAndSettle();
    expect(
      calls,
      contains('POST /client/cases/c1/messages {text: Add a date or event}'),
    );
  });

  testWidgets('a message with no answer can be sent again, once', (
    tester,
  ) async {
    var failed = true;
    final calls = await pumpInterview(
      tester,
      () => [
        if (failed)
          {
            'id': 'm1',
            'role': 'user',
            'text': 'My landlord kept my deposit',
            'replyStatus': 'FAILED',
          },
      ],
    );
    expect(find.text('No answer came back.'), findsOneWidget);
    failed = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(
      calls,
      containsAllInOrder([
        'DELETE /client/cases/c1/messages/m1',
        'POST /client/cases/c1/messages {text: My landlord kept my deposit}',
      ]),
    );
    expect(find.text('No answer came back.'), findsNothing);
  });

  testWidgets('a failed voice message is only removed, not resent', (
    tester,
  ) async {
    final calls = await pumpInterview(
      tester,
      () => [
        {
          'id': 'v1',
          'role': 'user',
          'text': '',
          'replyStatus': 'FAILED',
          'audioUrl': 'https://example.test/a.m4a',
        },
      ],
    );
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.startsWith('POST')), isEmpty);
    expect(calls, contains('DELETE /client/cases/c1/messages/v1'));
  });

  testWidgets('the latest answer\'s suggested replies send with one tap', (
    tester,
  ) async {
    final calls = await pumpInterview(
      tester,
      () => [
        {
          'id': 'm1',
          'role': 'user',
          'text': 'I moved out',
          'replyStatus': 'DONE',
        },
        {
          'id': 'm2',
          'role': 'ai',
          'text': 'When did you pay the deposit?',
          'suggestions': ['Last year', 'I\'m not sure'],
        },
      ],
    );
    await tester.tap(find.text('Last year'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /client/cases/c1/messages {text: Last year}'));
  });

  group('where the case is', () {
    final asked = [
      {'id': 'm1', 'role': 'user', 'text': '월급을 못 받았어요', 'replyStatus': 'DONE'},
      {
        'id': 'm2',
        'role': 'ai',
        'text': '어느 시/도에서 있었던 일인가요?',
        'suggestions': krProvinces,
      },
    ];

    testWidgets(
      'a KR case picks its 시/도, saves it, then sends it as the answer',
      (tester) async {
        final calls = await pumpInterview(tester, () => asked);
        expect(find.text('Which city or province is this in?'), findsOneWidget);
        await tester.ensureVisible(find.text('경기도'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('경기도'));
        await tester.pumpAndSettle();
        expect(
          calls,
          containsAllInOrder([
            'PATCH /client/cases/c1 {where: 경기도}',
            'POST /client/cases/c1/messages {text: 경기도}',
          ]),
        );
        expect(find.text('Which city or province is this in?'), findsNothing);
      },
    );

    testWidgets('a UK case saves its part of the UK', (tester) async {
      final calls = await pumpInterview(
        tester,
        () => [
          {
            'id': 'm2',
            'role': 'ai',
            'text': 'Which part of the UK is this in?',
            'suggestions': ukParts,
          },
        ],
        tenant: 'UK',
      );
      await tester.tap(find.text('Scotland'));
      await tester.pumpAndSettle();
      expect(
        calls,
        contains(
          'PATCH /client/cases/c1 {ukJurisdiction: Scotland, outsideUk: false}',
        ),
      );
    });

    testWidgets('no picker once the case knows where it is', (tester) async {
      await pumpInterview(tester, () => asked, place: '서울 강남구');
      expect(find.text('Which city or province is this in?'), findsNothing);
      expect(find.widgetWithText(ActionChip, '경기도'), findsNothing);
    });

    testWidgets('a refreshed UK case retires old region suggestions', (
      tester,
    ) async {
      final messages = [
        {
          'id': 'uk',
          'role': 'ai',
          'text': 'Where did this happen?',
          'suggestions': ukParts,
        },
      ];
      await pumpInterview(tester, () => messages, tenant: 'UK');
      expect(find.byType(PlacePicker), findsOneWidget);
      await pumpInterview(
        tester,
        () => messages,
        tenant: 'UK',
        place: 'England and Wales',
      );
      expect(find.byType(PlacePicker), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Scotland'), findsNothing);
      await pumpInterview(tester, () => messages, tenant: 'UK');
      expect(find.byType(PlacePicker), findsOneWidget);
    });
  });

  group('the lawyer offer', () {
    final answered = [
      {
        'id': 'm1',
        'role': 'user',
        'text': 'My landlord kept it',
        'replyStatus': 'DONE',
      },
      {'id': 'm2', 'role': 'ai', 'text': 'Thanks, that’s everything.'},
    ];
    const ready = {
      'enabled': true,
      'ready': true,
      'unavailable': false,
      'blockedBy': null,
      'caseAreas': [
        {'code': 'HOUSING', 'name': 'Housing'},
      ],
      'ukJurisdiction': null,
    };

    testWidgets('offers a lawyer once the case has what one needs', (
      tester,
    ) async {
      await pumpInterview(tester, () => answered, readiness: ready);
      expect(find.text('Your case has what a lawyer needs'), findsOneWidget);
      expect(find.textContaining('a lawyer for Housing'), findsOneWidget);
      expect(find.byKey(const Key('chat-get-lawyer')), findsOneWidget);
    });

    testWidgets('says nothing while the case is still incomplete', (
      tester,
    ) async {
      await pumpInterview(tester, () => answered);
      expect(find.byKey(const Key('chat-get-lawyer')), findsNothing);
    });

    testWidgets('waits while the follow-up questions are under way', (
      tester,
    ) async {
      final calls = await pumpInterview(
        tester,
        () => answered,
        readiness: ready,
        questions: {'status': 'OPEN'},
      );
      expect(find.byKey(const Key('chat-get-lawyer')), findsNothing);
      expect(calls.where((c) => c.contains('lawyer-readiness')), isEmpty);
    });

    testWidgets('stays away once the case has an open request', (tester) async {
      await pumpInterview(
        tester,
        () => answered,
        readiness: ready,
        requests: [
          {'id': 'r1', 'status': 'PENDING'},
        ],
      );
      expect(find.byKey(const Key('chat-get-lawyer')), findsNothing);
    });

    testWidgets('isn\'t offered where lawyers don\'t take requests yet', (
      tester,
    ) async {
      final calls = await pumpInterview(
        tester,
        () => answered,
        readiness: ready,
        tenant: 'PH',
      );
      expect(calls.where((c) => c.contains('lawyer')), isEmpty);
    });
  });
}
