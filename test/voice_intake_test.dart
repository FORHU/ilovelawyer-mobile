import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_intake.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

class _Recorder implements VoiceRecorder {
  final levels = StreamController<double>.broadcast();
  @override
  Stream<double> get inputLevels => levels.stream;
  bool permitted = true;
  int starts = 0;
  int stops = 0;
  @override
  Future<bool> hasPermission() async => permitted;
  @override
  Future<void> start() async {
    starts++;
  }

  @override
  Future<Uint8List> stop() async {
    stops++;
    return Uint8List.fromList([82, 73, 70, 70, 1, 2, 3, 4]);
  }

  @override
  Future<void> dispose() => levels.close();
}

class _Scenario {
  final recorder = _Recorder();
  int uploads = 0;
  int polls = 0;
  final saved = <Map<String, dynamic>>[];
  final launched = <Uri>[];
  final created = <String>[];
  String jobStatus = 'COMPLETED';

  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/client/case-areas') {
      return [
        {'code': 'HOUSING', 'name': 'Housing'},
      ];
    }
    if (path == '/client/dictations') {
      expect(method, 'POST');
      expect(body, isNotNull);
      uploads++;
      return {'id': 'dictation-job'};
    }
    if (path == '/client/dictations/dictation-job') {
      expect(method, 'GET');
      polls++;
      return {
        'status': jobStatus,
        if (jobStatus == 'COMPLETED') 'text': 'Deposit unreturned.',
      };
    }
    if (path == '/client/cases') {
      expect(method, 'POST');
      saved.add(body as Map<String, dynamic>);
      return {'id': 'voice-case', 'title': body['title']};
    }
    fail('Unexpected API call $method $path');
  }

  Future<void> open(WidgetTester tester, String tenant) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreateCase(
          repo: CaseRepository(request),
          tenant: tenant,
          initialDraft: const IntakeDraft(),
          createVoiceRecorder: () => recorder,
          onCreated: (id, _) => created.add(id),
          openClient: (uri) async {
            launched.add(uri);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder key(String name) => find.byKey(Key(name));
Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets(
    'a dictated correction is acknowledged while the current question stays open',
    (tester) async {
      const words = 'I am the tenant, not the landlord.';
      const question = {
        'id': 'place',
        'question': 'Where did this happen?',
        'chips': [],
      };
      final open = {
        'status': 'OPEN',
        'history': [],
        'current': question,
        'total': 1,
        'answered': 0,
        'skipped': 0,
      };
      final recorder = _Recorder();
      final answers = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CaseQuestions(
            caseId: 'voice',
            tenant: 'UK',
            openClient: (_) async => true,
            createVoiceRecorder: () => recorder,
            request: (method, path, {body}) async {
              if (path.endsWith('/questions')) return open;
              if (path == '/client/dictations') return {'id': 'job'};
              if (path == '/client/dictations/job') {
                return {'status': 'COMPLETED', 'text': words};
              }
              expect(path, '/client/cases/voice/questions/answer');
              answers.add(body);
              return {
                ...open,
                'history': [
                  {
                    ...question,
                    'answer': words,
                    'value': null,
                    'reply': 'You are listed as the tenant.',
                  },
                ],
              };
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Answer by voice'));
      await waitFor(tester, key('voice-stop'));
      await tap(tester, key('voice-stop'));
      await waitFor(tester, key('voice-text'));
      await tap(tester, key('voice-continue'));
      await tap(tester, find.byTooltip('Send'));
      expect(answers, [
        {'questionId': 'place', 'via': 'voice', 'text': words},
      ]);
      expect(find.text('You are listed as the tenant.'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0,
      );
    },
  );

  test(
    'PCM meter handles silence, speech-level input, clipping and split samples',
    () {
      final levels = <double>[];
      final meter = PcmLevelMeter(levels.add);
      final window = Uint8List(2 * PcmLevelMeter.samplesPerWindow);
      meter.add(window);
      final data = ByteData.sublistView(window);
      void fill(int magnitude) {
        for (var i = 0; i < window.length; i += 2) {
          data.setInt16(i, i % 4 == 0 ? -magnitude : magnitude, Endian.little);
        }
      }

      fill(2000);
      meter.add(Uint8List.sublistView(window, 0, 7));
      meter.add(Uint8List.sublistView(window, 7));
      fill(32767);
      meter.add(window);
      expect(levels, [0.0, inExclusiveRange(0.2, 1.0), 1.0]);
    },
  );
  testWidgets(
    'live input indicates sound and returns to quiet without uploading',
    (tester) async {
      final scenario = _Scenario();
      await scenario.open(tester, 'UK');
      await tap(tester, key('voice-start'));
      await waitFor(tester, find.text('Listening for sound'));
      scenario.recorder.levels.add(.75);
      await tester.pump();
      await tester.pump();
      expect(find.text('Sound detected'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        scenario.recorder.levels.add(0);
      }
      await tester.pump();
      await tester.pump();
      expect(find.text('Listening for sound'), findsOneWidget);
      expect(scenario.uploads, 0);
      await tap(tester, key('voice-type'));
      expect(scenario.recorder.levels.hasListener, isFalse);
    },
  );
  testWidgets(
    'switching to typing stops the recorder without submitting the clip',
    (tester) async {
      final scenario = _Scenario();
      await scenario.open(tester, 'KR');
      await tap(tester, key('voice-start'));
      await waitFor(tester, key('voice-type'));
      await tap(tester, key('voice-type'));
      await waitFor(tester, key('voice-text'));
      expect(scenario.recorder.stops, 1);
      expect(scenario.uploads, 0);
      await tester.enterText(key('voice-text'), 'My story');
      await tester.pump();
      await tap(tester, key('voice-continue'));
      await waitFor(tester, key('story-text'));
      expect(
        tester.widget<TextField>(key('story-text')).controller!.text,
        'My story',
      );
    },
  );
  for (final tenant in ['KR', 'UK', 'PH']) {
    testWidgets(
      '$tenant voice records, reviews, edits and saves inside the native case wizard',
      (tester) async {
        final scenario = _Scenario();
        await scenario.open(tester, tenant);
        await tap(tester, key('voice-start'));
        await waitFor(tester, key('voice-stop'));
        expect(scenario.recorder.starts, 1);
        expect(scenario.uploads, 0);
        expect(find.textContaining('Download speech language'), findsNothing);
        await tap(tester, key('voice-stop'));
        await waitFor(tester, key('voice-text'));
        expect(scenario.recorder.stops, 1);
        expect(scenario.uploads, 1);
        expect(scenario.polls, greaterThan(0));
        expect(find.text('Deposit unreturned.'), findsOneWidget);
        await tester.enterText(
          key('voice-text'),
          'My deposit was returned late.',
        );
        await tap(tester, key('voice-continue'));
        await waitFor(tester, key('story-text'));
        expect(
          tester.widget<TextField>(key('story-text')).controller!.text,
          'My deposit was returned late.',
        );
        expect(
          find.text(
            'We wrote down what we heard. Read it over and fix any words we got wrong.',
          ),
          findsOneWidget,
        );
        // A phone's edit screen keeps the way to the form only in Korea; elsewhere it's on the
        // first screen, back through Start over.
        if (tenant == 'KR') {
          await tap(tester, find.text('Prefer a form? Fill it in instead'));
        } else {
          await tap(tester, key('story-start-over'));
          await tap(tester, find.text('Keep my story'));
          return;
        }
        await waitFor(tester, key('case-title'));
        expect(
          tester.widget<TextField>(key('case-title')).controller!.text,
          'My deposit was returned late.',
        );
        await tap(tester, find.text('Choose type of issue'));
        await tap(tester, find.text('Housing'));
        await tap(tester, find.text('Done'));
        if (tenant == 'UK') await tap(tester, find.text('Scotland'));
        await tap(tester, key('case-continue'));
        await tap(tester, key('case-continue'));
        if (tenant != 'KR') await tap(tester, key('case-continue'));
        await tap(tester, key('case-save'));
        expect(
          scenario.saved.single['notes'],
          contains('My deposit was returned late.'),
        );
        expect(
          scenario.saved.single['notes'],
          isNot(contains('Deposit unreturned.')),
        );
        expect(scenario.created, ['voice-case']);
        expect(scenario.launched, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'recording from the form appends to typed notes and preserves the case title',
    (tester) async {
      final scenario = _Scenario();
      await scenario.open(tester, 'UK');
      await tap(tester, find.text('Prefer a form? Fill it in instead'));
      await waitFor(tester, key('case-title'));
      await tester.enterText(key('case-title'), 'Existing title');
      await tester.dragUntilVisible(
        key('case-notes'),
        find.byType(ListView).first,
        const Offset(0, -220),
      );
      await tester.enterText(key('case-notes'), 'Typed context.');
      await tap(tester, key('voice-start'));
      await waitFor(tester, key('voice-stop'));
      await tap(tester, key('voice-stop'));
      await waitFor(tester, key('voice-text'));
      expect(find.text('Typed context. Deposit unreturned.'), findsOneWidget);
      await tap(tester, key('voice-continue'));
      await tester.dragUntilVisible(
        key('case-notes'),
        find.byType(ListView).first,
        const Offset(0, -220),
      );
      expect(
        tester.widget<TextField>(key('case-notes')).controller!.text,
        'Typed context. Deposit unreturned.',
      );
      await tester.dragUntilVisible(
        key('case-title'),
        find.byType(ListView).first,
        const Offset(0, 220),
      );
      expect(
        tester.widget<TextField>(key('case-title')).controller!.text,
        'Existing title',
      );
      expect(scenario.launched, isEmpty);
    },
  );
  testWidgets(
    'denied permission can be retried, and cancellation leaves the story local',
    (tester) async {
      final scenario = _Scenario();
      scenario.recorder.permitted = false;
      await scenario.open(tester, 'KR');
      await tap(tester, key('voice-start'));
      await waitFor(tester, key('voice-retry'));
      expect(scenario.recorder.starts, 0);
      scenario.recorder.permitted = true;
      await tap(tester, key('voice-retry'));
      await waitFor(tester, key('voice-stop'));
      expect(scenario.recorder.starts, 1);
      await tap(tester, key('voice-cancel'));
      await waitFor(tester, key('voice-start'));
      expect(scenario.uploads, 0);
      expect(scenario.launched, isEmpty);
    },
  );
  testWidgets(
    'failed transcription preserves a path out without saving or redirecting',
    (tester) async {
      final scenario = _Scenario()..jobStatus = 'FAILED';
      await scenario.open(tester, 'UK');
      await tap(tester, key('voice-start'));
      await waitFor(tester, key('voice-stop'));
      await tap(tester, key('voice-stop'));
      await waitFor(tester, key('voice-retry'));
      expect(scenario.uploads, 1);
      await tap(tester, key('voice-cancel'));
      await waitFor(tester, key('voice-start'));
      expect(scenario.saved, isEmpty);
      expect(scenario.launched, isEmpty);
    },
  );
  testWidgets('PH starts on the story, with talking offered as on the web', (
    tester,
  ) async {
    final scenario = _Scenario();
    await scenario.open(tester, 'PH');
    expect(find.text('What would you like help with?'), findsOneWidget);
    expect(key('voice-start'), findsOneWidget);
    expect(key('case-title'), findsNothing);
    expect(scenario.recorder.starts, 0);
    expect(scenario.launched, isEmpty);
  });
}
