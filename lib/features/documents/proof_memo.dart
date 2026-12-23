import 'dart:async';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../design_system/orb.dart';
import '../../design_system/theme.dart';
import '../cases/voice_recorder.dart';

class ProofMemo extends StatefulWidget {
  const ProofMemo({super.key, this.createRecorder = createMicrophoneRecorder});
  final VoiceRecorder Function() createRecorder;
  @override
  State<ProofMemo> createState() => _ProofMemoState();
}

class _ProofMemoState extends State<ProofMemo> with WidgetsBindingObserver {
  late final recorder = widget.createRecorder();
  bool recording = false, busy = false, interrupted = false;
  Timer? timer;
  int seconds = 0;

  /// The microphone's level while recording, which swells the orb behind the mic.
  StreamSubscription<double>? levels;
  double level = 0;
  Uint8List? bytes;
  String? error;
  String t(String en, String ko) =>
      Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      interrupted = true;
      if (recording && !busy) unawaited(stop());
    }
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      interrupted = false;
      error = null;
    });
    try {
      if (!await recorder.hasPermission()) throw StateError('permission');
      if (!mounted || interrupted) return;
      await recorder.start();
      if (!mounted || interrupted) {
        await recorder.stop();
        return;
      }
      recording = true;
      seconds = 0;
      levels = recorder.inputLevels.listen((v) {
        if (mounted) setState(() => level = v.clamp(0.0, 1.0));
      });
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => seconds++);
        if (seconds >= 180) unawaited(stop());
      });
    } catch (_) {
      if (mounted) {
        error = t(
          'Could not record. Check microphone access and try again.',
          '마이크 권한을 확인한 후 다시 녹음해 주세요.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> stop() async {
    if (busy || !recording) return;
    setState(() {
      busy = true;
      recording = false;
    });
    timer?.cancel();
    unawaited(levels?.cancel());
    levels = null;
    level = 0;
    try {
      final clip = await recorder.stop();
      if (clip.isEmpty) throw StateError('empty recording');
      bytes = clip;
    } catch (_) {
      if (mounted) {
        error = t(
          'No recording was captured. Try again.',
          '녹음되지 않았습니다. 다시 시도해 주세요.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    unawaited(levels?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    unawaited(recorder.dispose());
    super.dispose();
  }

  String clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Widget memoMic(BuildContext context) {
    final b = Brand.of(context);
    final color = recording ? b.danger : b.accent;
    return Semantics(
      button: true,
      label: recording
          ? t('Stop recording', '녹음 중지')
          : t('Start recording', '녹음 시작'),
      excludeSemantics: true,
      // The design's memo screen: the orb, swelling with the voice, around the mic.
      child: SizedBox.square(
        dimension: 168,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Orb(size: 168, level: recording ? level : null),
            Material(
              key: const Key('memo-mic'),
              color: color,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: busy || bytes != null
                    ? null
                    : recording
                    ? stop
                    : start,
                child: SizedBox.square(
                  dimension: 88,
                  child: Icon(
                    recording ? Icons.stop : Icons.mic,
                    size: 32,
                    color: b.onAccent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(t('Record a voice memo', '음성 메모 녹음')),
      // The design's memo screen: what to say, a big gold mic (red while it listens) and the time.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t(
              'Anything you remember: a conversation, a phone call, what someone said.',
              '기억나는 것을 무엇이든 말씀해 주세요. 나눈 대화, 통화, 누군가 한 말.',
            ),
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Brand.of(context).muted,
            ),
          ),
          const SizedBox(height: 24),
          memoMic(context),
          const SizedBox(height: 22),
          Text(
            error ??
                (recording
                    ? '● ${t('Listening', '듣는 중')} · ${clock(seconds)}'
                    : bytes != null
                    ? t(
                        'Recording ready · ${clock(seconds)}',
                        '녹음 완료 · ${clock(seconds)}',
                      )
                    : t(
                        'Record up to three minutes for your case.',
                        '최대 3분 동안 녹음할 수 있습니다.',
                      )),
            key: const Key('memo-status'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: recording ? FontWeight.w600 : FontWeight.w400,
              color: error != null || recording
                  ? Brand.of(context).danger
                  : Brand.of(context).muted,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(t('Cancel', '취소')),
        ),
        if (bytes == null)
          FilledButton(
            onPressed: busy
                ? null
                : recording
                ? stop
                : start,
            child: Text(
              recording
                  ? t('Stop recording', '녹음 중지')
                  : t('Start recording', '녹음 시작'),
            ),
          )
        else
          FilledButton(
            onPressed: () {
              final filename =
                  'voice-memo-${DateTime.now().millisecondsSinceEpoch}.wav';
              Navigator.pop(
                context,
                XFile.fromData(
                  bytes!,
                  name: filename,
                  path: filename,
                  mimeType: 'audio/wav',
                ),
              );
            },
            child: Text(t('Place in evidence space', '증거 공간에 놓기')),
          ),
      ],
    ),
  );
}
