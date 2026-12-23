import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../design_system/orb.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'voice_recorder.dart';
import '../voice/live_dictation.dart';
export 'voice_recorder.dart';

/// Sends a recording to POST /client/dictations and waits for its words (empty when none were
/// recognised). Throws ApiException (e.g. CONSENT_REQUIRED) or TimeoutException. [alive] stops the
/// wait early when the screen has gone.
Future<String> dictate(
  CaseRequest request,
  Uint8List clip, {
  required int seconds,
  bool Function()? alive,
}) async {
  final response = await request(
    'POST',
    '/client/dictations',
    body: DictationUpload(clip),
  );
  final job = response['id'] as String;
  final deadline = DateTime.now().add(Duration(seconds: 120 + seconds * 2));
  while ((alive?.call() ?? true) && DateTime.now().isBefore(deadline)) {
    final reply = await request(
      'GET',
      '/client/dictations/${Uri.encodeComponent(job)}',
    );
    if (reply['status'] == 'COMPLETED') {
      return (reply['text'] as String?)?.trim() ?? '';
    }
    if (reply['status'] != 'IN_PROGRESS') throw StateError('Dictation failed');
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  throw TimeoutException('Dictation timed out');
}

enum _Phase { starting, recording, processing, editing }

class VoiceIntake extends StatefulWidget {
  const VoiceIntake({
    super.key,
    required this.korean,
    required this.initialText,
    required this.maxLength,
    required this.request,
    required this.createRecorder,
    this.onReviewConsent,
    this.isNote = false,
    this.live,
  });
  final bool korean, isNote;
  final String initialText;
  final int maxLength;
  final CaseRequest request;
  final VoiceRecorder Function() createRecorder;
  final Future<void> Function(BuildContext)? onReviewConsent;

  /// Live dictation, where the site has it; the app's own connector when not given.
  final LiveDictationConnector? live;
  @override
  State<VoiceIntake> createState() => _VoiceIntakeState();
}

class _VoiceIntakeState extends State<VoiceIntake> with WidgetsBindingObserver {
  late final text = TextEditingController(text: widget.initialText);
  late final recorder = widget.createRecorder();
  _Phase phase = _Phase.starting;
  Uint8List? clip;
  String? job, error;
  bool consentRequired = false;
  bool closing = false;
  bool get active => mounted && !closing;
  Timer? timer;
  int seconds = 0;

  /// The words coming back while the client talks; null when this recording isn't live.
  LiveDictation? live;
  String t(String en, String ko) => widget.korean ? ko : en;

  /// Streams the recording as it's made, so the words show while the client talks.
  void goLive() {
    final source = recorder;
    final connector = widget.live ?? liveDictation;
    if (connector == null || source is! LivePcm) return;
    final session = connector.create(korean: widget.korean);
    if (session == null) return;
    live = session;
    unawaited(
      session.start((source as LivePcm).pcm).then((ok) {
        // It couldn't open: the recording is transcribed when it stops, as before.
        if (!ok && active && identical(live, session)) setState(() {});
      }),
    );
  }

  void dropLive() {
    live?.dispose();
    live = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (active) start();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && phase == _Phase.recording) {
      unawaited(finish(transcribe: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    dropLive();
    text.dispose();
    unawaited(recorder.dispose());
    super.dispose();
  }

  void fail(String message) {
    if (!active) return;
    setState(() {
      phase = _Phase.editing;
      error = message;
    });
  }

  Future<void> start() async {
    setState(() {
      phase = _Phase.starting;
      error = null;
      consentRequired = false;
      job = null;
      clip = null;
      seconds = 0;
    });
    try {
      if (!await recorder.hasPermission()) {
        fail(
          t(
            'Allow microphone access in your device settings, or type your story below.',
            '기기 설정에서 마이크 사용을 허용하거나 아래에 직접 입력해 주세요.',
          ),
        );
        return;
      }
      if (!active) return;
      await recorder.start();
      if (!active) return;
      goLive();
      setState(() => phase = _Phase.recording);
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => seconds++);
        if (seconds >= 180) unawaited(finish(transcribe: false));
      });
    } catch (_) {
      fail(
        t(
          'Could not start the microphone. Try again or type below.',
          '마이크를 켤 수 없습니다. 다시 시도하거나 아래에 입력해 주세요.',
        ),
      );
    }
  }

  Future<void> finish({bool transcribe = true}) async {
    if (phase != _Phase.recording) return;
    timer?.cancel();
    setState(() => phase = _Phase.processing);
    try {
      final recorded = await recorder.stop();
      final session = live;
      live = null;
      if (session != null && transcribe) {
        final words = await session.stop();
        session.dispose();
        if (!active) return;
        if (words != null && words.isNotEmpty) {
          text.text = [
            if (text.text.trim().isNotEmpty) text.text.trim(),
            words,
          ].join(' ');
          clip = null;
          setState(() => phase = _Phase.editing);
          return;
        }
        // Live input failed or heard nothing: the recording goes the usual way.
      } else {
        session?.dispose();
      }
      if (!active) return;
      if (recorded.isEmpty) {
        fail(
          t('No sound was captured. Try again.', '녹음된 소리가 없습니다. 다시 시도해 주세요.'),
        );
        return;
      }
      clip = recorded;
      if (transcribe) {
        await convert();
      } else {
        setState(() => phase = _Phase.editing);
      }
    } catch (_) {
      fail(
        t(
          'Could not read the recording. Try again.',
          '녹음 내용을 읽을 수 없습니다. 다시 시도해 주세요.',
        ),
      );
    }
  }

  Future<void> convert() async {
    setState(() {
      phase = _Phase.processing;
      error = null;
      consentRequired = false;
    });
    try {
      if (job == null) {
        final response = await widget.request(
          'POST',
          '/client/dictations',
          body: DictationUpload(clip!),
        );
        if (!active) return;
        job = response['id'] as String;
      }
      final deadline = DateTime.now().add(Duration(seconds: 120 + seconds * 2));
      while (active && DateTime.now().isBefore(deadline)) {
        final reply = await widget.request(
          'GET',
          '/client/dictations/${Uri.encodeComponent(job!)}',
        );
        if (!active) return;
        if (reply['status'] == 'COMPLETED') {
          final spoken = (reply['text'] as String?)?.trim() ?? '';
          job = null;
          clip = null;
          if (spoken.isEmpty) {
            fail(
              t(
                'No words were recognized. Try recording again or type below.',
                '말소리를 인식하지 못했습니다. 다시 녹음하거나 직접 입력해 주세요.',
              ),
            );
            return;
          }
          text.text = [
            if (text.text.trim().isNotEmpty) text.text.trim(),
            spoken,
          ].join(' ');
          setState(() => phase = _Phase.editing);
          return;
        }
        if (reply['status'] != 'IN_PROGRESS') {
          job = null;
          throw StateError('Dictation failed');
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      throw TimeoutException('Dictation timed out');
    } catch (e) {
      if (!active) return;
      if (e is ApiException && e.statusCode == 404) job = null;
      if (e is ApiException && e.code == 'CONSENT_REQUIRED') {
        consentRequired = true;
        fail(
          t(
            'Voice transcription needs your consent. You can also type your story below.',
            '음성을 글로 바꾸려면 동의가 필요합니다. 아래에 직접 입력할 수도 있습니다.',
          ),
        );
      } else {
        fail(
          t(
            'Transcription is unavailable. Retry or type your story below.',
            '지금은 음성을 글로 바꿀 수 없습니다. 다시 시도하거나 아래에 직접 입력해 주세요.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = phase == _Phase.editing;
    return PopScope<String>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          closing = true;
          timer?.cancel();
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.isNote
                            ? t('Proof note', '증거 메모')
                            : phase == _Phase.recording
                            ? t('Tell us what happened', '무슨 일이 있었는지 말씀해 주세요')
                            : t('Your story', '나의 이야기'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('voice-cancel'),
                      tooltip: t('Close', '닫기'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                if (phase == _Phase.recording) ...[
                  // The orb swells with the voice it hears.
                  Center(
                    child: ListeningOrb(
                      levels: recorder.inputLevels,
                      korean: widget.korean,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '● ${t('Listening', '듣는 중')} · ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                    key: const Key('voice-listening'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Brand.of(context).danger,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (live case final session? when !session.failed) ...[
                    LiveTranscriptBox(
                      transcript: session.transcript,
                      korean: widget.korean,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t(
                        'While you talk, your voice is sent to Amazon Transcribe and the words appear here. You can edit the text before continuing.',
                        '말하는 동안 음성이 Amazon Transcribe로 전송되고 인식된 내용이 여기에 표시됩니다. 다음 단계에서 내용을 수정할 수 있습니다.',
                      ),
                    ),
                  ] else
                    Text(
                      t(
                        'When you tap I’m done talking, your recording is sent to Amazon Transcribe. You can edit the text before continuing.',
                        '다 말했어요를 누르면 녹음이 Amazon Transcribe로 전송됩니다. 다음 단계에서 내용을 수정할 수 있습니다.',
                      ),
                    ),
                  FilledButton.icon(
                    key: const Key('voice-stop'),
                    onPressed: finish,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(Icons.stop),
                    label: Text(t('I’m done talking', '다 말했어요')),
                  ),
                  TextButton(
                    key: const Key('voice-type'),
                    onPressed: () async {
                      await finish(transcribe: false);
                      if (active) {
                        setState(() {
                          clip = null;
                          error = null;
                        });
                      }
                    },
                    child: Text(
                      widget.isNote
                          ? t('Type my note instead', '메모 직접 입력')
                          : t('Type my story instead', '대신 직접 입력하기'),
                    ),
                  ),
                ] else if (!editing) ...[
                  const LinearProgressIndicator(),
                  Text(
                    phase == _Phase.starting
                        ? t('Opening microphone…', '마이크 여는 중…')
                        : t('Preparing transcript…', '음성을 글로 변환하는 중…'),
                  ),
                ] else ...[
                  if (error != null)
                    Semantics(liveRegion: true, child: Text(error!)),
                  if (consentRequired && widget.onReviewConsent != null)
                    TextButton(
                      onPressed: () => widget.onReviewConsent!(context),
                      child: Text(t('Review consent', '동의 내용 확인')),
                    ),
                  TextField(
                    key: const Key('voice-text'),
                    controller: text,
                    minLines: 3,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: widget.isNote
                          ? t('Review or type your note', '메모 확인 또는 입력')
                          : t('Review or type your story', '내용 확인 또는 직접 입력'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (text.text.characters.length > widget.maxLength)
                    Text(
                      t(
                        'Shorten your story to ${widget.maxLength} characters.',
                        '${widget.maxLength}자 이내로 줄여 주세요.',
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const Key('voice-retry'),
                    onPressed: clip != null ? convert : start,
                    icon: Icon(clip != null ? Icons.refresh : Icons.mic_none),
                    label: Text(
                      clip != null
                          ? t('Transcribe recording', '녹음 내용 변환')
                          : t('Record again', '다시 녹음'),
                    ),
                  ),
                  FilledButton(
                    key: const Key('voice-continue'),
                    onPressed:
                        text.text.trim().isEmpty ||
                            text.text.characters.length > widget.maxLength
                        ? null
                        : () => Navigator.pop(context, text.text.trim()),
                    child: Text(
                      widget.isNote
                          ? t('Use this note', '이 메모 사용')
                          : t('Use this story', '이 내용으로 계속하기'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What live dictation has heard so far, revised as the client talks.
class LiveTranscriptBox extends StatelessWidget {
  const LiveTranscriptBox({
    super.key,
    required this.transcript,
    required this.korean,
    this.maxLines,
  });
  final ValueListenable<String> transcript;
  final bool korean;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: transcript,
    builder: (context, words, _) {
      final theme = Theme.of(context);
      return Semantics(
        liveRegion: true,
        child: Container(
          key: const Key('live-transcript'),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: .5,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: words.isEmpty
              ? Text(
                  korean ? '듣는 중…' : 'Listening…',
                  style: TextStyle(color: theme.hintColor),
                )
              : Text.rich(
                  TextSpan(
                    text: words,
                    children: [
                      // The gold caret where the next words will land.
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          key: const Key('live-caret'),
                          margin: const EdgeInsets.only(left: 2),
                          width: 2,
                          height: 18,
                          color: Brand.of(context).highlight,
                        ),
                      ),
                    ],
                  ),
                  maxLines: maxLines,
                  overflow: maxLines == null ? null : TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.4),
                ),
        ),
      );
    },
  );
}

/// The recorder's orb: it swells with the microphone's level, with the line that says whether
/// sound is coming through.
class ListeningOrb extends StatefulWidget {
  const ListeningOrb({super.key, required this.levels, required this.korean});
  final Stream<double> levels;
  final bool korean;
  @override
  State<ListeningOrb> createState() => _ListeningOrbState();
}

class _ListeningOrbState extends State<ListeningOrb> {
  late final StreamSubscription<double> subscription;
  final recent = List<double>.filled(6, 0);
  double level = 0;

  @override
  void initState() {
    super.initState();
    subscription = widget.levels.listen((value) {
      if (!mounted) return;
      setState(() {
        recent.setRange(0, recent.length - 1, recent, 1);
        recent.last = value;
        // Eased toward the new level so the orb breathes rather than jumps.
        level = level * .6 + value.clamp(0, 1) * .4;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    unawaited(subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A short peak hold keeps the status steady between syllables.
    final hasSound = recent.any((l) => l >= 0.20);
    final status = widget.korean
        ? (hasSound ? '소리 감지됨' : '소리 기다리는 중')
        : (hasSound ? 'Sound detected' : 'Listening for sound');
    return Column(
      key: const Key('voice-orb'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Orb(size: 150, level: level)),
        const SizedBox(height: 6),
        Text(
          status,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Brand.of(context).muted,
          ),
        ),
      ],
    );
  }
}
