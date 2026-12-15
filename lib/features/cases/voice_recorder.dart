import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:record/record.dart';
import '../voice/live_dictation.dart';

abstract interface class VoiceRecorder {
  Stream<double> get inputLevels;
  Future<bool> hasPermission();
  Future<void> start();
  Future<Uint8List> stop();
  Future<void> dispose();
}

VoiceRecorder createMicrophoneRecorder() => _MicrophoneRecorder();

class _MicrophoneRecorder implements VoiceRecorder, LivePcm {
  final recorder = AudioRecorder();
  final _levels = StreamController<double>.broadcast();
  final _pcm = StreamController<Uint8List>.broadcast();

  /// The same audio as it's recorded, for live dictation.
  @override
  Stream<Uint8List> get pcm => _pcm.stream;
  @override
  Stream<double> get inputLevels => _levels.stream;
  static const sampleRate = 16000;
  BytesBuilder? recorded;
  Future<void>? completed;
  Object? streamError;

  @override
  Future<bool> hasPermission() => recorder.hasPermission();
  @override
  Future<void> start() async {
    final stream = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
      ),
    );
    final buffer = recorded = BytesBuilder();
    streamError = null;
    final meter = PcmLevelMeter(_levels.add);
    completed = stream
        .forEach((bytes) {
          if (!_levels.isClosed) meter.add(bytes);
          if (!_pcm.isClosed) _pcm.add(bytes);
          // Keep at most three minutes, even if the UI timer is suspended.
          final room = sampleRate * 2 * 180 - buffer.length;
          if (room > 0) {
            buffer.add(
              room < bytes.length
                  ? Uint8List.sublistView(bytes, 0, room)
                  : bytes,
            );
          }
        })
        .catchError((Object error) {
          streamError = error;
        });
  }

  @override
  Future<Uint8List> stop() async {
    await recorder.stop();
    await completed;
    final data = recorded!.takeBytes();
    recorded = null;
    if (streamError != null) throw StateError('Audio capture interrupted');
    if (data.isEmpty) return Uint8List(0);
    final wav = Uint8List(data.length + 44);
    final header = ByteData.sublistView(wav);
    void tag(int at, String value) => wav.setAll(at, value.codeUnits);
    void u16(int at, int value) => header.setUint16(at, value, Endian.little);
    void u32(int at, int value) => header.setUint32(at, value, Endian.little);
    tag(0, 'RIFF');
    u32(4, data.length + 36);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    u32(16, 16);
    u16(20, 1);
    u16(22, 1);
    u32(24, sampleRate);
    u32(28, sampleRate * 2);
    u16(32, 2);
    u16(34, 16);
    tag(36, 'data');
    u32(40, data.length);
    wav.setAll(44, data);
    return wav;
  }

  @override
  Future<void> dispose() async {
    try {
      if (await recorder.isRecording()) await recorder.cancel();
    } finally {
      await recorder.dispose();
      await _levels.close();
      await _pcm.close();
      recorded = null;
    }
  }
}

/// Measures each 80 ms window of the same 16 kHz PCM16 audio used for upload.
class PcmLevelMeter {
  PcmLevelMeter(this.onLevel);
  final void Function(double) onLevel;
  static const samplesPerWindow = 1280;
  int _count = 0;
  int _sumSquares = 0;
  int? _lowByte;

  void add(Uint8List bytes) {
    for (final byte in bytes) {
      final low = _lowByte;
      if (low == null) {
        _lowByte = byte;
        continue;
      }
      _lowByte = null;
      final sample = (low | (byte << 8)).toSigned(16);
      _sumSquares += sample * sample;
      if (++_count == samplesPerWindow) {
        final rms = math.sqrt(_sumSquares / _count) / 32768;
        // Map the usable range (-55 to -6 dBFS) to the indicator height.
        final db = rms == 0 ? -100.0 : 20 * math.log(rms) / math.ln10;
        onLevel(((db + 55) / 49).clamp(0.0, 1.0));
        _count = 0;
        _sumSquares = 0;
      }
    }
  }
}
