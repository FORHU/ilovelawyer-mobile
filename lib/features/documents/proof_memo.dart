import 'dart:async';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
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
    WidgetsBinding.instance.removeObserver(this);
    unawaited(recorder.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(t('Voice memo', '음성 메모')),
      content: Text(
        error ??
            (recording
                ? t('Recording · $seconds s', '녹음 중 · $seconds초')
                : bytes != null
                ? t('Recording ready · $seconds s', '녹음 완료 · $seconds초')
                : t(
                    'Record up to three minutes for your case.',
                    '최대 3분 동안 녹음할 수 있습니다.',
                  )),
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
