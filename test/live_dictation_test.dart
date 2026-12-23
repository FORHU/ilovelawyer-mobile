import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_intake.dart';
import 'package:ilovelawyer_mobile/features/voice/live_dictation.dart';

/// The API's socket, scripted: the start answer, and every event sent.
class FakeChannel implements DictationChannel {
  FakeChannel({
    this.connects = true,
    this.ack = const {'ok': true, 'maxSeconds': 180},
  });
  final bool connects;
  final Object? ack;
  final sent = <(String, Object?)>[];
  final handlers = <String, List<void Function(dynamic)>>{};
  bool closed = false;

  /// What the API answers to a stop: the stream ends with every final stretch.
  String? endOnStop;

  @override
  Future<bool> connect() async => connects;
  @override
  Future<Object?> ask(String event, Object? data) async {
    sent.add((event, data));
    return ack;
  }

  @override
  void send(String event, [Object? data]) {
    sent.add((event, data));
    if (event == 'dictation:stop' && endOnStop != null) {
      scheduleMicrotask(() => fire('dictation:end', {'text': endOnStop}));
    }
  }

  @override
  void on(String event, void Function(dynamic) handler) =>
      handlers.putIfAbsent(event, () => []).add(handler);
  @override
  void off(String event, void Function(dynamic) handler) =>
      handlers[event]?.remove(handler);
  @override
  void close() => closed = true;

  void fire(String event, Object? data) {
    for (final h in [...?handlers[event]]) {
      h(data);
    }
  }

  List<String> get events => [for (final s in sent) s.$1];
}

class LiveRecorder implements VoiceRecorder, LivePcm {
  final audio = StreamController<Uint8List>.broadcast();
  @override
  Stream<Uint8List> get pcm => audio.stream;
  @override
  Stream<double> get inputLevels => const Stream.empty();
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> stop() async => Uint8List.fromList(List.filled(64, 1));
  @override
  Future<void> dispose() async => audio.close();
}

void main() {
  group('LiveDictation', () {
    test(
      'streams the audio, shows the words as they come, and ends with all of them',
      () async {
        final channel = FakeChannel()
          ..endOnStop = 'My landlord kept the deposit.';
        final live = LiveDictation(channel, language: 'en');
        final audio = StreamController<Uint8List>();
        audio.add(Uint8List.fromList([1, 2]));
        expect(await live.start(audio.stream), isTrue);
        final start =
            channel.sent.firstWhere((s) => s.$1 == 'dictation:start').$2 as Map;
        expect(start, {'sampleRate': 16000, 'language': 'en'});
        // Audio from before the stream opened went first.
        expect(channel.events.where((e) => e == 'dictation:audio').length, 1);
        audio.add(Uint8List.fromList([3, 4]));
        await Future<void>.delayed(Duration.zero);
        expect(channel.events.where((e) => e == 'dictation:audio').length, 2);

        channel.fire('dictation:partial', {'text': 'My land'});
        expect(live.transcript.value, 'My land');
        channel.fire('dictation:final', {'text': 'My landlord'});
        channel.fire('dictation:partial', {'text': 'kept the'});
        expect(live.transcript.value, 'My landlord kept the');

        expect(await live.stop(), 'My landlord kept the deposit.');
        expect(channel.events, contains('dictation:stop'));
        expect(channel.closed, isTrue);
        live.dispose();
      },
    );

    test(
      'a refused start, a failure part way, or no answer leaves the recording to be transcribed',
      () async {
        final refused = LiveDictation(
          FakeChannel(
            ack: {'ok': false, 'code': 'CONSENT_REQUIRED', 'message': 'No'},
          ),
          language: 'en',
        );
        expect(await refused.start(const Stream.empty()), isFalse);
        expect(refused.failed, isTrue);
        expect(await refused.stop(), isNull);

        final offline = LiveDictation(
          FakeChannel(connects: false),
          language: 'ko',
        );
        expect(await offline.start(const Stream.empty()), isFalse);

        final channel = FakeChannel();
        final dropped = LiveDictation(channel, language: 'en');
        expect(await dropped.start(const Stream.empty()), isTrue);
        channel.fire('dictation:final', {'text': 'Half a'});
        channel.fire('disconnect', 'transport close');
        expect(dropped.failed, isTrue);
        expect(await dropped.stop(), isNull);
      },
    );

    test('a cancel tells the API to drop it', () async {
      final channel = FakeChannel();
      final live = LiveDictation(channel, language: 'en');
      await live.start(const Stream.empty());
      live.cancel();
      expect(channel.events.last, 'dictation:cancel');
      expect(channel.closed, isTrue);
    });
  });

  test(
    'live input is offered on UK and KR only, in the interface language',
    () {
      String? site;
      final connector = LiveDictationConnector(
        tenant: () => site,
        channel: FakeChannel.new,
      );
      site = 'PH';
      expect(connector.create(korean: false), isNull);
      site = 'KR';
      expect(connector.create(korean: true)!.language, 'ko');
      site = 'UK';
      expect(connector.create(korean: false)!.language, 'en');
    },
  );

  Future<List<String>> pumpIntake(
    WidgetTester t,
    FakeChannel channel,
    LiveRecorder recorder,
  ) async {
    final calls = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceIntake(
            korean: false,
            initialText: '',
            maxLength: 4000,
            createRecorder: () => recorder,
            live: LiveDictationConnector(
              tenant: () => 'UK',
              channel: () => channel,
            ),
            request: (method, path, {body}) async {
              calls.add('$method $path');
              if (method == 'POST') return {'id': 'job1'};
              return {'status': 'COMPLETED', 'text': 'From the recording.'};
            },
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    return calls;
  }

  testWidgets(
    'the words appear while the client speaks, and stop keeps them without an upload',
    (t) async {
      final channel = FakeChannel()
        ..endOnStop = 'The boiler has been broken since March.';
      final recorder = LiveRecorder();
      final calls = await pumpIntake(t, channel, recorder);
      expect(find.text('Listening…'), findsOneWidget);
      channel.fire('dictation:partial', {'text': 'The boiler has'});
      await t.pump();
      expect(
        find.textContaining('The boiler has', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const Key('live-caret')), findsOneWidget);
      await t.tap(find.byKey(const Key('voice-stop')));
      await t.pumpAndSettle();
      expect(
        find.text('The boiler has been broken since March.'),
        findsOneWidget,
      );
      expect(calls, isEmpty);
    },
  );

  testWidgets('when live input fails, the recording is transcribed as before', (
    t,
  ) async {
    final channel = FakeChannel(connects: false);
    final recorder = LiveRecorder();
    final calls = await pumpIntake(t, channel, recorder);
    await t.pump();
    expect(find.byKey(const Key('live-transcript')), findsNothing);
    await t.tap(find.byKey(const Key('voice-stop')));
    await t.pumpAndSettle();
    expect(calls, ['POST /client/dictations', 'GET /client/dictations/job1']);
    expect(find.text('From the recording.'), findsOneWidget);
  });
}
