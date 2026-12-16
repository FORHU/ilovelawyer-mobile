import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

// Live voice input, as the client web app's lib/voice/live-dictation.ts and use-live-dictation.ts:
// while the client talks, the microphone's audio streams to ilovelawyer-api over its socket
// (sockets/client-dictation.socket.ts) and the words come back as they're recognised.
//
//   emit("dictation:start", { sampleRate, language }, ack) → { ok, maxSeconds } | { ok: false, message, code }
//   emit("dictation:audio", pcm16le) · emit("dictation:stop") · emit("dictation:cancel")
//   on "dictation:partial" | "dictation:final" | "dictation:end" { text } · "dictation:error" { message, code }
//
// The recording is kept as well, so when live input can't start or fails part way, the screen
// sends it to POST /client/dictations as it always has: nothing the client said is lost.

const liveSampleRate = 16000;
const _startTimeout = Duration(seconds: 10);

/// After stop, the last words normally arrive in well under a second.
const _finishTimeout = Duration(seconds: 10);

/// A recorder whose raw 16 kHz mono PCM16 can be streamed while it records.
abstract interface class LivePcm {
  Stream<Uint8List> get pcm;
}

/// What has been said so far: the finished stretches, then the one still being revised.
String liveTranscript(List<String> finals, String partial) => [
  ...finals,
  partial,
].map((p) => p.trim()).where((p) => p.isNotEmpty).join(' ');

/// The socket the words travel on. A test passes a fake.
abstract class DictationChannel {
  /// True once connected.
  Future<bool> connect();
  Future<Object?> ask(String event, Object? data);
  void send(String event, [Object? data]);
  void on(String event, void Function(dynamic) handler);
  void off(String event, void Function(dynamic) handler);
  void close();
}

/// The API's socket.io, signed in with the session's access token.
class SocketDictationChannel implements DictationChannel {
  SocketDictationChannel(this.origin, this.token, {this.refresh});
  final Uri origin;
  final String? Function() token;

  /// Renews the access token (an authorized request does it on a 401), for a second try.
  final Future<void> Function()? refresh;
  io.Socket? socket;

  io.Socket _open() => io.io(
    origin.toString(),
    io.OptionBuilder()
        .setTransports(['websocket'])
        .disableAutoConnect()
        .disableReconnection()
        .enableForceNew()
        .setAuth({'token': token()})
        .build(),
  );

  Future<bool> _try() {
    final s = socket = _open();
    final done = Completer<bool>();
    s.onConnect((_) {
      if (!done.isCompleted) done.complete(true);
    });
    s.onConnectError((_) {
      if (!done.isCompleted) done.complete(false);
    });
    s.connect();
    return done.future.timeout(_startTimeout, onTimeout: () => false);
  }

  @override
  Future<bool> connect() async {
    if (socket?.connected ?? false) return true;
    if (await _try()) return true;
    socket?.dispose();
    if (refresh == null) return false;
    try {
      await refresh!();
    } catch (_) {
      return false;
    }
    return _try();
  }

  @override
  Future<Object?> ask(String event, Object? data) {
    final answer = Completer<Object?>();
    socket!.emitWithAck(
      event,
      data,
      ack: (dynamic reply) {
        if (!answer.isCompleted) answer.complete(reply);
      },
    );
    return answer.future;
  }

  @override
  void send(String event, [Object? data]) => socket?.emit(event, data);
  @override
  void on(String event, void Function(dynamic) handler) =>
      socket?.on(event, handler);
  @override
  void off(String event, void Function(dynamic) handler) =>
      socket?.off(event, handler);
  @override
  void close() {
    socket?.dispose();
    socket = null;
  }
}

/// One live recording's words.
class LiveDictation {
  LiveDictation(this.channel, {required this.language});
  final DictationChannel channel;

  /// "en" or "ko", as the web app sends its interface language.
  final String language;

  /// What has been heard so far, for the screen to show while recording.
  final transcript = ValueNotifier<String>('');
  final _finals = <String>[];
  String _partial = '';
  bool _open = false, _closed = false;

  /// It failed part way (an error, a dropped connection): the recording is used instead.
  bool failed = false;
  Completer<String>? _end;
  StreamSubscription<Uint8List>? _audio;
  final _waiting = <Uint8List>[];

  String get heard => liveTranscript(_finals, _partial);

  void _partialEvent(dynamic d) {
    _partial = d is Map ? '${d['text'] ?? ''}' : '';
    transcript.value = heard;
  }

  void _finalEvent(dynamic d) {
    final text = d is Map ? '${d['text'] ?? ''}' : '';
    if (text.isNotEmpty) _finals.add(text);
    _partial = '';
    transcript.value = heard;
  }

  void _endEvent(dynamic d) {
    _open = false;
    final text = d is Map ? '${d['text'] ?? ''}'.trim() : '';
    _finish(text.isNotEmpty ? text : heard);
  }

  void _errorEvent(dynamic _) {
    failed = true;
    _open = false;
    _finish(heard);
  }

  void _finish(String text) {
    final end = _end ??= Completer<String>();
    if (!end.isCompleted) end.complete(text);
  }

  void _detach() {
    channel
      ..off('dictation:partial', _partialEvent)
      ..off('dictation:final', _finalEvent)
      ..off('dictation:end', _endEvent)
      ..off('dictation:error', _errorEvent)
      ..off('disconnect', _errorEvent);
  }

  /// Opens a stream and sends `pcm` to it; audio from before it opened waits and goes first. False
  /// when it couldn't open: the caller carries on with the recording alone.
  Future<bool> start(Stream<Uint8List> pcm) async {
    _audio = pcm.listen((chunk) {
      if (_closed) return;
      if (_open) {
        channel.send('dictation:audio', chunk);
      } else {
        _waiting.add(chunk);
      }
    });
    try {
      if (!await channel.connect() || _closed) return _give(up: true);
      channel
        ..on('dictation:partial', _partialEvent)
        ..on('dictation:final', _finalEvent)
        ..on('dictation:end', _endEvent)
        ..on('dictation:error', _errorEvent)
        ..on('disconnect', _errorEvent);
      final ack = await channel
          .ask('dictation:start', {
            'sampleRate': liveSampleRate,
            'language': language,
          })
          .timeout(_startTimeout);
      if (_closed) {
        if (ack is Map && ack['ok'] == true) channel.send('dictation:cancel');
        return false;
      }
      if (ack is! Map || ack['ok'] != true) return _give(up: true);
      _open = true;
      for (final chunk in _waiting) {
        channel.send('dictation:audio', chunk);
      }
      _waiting.clear();
      return true;
    } catch (_) {
      return _give(up: true);
    }
  }

  bool _give({required bool up}) {
    failed = up;
    _shut();
    return false;
  }

  void _shut() {
    if (_closed) return;
    _closed = true;
    _open = false;
    unawaited(_audio?.cancel());
    _waiting.clear();
    _detach();
    channel.close();
  }

  /// No more audio. The words, once the last of them arrive; null when live input failed and the
  /// recording should be transcribed instead.
  Future<String?> stop() async {
    final ended = _end?.isCompleted ?? false;
    // Failed, or still opening when the client stopped: the recording is transcribed instead.
    if (_closed || failed || (!_open && !ended)) {
      _shut();
      return null;
    }
    // No more audio goes out; nothing waits on the microphone letting go.
    unawaited(_audio?.cancel());
    _audio = null;
    final end = _end ??= Completer<String>();
    if (_open) channel.send('dictation:stop');
    final text = await end.future.timeout(
      _finishTimeout,
      onTimeout: () {
        failed = true;
        return heard;
      },
    );
    _shut();
    return failed ? null : text.trim();
  }

  /// Drops it: nothing more is sent or kept.
  void cancel() {
    if (_open) channel.send('dictation:cancel');
    _shut();
  }

  void dispose() {
    cancel();
    transcript.dispose();
  }
}

/// Makes a live recording for the signed-in client, where the site has live input (UK and KR).
class LiveDictationConnector {
  LiveDictationConnector({required this.tenant, required this.channel});

  /// The signed-in client's site.
  final String? Function() tenant;
  final DictationChannel Function() channel;

  LiveDictation? create({required bool korean}) {
    final site = tenant();
    if (site != 'UK' && site != 'KR') return null;
    return LiveDictation(channel(), language: korean ? 'ko' : 'en');
  }
}

/// Set by the app once signed-in sessions can stream; null (tests, the web build) keeps every
/// recording on the upload-then-transcribe path.
LiveDictationConnector? liveDictation;
