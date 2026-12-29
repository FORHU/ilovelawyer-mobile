import '../../design_system/readable_width.dart';
import 'dart:async';
import '../documents/proof_date.dart';
import 'story_attachments.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../documents/add_proof_sheet.dart';
import '../documents/documents_repository.dart';
import 'evidence_references.dart';
import 'voice_intake.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'story_flow.dart';

String _copy(BuildContext context, String en, String ko) =>
    Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
String _root(String id) => '/cases/${Uri.encodeComponent(id)}';
List<Json> _rows(dynamic raw) => (raw as List? ?? const []).cast<Json>();

class _FollowupFrame extends StatelessWidget {
  const _FollowupFrame({
    required this.id,
    required this.title,
    required this.content,
    this.header,
    this.footer,
    this.error,
    this.retry,
  });
  final String id, title;
  final Widget content;

  /// In place of the folder cover: the Questions step's own title and progress.
  final Widget? header;
  final Widget? footer;
  final String? error;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) {
    final home = _root(id);
    return Scaffold(
      body: ReadableWidth(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        icon: const Icon(Icons.arrow_back, size: 16),
                        onPressed: () => context.go(home),
                        label: Text(
                          _copy(context, 'Your case', '내 사건'),
                          style: const TextStyle(
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: PopupMenuButton<String>(
                        onSelected: (v) => context.go(v),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: '$home?tab=overview',
                            child: Text(
                              _copy(context, 'Case overview', '사건 개요'),
                            ),
                          ),
                          PopupMenuItem(
                            value: '$home?tab=docs',
                            child: Text(_copy(context, 'Documents', '문서')),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _copy(context, 'Case details', '사건 정보'),
                                ),
                              ),
                              const Icon(Icons.expand_more, size: 16),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              header ??
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: FolderCover(title, compact: true),
                  ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                      if (retry != null)
                        TextButton(
                          onPressed: retry,
                          child: Text(_copy(context, 'Retry', '다시 시도')),
                        ),
                    ],
                  ),
                ),
              Expanded(child: content),
              if (footer != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Brand.of(context).line),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: footer,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Questions step after the story (/cases/:id/questions), as the web's QuestionsScreen: the
/// details the case still needs, one at a time, each with why it's asked and answers to tap. While
/// the story is still being read or the list written, it says so and waits.
class CaseQuestions extends StatefulWidget {
  const CaseQuestions({
    super.key,
    required this.caseId,
    required this.tenant,
    required this.request,
    required this.openClient,
    this.onCaseChanged,
    this.onReviewConsent,
    this.confirmRecording,
    this.createVoiceRecorder = createMicrophoneRecorder,
  });
  final Future<void> Function(BuildContext)? onReviewConsent;
  final Future<bool> Function(BuildContext)? confirmRecording;
  final VoiceRecorder Function() createVoiceRecorder;
  final String caseId, tenant;
  final CaseRequest request;
  final Future<bool> Function(Uri) openClient;
  final VoidCallback? onCaseChanged;
  @override
  State<CaseQuestions> createState() => _QuestionsState();
}

/// What the client said to the question they're on, shown at once while it's saved.
typedef _Pending = ({String? text, bool skipped});

class _QuestionsState extends State<CaseQuestions> {
  final text = TextEditingController(), scroll = ScrollController();
  Json? state;
  Object? loadError;
  bool loading = false;

  /// The questions can't be shown yet, and why: 'reading' the story, or 'writing' the list.
  String? preparing;
  _Pending? pending;
  // How what's in the box got there: spoken until the client edits it by hand.
  String via = 'typed';
  String? dictated, error;
  String get path => '/client${_root(widget.caseId)}/questions';
  String get home => _root(widget.caseId);
  bool get saving => pending != null;
  Map? get openQuestion {
    final data = state;
    return data != null && data['status'] == 'OPEN'
        ? data['current'] as Map?
        : null;
  }

  String t(String en, String ko) => _copy(context, en, ko);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    text.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  void show(Json response) {
    setState(() => state = response);
    // Planning can save a location, and an answer can finish saving after the client goes back.
    widget.onCaseChanged?.call();
    toEnd();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      final response = await startQuestions(
        widget.request,
        widget.caseId,
        alive: () => mounted,
        onPreparing: (why) {
          if (mounted) setState(() => preparing = why);
        },
      );
      if (mounted) show(response);
    } catch (e) {
      if (mounted) setState(() => loadError = e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// The screen was behind (answered elsewhere, a double tap): the questions are read again, and
  /// the right one shows.
  Future<void> catchUp() async {
    try {
      final response = await widget.request(
        'POST',
        path,
        body: {'mode': 'conversation'},
      );
      if (mounted && response != null) show(response as Json);
    } catch (_) {
      /* The screen keeps the last known question. */
    }
  }

  Future<void> reply(
    _Pending said,
    Future<dynamic> Function() call, {
    String? restore,
    required String fallback,
  }) async {
    setState(() {
      error = null;
      pending = said;
    });
    toEnd();
    try {
      final response = await call() as Json?;
      if (!mounted) return;
      setState(() {
        pending = null;
        via = 'typed';
        dictated = null;
      });
      if (response != null) show(response);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        pending = null;
        // What was typed or said comes back into the box, to send again.
        if (restore != null) text.text = restore;
      });
      if (isBehind(e)) {
        await catchUp();
        return;
      }
      setState(
        () => error = e is ApiException && e.message.isNotEmpty
            ? e.message
            : fallback,
      );
    }
  }

  void send(String value, String how) {
    final said = value.trim();
    final messages = state?['messages'] as List?;
    final current = openQuestion;
    if ((messages == null && current == null) || saving || said.isEmpty) {
      return;
    }
    if (how != 'tap') text.clear();
    reply(
      (text: said, skipped: false),
      () => widget.request(
        'POST',
        '$path/${messages != null ? 'conversation' : 'answer'}',
        body: messages != null
            ? {
                'after': messages.isEmpty ? null : messages.last['id'],
                'text': said,
              }
            : {'questionId': current!['id'], 'text': said, 'via': how},
      ),
      restore: how == 'tap' ? null : said,
      fallback: t(
        'We couldn’t save your answer. Try again.',
        '답변을 저장하지 못했어요. 다시 시도해 주세요.',
      ),
    );
  }

  /// "I don't know, skip": shown as "I'm not sure." in the client's language.
  void skip() {
    final current = openQuestion;
    if (current == null || saving) return;
    reply(
      (text: null, skipped: true),
      () => widget.request(
        'POST',
        '$path/skip',
        body: {
          'questionId': current['id'],
          'text': t('I’m not sure.', '잘 모르겠어요.'),
        },
      ),
      fallback: t(
        'We couldn’t skip that just now. Try again.',
        '지금은 건너뛰지 못했어요. 다시 시도해 주세요.',
      ),
    );
  }

  Future<void> dictate() async {
    if (widget.confirmRecording != null &&
        (await widget.confirmRecording!(context) != true || !mounted)) {
      return;
    }
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => VoiceIntake(
        korean:
            widget.tenant == 'KR' &&
            Localizations.localeOf(context).languageCode == 'ko',
        initialText: text.text,
        maxLength: state?['messages'] is List ? 8000 : 1500,
        request: widget.request,
        createRecorder: widget.createVoiceRecorder,
        onReviewConsent: widget.onReviewConsent,
      ),
    );
    if (mounted && result != null) {
      setState(() {
        text.text = result;
        dictated = result;
        via = 'voice';
      });
    }
  }

  /// The conversation so far, oldest first (the web's threadOf).
  List<Widget> thread(Json data) {
    final messages = data['messages'] as List?;
    if (messages != null) {
      return [
        for (final m in messages.whereType<Map>())
          m['role'] == 'user'
              ? _MyBubble(text: m['text'] as String?)
              : _AiBubble(text: m['text'] as String? ?? ''),
      ];
    }
    final turns = <Widget>[];
    String? clarification;
    for (final h in _rows(data['history'])) {
      if (clarification != h['id']) {
        turns.add(
          _AiBubble(
            text: h['question'] as String? ?? '',
            why: h['why'] as String?,
          ),
        );
      }
      turns.add(
        _MyBubble(
          text: h['answer'] as String?,
          skipped: h['skipped'] == true || h['answer'] == null,
        ),
      );
      final reply = h['reply'] as String?;
      if (reply != null && reply.isNotEmpty) turns.add(_AiBubble(text: reply));
      clarification = h['clarification'] == true ? h['id'] as String? : null;
    }
    final current = data['current'] as Map?;
    if (current != null && current['id'] != clarification) {
      turns.add(
        _AiBubble(
          text: current['question'] as String? ?? '',
          why: current['why'] as String?,
        ),
      );
    }
    return turns;
  }

  String endMessage(Json data) {
    if ((data['total'] as int? ?? 0) == 0) {
      return t(
        'You’ve told us everything we need for now.',
        '지금 필요한 내용은 모두 말씀해 주셨어요.',
      );
    }
    return (data['skipped'] as int? ?? 0) > 0
        ? t(
            'That’s everything for now. Your lawyer will ask about what you skipped. Next, add any documents you have.',
            '지금은 여기까지예요. 건너뛴 내용은 변호사가 여쭤볼 거예요. 다음으로 갖고 계신 서류를 올려 주세요.',
          )
        : t(
            'That’s everything I need. Next, add any documents you have, like letters, payslips or a contract.',
            '필요한 내용은 모두 들었어요. 다음으로 편지, 급여명세서, 계약서 같은 서류가 있으면 올려 주세요.',
          );
  }

  List<String> suggestions(Json? data) {
    final messages = data?['messages'] as List?;
    if (messages == null) {
      return ((data?['current'] as Map?)?['chips'] as List? ?? const [])
          .whereType<String>()
          .toList();
    }
    final last = messages.isEmpty ? null : messages.last as Map;
    return last?['role'] == 'assistant'
        ? (last?['suggestions'] as List? ?? const [])
              .whereType<String>()
              .toList()
        : const [];
  }

  Widget header(Json? data) {
    final b = Brand.of(context);
    final conversational = data?['messages'] is List;
    final total = data?['total'] as int? ?? 0;
    final done =
        ((data?['answered'] as int? ?? 0) + (data?['skipped'] as int? ?? 0))
            .clamp(0, total);
    final progress = data != null && !conversational && total > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                // The design's quiet top row: what this is, and how far along, over a thin bar.
                child: Semantics(
                  header: true,
                  child: Text(
                    conversational
                        ? t('Your story', '나의 이야기')
                        : t('Questions', '질문'),
                    key: const Key('questions-title'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .6,
                      color: b.muted,
                    ),
                  ),
                ),
              ),
              if (progress)
                Text(
                  t('$done of $total details', '$total개 중 $done개 완료'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: .6,
                    color: b.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          if (progress) ...[
            const SizedBox(height: 10),
            Semantics(
              label: t('Details answered', '답변한 항목'),
              value: '$done / $total',
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: done / total),
                duration: const Duration(milliseconds: 300),
                builder: (_, value, _) => LinearProgressIndicator(
                  value: value,
                  backgroundColor: b.line,
                  color: b.accent,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget finished() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => context.go('$home/evidence'),
        child: Text(t('Add your proof', '증거 추가하기')),
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => context.go(home),
        child: Text(t('Open my case', '내 사건 열기')),
      ),
    ],
  );

  Widget unavailable() {
    final err = loadError;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            err is ApiException && err.code == 'INTAKE_RUNNING'
                ? t(
                    'We’re still reading your story. Try again in a moment, or carry on in your case.',
                    '아직 이야기를 읽고 있어요. 잠시 후 다시 시도하시거나 사건 화면에서 계속하세요.',
                  )
                : t(
                    'We couldn’t prepare your questions just now. Try again, or carry on in your case, where we’ll ask as we go.',
                    '지금은 질문을 준비하지 못했어요. 다시 시도하시거나 사건 화면에서 계속하세요. 진행하면서 여쭤볼게요.',
                  ),
            style: const TextStyle(fontSize: 15, height: 1.55),
          ),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: loading ? null : load,
            child: Text(
              loading
                  ? t('Trying again…', '다시 시도하는 중…')
                  : t('Try again', '다시 시도'),
            ),
          ),
        ),
      ],
    );
  }

  Widget answerBar(Json data) {
    final b = Brand.of(context);
    final conversational = data['messages'] is List;
    final current = data['status'] == 'OPEN' ? data['current'] as Map? : null;
    final chips = suggestions(data);
    final canSend = text.text.trim().isNotEmpty && !saving;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(fontSize: 13, color: b.danger),
              ),
            ),
          ),
        if (chips.isNotEmpty && !saving)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              label: t('Suggested answers', '추천 답변'),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final chip in chips)
                    ActionChip(
                      label: Text(chip),
                      backgroundColor: b.panel,
                      shape: StadiumBorder(
                        side: BorderSide(color: b.text.withValues(alpha: .18)),
                      ),
                      onPressed: () => send(chip, 'tap'),
                    ),
                ],
              ),
            ),
          ),
        // A card: the message across its full width, growing as it's written, and the voice and
        // send buttons on a row of their own beneath it.
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: b.panel,
            border: Border.all(color: b.line),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: text,
                minLines: 1,
                maxLines: 6,
                maxLength: conversational ? 8000 : 1500,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => send(text.text, via),
                onChanged: (value) => setState(() {
                  via = value == dictated ? 'voice' : 'typed';
                  error = null;
                }),
                style: const TextStyle(fontSize: 16, height: 1.5),
                decoration: InputDecoration(
                  hintText: conversational
                      ? t('Message', '메시지')
                      : t('Type your answer', '답변을 입력하세요'),
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: t('Answer by voice', '말로 답하기'),
                    style: IconButton.styleFrom(
                      backgroundColor: b.accent.withValues(alpha: .14),
                      foregroundColor: b.accent,
                    ),
                    icon: const Icon(Icons.mic_none),
                    onPressed: saving ? null : dictate,
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: t('Send', '보내기'),
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: canSend ? () => send(text.text, via) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(
            children: [
              if (!conversational)
                Expanded(
                  child: Text(
                    (current?['chips'] as List? ?? const []).isNotEmpty
                        ? t(
                            'Talk, type, or tap a suggestion.',
                            '말하거나, 쓰거나, 추천 답변을 눌러 주세요.',
                          )
                        : t('Talk or type your answer.', '말하거나 써서 답해 주세요.'),
                    style: TextStyle(fontSize: 13, color: b.muted),
                  ),
                )
              else
                const Spacer(),
              TextButton(
                onPressed: conversational
                    ? () => context.go('$home/evidence')
                    : saving || current == null
                    ? null
                    : skip,
                child: Text(
                  conversational
                      ? t('Add your proof', '증거 추가하기')
                      : t('I don’t know, skip', '모르겠어요, 건너뛰기'),
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    decorationColor: b.accent,
                    color: b.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = state;
    final Widget content;
    final Widget? footer;
    if (data == null && loadError != null) {
      content = unavailable();
      footer = finished();
    } else if (data == null) {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
        child: Align(
          alignment: Alignment.topLeft,
          child: WorkingStatus(
            preparing == 'reading'
                ? t('Still reading your story…', '아직 이야기를 읽고 있어요…')
                : t('Getting your questions ready…', '질문을 준비하고 있어요…'),
          ),
        ),
      );
      footer = OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => context.go('$home/evidence'),
        child: Text(t('Skip to proof', '증거 추가로 건너뛰기')),
      );
    } else {
      final said = pending;
      final done = data['status'] == 'DONE' && data['messages'] is! List;
      content = Semantics(
        liveRegion: true,
        label: data['messages'] is List
            ? t('Your story', '나의 이야기')
            : t('Questions about your case', '사건에 대한 질문'),
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: [
            for (final turn in thread(data))
              Padding(padding: const EdgeInsets.only(bottom: 12), child: turn),
            if (said != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _MyBubble(text: said.text, skipped: said.skipped),
              ),
              Padding(
                key: const Key('questions-saving'),
                padding: const EdgeInsets.only(left: 38, bottom: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TypingDots(
                    label: t('Saving your answer', '답변을 저장하는 중'),
                  ),
                ),
              ),
            ],
            if (done) _AiBubble(text: endMessage(data)),
          ],
        ),
      );
      footer = done ? finished() : answerBar(data);
    }
    return _FollowupFrame(
      id: widget.caseId,
      title: t('Questions', '질문'),
      header: header(data),
      content: content,
      footer: footer,
    );
  }
}

class _AiBubble extends StatelessWidget {
  const _AiBubble({required this.text, this.why});
  final String text;
  final String? why;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: CircleAvatar(
              radius: 14,
              backgroundColor: b.accent,
              child: Text(
                'i',
                style: display(15).copyWith(color: b.onAccent, height: 1),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.5,
                      color: b.text,
                    ),
                  ),
                  if (why != null && why!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${_copy(context, 'Why we ask:', '질문하는 이유:')} $why',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: b.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The client's answer: a light bubble on the right. A skipped answer shows "I'm not sure."
class _MyBubble extends StatelessWidget {
  const _MyBubble({required this.text, this.skipped = false});
  final String? text;
  final bool skipped;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .85 - 32,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: b.raised,
            border: Border.all(color: b.line),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: skipped || text == null
              ? Text(
                  _copy(context, 'I’m not sure.', '잘 모르겠어요.'),
                  style: TextStyle(
                    fontSize: 15,
                    fontStyle: FontStyle.italic,
                    color: b.muted,
                  ),
                )
              : Text(
                  text!,
                  style: TextStyle(fontSize: 15, height: 1.5, color: b.text),
                ),
        ),
      ),
    );
  }
}

class CaseProof extends StatefulWidget {
  const CaseProof({
    super.key,
    required this.caseId,
    required this.tenant,
    required this.request,
    required this.openClient,
    this.documents,
    this.onProofChanged,
    this.earlyFiles,
    this.confirmRecording,
  });
  final DocumentsRepository? documents;
  final VoidCallback? onProofChanged;
  final Future<bool> Function(BuildContext)? confirmRecording;
  final StoryAttachments? earlyFiles;
  final String caseId, tenant;
  final CaseRequest request;
  final Future<bool> Function(Uri) openClient;
  @override
  State<CaseProof> createState() => _ProofState();
}

class _ProofState extends State<CaseProof> {
  List<Json> docs = [], drafts = [], suggestions = [];
  final dates = <String, List<ProofDate>>{};
  bool busy = false, loaded = false, finished = false;
  bool suggestionsFailed = false, loadingSuggestions = false;
  int suggestionGeneration = 0;
  String? error;

  /// No connection: proof can't be added until it's back, as the web's "You're offline".
  bool offline = false;
  Timer? reconnect;
  bool get locked => busy || offline;
  String get base => '/client${_root(widget.caseId)}';
  String t(String e, String k) => _copy(context, e, k);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reconnect?.cancel();
    super.dispose();
  }

  /// A request that never reached the API, as opposed to one it refused.
  static bool isNetworkFailure(Object e) =>
      e is http.ClientException || e is TimeoutException;

  /// Marks the screen offline and looks for the connection every few seconds, reloading once a
  /// request gets through.
  void goOffline() {
    if (!mounted) return;
    setState(() {
      offline = true;
      error = null;
    });
    reconnect ??= Timer.periodic(const Duration(seconds: 5), (_) async {
      try {
        await widget.request('GET', base);
      } catch (e) {
        if (isNetworkFailure(e)) return;
      }
      reconnect?.cancel();
      reconnect = null;
      if (!mounted) return;
      setState(() => offline = false);
      await load();
    });
  }

  Future<void> action(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
    } catch (e) {
      if (isNetworkFailure(e)) {
        goOffline();
      } else if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.message
              : t(
                  'Could not update your proof. Try again.',
                  '증거를 업데이트할 수 없습니다. 다시 시도해 주세요.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    final result = await Future.wait([
      widget.request('GET', base),
      widget.request('GET', '$base/evidence/drafts'),
    ]);
    if (mounted) {
      setState(() {
        docs = _rows(result[0]['documents']);
        drafts = _rows(result[1]);
        loaded = true;
      });
      unawaited(loadSuggestions());
    }
  }

  Future<void> loadSuggestions() async {
    final generation = ++suggestionGeneration;
    setState(() {
      loadingSuggestions = true;
      suggestionsFailed = false;
    });
    try {
      final response = await widget.request(
        'POST',
        '$base/evidence-suggestions',
        body: {},
      );
      if (mounted && generation == suggestionGeneration) {
        setState(() => suggestions = _rows(response['suggestions']));
      }
    } catch (e) {
      if (mounted && generation == suggestionGeneration) {
        setState(() => suggestionsFailed = true);
        if (isNetworkFailure(e)) goOffline();
      }
    } finally {
      if (mounted && generation == suggestionGeneration) {
        setState(() => loadingSuggestions = false);
      }
    }
  }

  Future<void> load() => action(refresh);
  Future<void> draftNote(Json draft) async {
    var value = draft['note'] as String? ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(draft['name']),
        content: TextFormField(
          initialValue: value,
          maxLength: 500,
          onChanged: (v) => value = v,
          decoration: InputDecoration(labelText: t('Note', '메모')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value.trim()),
            child: Text(t('Save', '저장')),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      await action(() async {
        await widget.request(
          'PATCH',
          "$base/evidence/drafts/${Uri.encodeComponent(draft['id'])}/note",
          body: {'note': result},
        );
        await refresh();
      });
    }
  }

  Future<void> upload([
    String? suggestionId,
    bool addOriginalEmail = false,
    ProofStart? start,
  ]) async {
    final documents = widget.documents;
    if (documents == null) {
      await context.push('${_root(widget.caseId)}?tab=docs');
    } else {
      final saved = await showAddProofSheet(
        context,
        documents: documents,
        caseId: widget.caseId,
        tenant: widget.tenant,
        stagingOnly: true,
        addOriginalEmail: addOriginalEmail,
        start: start,
        confirmRecording: widget.confirmRecording,
        suggestionId: suggestionId,
      );
      if (saved && mounted) widget.onProofChanged?.call();
    }
    if (mounted) await load();
  }

  Future<void> finish() => action(() async {
    // A draft created in a different session must be visible before the client confirms it.
    final latest = _rows(await widget.request('GET', '$base/evidence/drafts'));
    if (!mounted) return;
    if (latest.length != drafts.length ||
        latest.any(
          (d) => !drafts.any(
            (seen) =>
                seen['id'] == d['id'] &&
                seen['note'] == d['note'] &&
                sameProofDates(seen, d),
          ),
        )) {
      await refresh();
      if (mounted) {
        setState(
          () => error = t(
            'Your pending proof changed. Review it before finishing.',
            '보류 중인 증거가 변경되었습니다. 완료하기 전에 확인하세요.',
          ),
        );
      }
      return;
    }
    try {
      for (final d in latest) {
        await widget.request(
          'POST',
          "$base/evidence/drafts/${Uri.encodeComponent(d['id'] as String)}/confirm",
          body: proofDateConfirmation(dates[d['id']], d),
        );
      }
      await widget.request('POST', '$base/evidence/done', body: {});
      if (mounted) widget.onProofChanged?.call();
    } catch (_) {
      await refresh();
      rethrow;
    }
    if (mounted) setState(() => finished = true);
  });
  Future<void> removeDocument(Json doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Remove this from your case?', '사건에서 삭제할까요?')),
        content: Text(doc['name'] as String),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Remove', '삭제')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await action(() async {
      await widget.request(
        'DELETE',
        "$base/documents/${Uri.encodeComponent(doc['id'] as String)}",
      );
      await refresh();
    });
  }

  Future<void> editNote(Json doc) async {
    final kr = widget.tenant == 'KR';
    final review = doc['noteReview'] as Map?;
    final suggestion =
        review?['suggestion'] ?? (doc['noteBy'] == 'AI' ? doc['note'] : null);
    final suggested =
        kr &&
        suggestion != null &&
        (review == null || review['status'] == 'SUGGESTED');
    String decision = suggested ? 'EDIT' : 'MANUAL';
    String value = (suggested ? suggestion : doc['note']) as String? ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          suggested
              ? t('Review suggested note', '추천 메모 검토')
              : t('Edit note', '메모 수정'),
        ),
        content: TextFormField(
          initialValue: value,
          maxLength: 500,
          minLines: 2,
          maxLines: 5,
          onChanged: (v) => value = v,
        ),
        actions: [
          if (suggested) ...[
            TextButton(
              onPressed: () {
                decision = 'ACCEPT';
                Navigator.pop(c, '');
              },
              child: Text(t('Accept suggestion', '추천 수락')),
            ),
            TextButton(
              onPressed: () {
                decision = 'DECLINE';
                Navigator.pop(c, '');
              },
              child: Text(t('Decline suggestion', '추천 거절')),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value.trim()),
            child: Text(t('Save', '저장')),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    await action(() async {
      final endpoint =
          "$base/documents/${Uri.encodeComponent(doc['id'] as String)}";
      if (kr) {
        await widget.request(
          'POST',
          '$endpoint/note-review',
          body: {
            'action': decision,
            'revision': review?['revision'] ?? 0,
            if (decision == 'EDIT' || decision == 'MANUAL') 'note': result,
          },
        );
      } else {
        await widget.request('PATCH', '$endpoint/note', body: {'note': result});
      }
      await refresh();
    });
  }

  /// The design's dashed gold "Add proof" card, at the top of the evidence space.
  Widget addProofCard() {
    final b = Brand.of(context);
    return OutlinedButton(
      key: const Key('add-proof'),
      onPressed: locked ? null : upload,
      style: OutlinedButton.styleFrom(
        backgroundColor: b.accent.withValues(alpha: .1),
        side: BorderSide(color: b.accent, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.all(14),
        alignment: AlignmentDirectional.centerStart,
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: b.accent,
            child: Icon(Icons.add, color: b.onAccent, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('Add proof', '증거 더하기'),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                ),
                Text(
                  t('Photo, file, voice memo or email', '사진, 파일, 음성 메모 또는 이메일'),
                  style: TextStyle(fontSize: 12.5, color: b.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool explained(Json d) => (d['note'] as String?)?.trim().isNotEmpty == true;

  /// Whether a staged item has the client's note yet: "Explained" in green, else "Needs a note".
  Widget noteStatus(Json d) {
    final b = Brand.of(context);
    final ok = explained(d);
    final color = ok ? b.success : b.accent;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            ok ? t('Explained', '설명 완료') : t('Needs a note', '메모 필요'),
            key: ValueKey('note-status-${d['id']}'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// How many staged items carry a note, over a thin green bar.
  Widget explainedProgress() {
    final b = Brand.of(context);
    final done = drafts.where(explained).length;
    final all = done == drafts.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            all
                ? t('All explained ✓', '모두 설명 완료 ✓')
                : t(
                    '$done of ${drafts.length} explained',
                    '${drafts.length}개 중 $done개 설명 완료',
                  ),
            key: const Key('explained-progress'),
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: all ? FontWeight.w600 : FontWeight.w400,
              color: all ? b.success : b.muted,
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: drafts.isEmpty ? 0 : done / drafts.length,
            minHeight: 4,
            color: b.success,
            backgroundColor: b.line,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Widget section(String name) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Text(
      name,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
    ),
  );

  Future<void> setDismissed(String id, bool dismissed) => action(() async {
    final obj = await widget.request(
      'PATCH',
      '$base/evidence-suggestions/${Uri.encodeComponent(id)}',
      body: {'dismissed': dismissed},
    );
    if (mounted) setState(() => suggestions = _rows(obj['suggestions']));
  });

  /// What a suggestion's own button says, as the web's SOURCE_ACTION.
  String sourceAction(String source) => switch (source) {
    'photos' => t('Add photo or file', '사진이나 파일 추가'),
    'email' => t('Add emails', '이메일 추가'),
    'memo' => t('Record a memo', '음성 메모 녹음'),
    _ => t('Add a file', '파일 추가'),
  };

  /// One suggestion, as the web's SuggestionCard: its own way to add it (a file, Gmail, a memo or
  /// a saved email), "I don't have this", and once added, what was added with Remove and Add more.
  Widget suggestionCard(Json s) {
    final b = Brand.of(context);
    final id = s['id'] as String;
    final state = s['state'] as String?;
    final source = s['source'] as String? ?? 'files';
    final why = s['why'] as String?;
    // Gmail is searched everywhere but KR, which chooses a saved copy instead.
    final canSearchEmail = widget.tenant != 'KR';
    final addLocked = locked || widget.documents == null;
    final filled = docs
        .where(
          (d) => d['id'] == s['documentId'] || d['evidenceSuggestionId'] == id,
        )
        .toList();
    final pending = drafts.any((d) => d['suggestionId'] == id);
    Widget quiet(String label, VoidCallback? onTap) =>
        TextButton(onPressed: onTap, child: Text(label));
    Widget soft(String label, VoidCallback? onTap) =>
        OutlinedButton(onPressed: onTap, child: Text(label));
    VoidCallback? add(ProofStart start) =>
        addLocked ? null : () => upload(id, false, start);
    return Opacity(
      opacity: state == 'DISMISSED' ? .75 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s['title'] as String? ?? '',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: state == 'DISMISSED' ? b.muted : b.text,
                        ),
                      ),
                      if (state != 'DISMISSED' && why != null && why.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            why,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: b.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (state == 'ADDED')
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: b.accent.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check, size: 12, color: b.accent),
                        const SizedBox(width: 4),
                        Text(
                          t('Added', '추가됨'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (state == 'ADDED')
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final d in filled) ...[
                    Text(
                      d['name'] as String? ?? '',
                      style: TextStyle(fontSize: 13, color: b.muted),
                    ),
                    quiet(
                      t('Remove', '삭제'),
                      locked ? null : () => removeDocument(d),
                    ),
                  ],
                  if (source == 'email' && canSearchEmail)
                    quiet(sourceAction('email'), add(ProofStart.email)),
                  quiet(t('Add more', '더 추가하기'), add(ProofStart.file)),
                ],
              ),
            if (state == 'OPEN')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if ((source == 'email' && canSearchEmail) ||
                        source == 'memo') ...[
                      soft(
                        sourceAction(source),
                        add(
                          source == 'email'
                              ? ProofStart.email
                              : ProofStart.memo,
                        ),
                      ),
                      quiet(
                        t('Add a file instead', '대신 파일 추가'),
                        add(ProofStart.file),
                      ),
                    ] else
                      soft(
                        source == 'email'
                            ? t(
                                'Choose a saved email (PDF or text)',
                                '저장한 이메일 선택 (PDF 또는 텍스트)',
                              )
                            : sourceAction(source),
                        add(
                          source == 'email'
                              ? ProofStart.savedEmail
                              : ProofStart.file,
                        ),
                      ),
                    quiet(
                      t('I don’t have this', '갖고 있지 않아요'),
                      locked || pending ? null : () => setDismissed(id, true),
                    ),
                  ],
                ),
              ),
            if (state == 'DISMISSED')
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    t(
                      'You don’t have this. Your lawyer can ask about it.',
                      '갖고 있지 않은 자료예요. 변호사가 이에 대해 물어볼 수 있어요.',
                    ),
                    style: TextStyle(fontSize: 13, color: b.muted),
                  ),
                  quiet(
                    t('Undo', '되돌리기'),
                    locked ? null : () => setDismissed(id, false),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Items the client can't upload yet (a paper receipt, a witness), on every site as on the web.
  Widget heldEvidence() => Card(
    elevation: 0,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: Brand.of(context).line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: ListTile(
      title: Text(t('Evidence held elsewhere', '별도로 보관 중인 증거')),
      subtitle: Text(
        t(
          'Record items you cannot upload yet.',
          '종이 영수증이나 증인 진술서처럼 아직 업로드할 수 없는 자료를 기록하세요.',
        ),
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EvidenceReferences(
            request: widget.request,
            caseId: widget.caseId,
            documents: docs,
          ),
        ),
      ),
    ),
  );

  Widget offlineNotice() => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: Brand.of(context).line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t(
                'You’re offline. You can add proof when you’re back online.',
                '오프라인 상태예요. 다시 연결되면 증거를 추가할 수 있어요.',
              ),
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
        ],
      ),
    ),
  );

  /// "Your case is ready": what the case has, as the web's checklist.
  Widget checkRow(String label, String value, {bool ok = true}) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ok) const Icon(Icons.check, size: 14),
        if (ok) const SizedBox(width: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kr = widget.tenant == 'KR';
    final b = Brand.of(context);
    if (finished) {
      // Only what the client said they don't have: one they just haven't added says nothing (api#930).
      final missing = suggestions
          .where((s) => s['state'] == 'DISMISSED')
          .length;
      final proof = docs.length + drafts.length;
      return _FollowupFrame(
        id: widget.caseId,
        title: t('Your case is ready', '사건 준비가 끝났어요'),
        content: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              t(
                'Here’s what your case has. You can add more any time.',
                '지금 사건에 있는 내용이에요. 언제든 더 추가할 수 있어요.',
              ),
              style: TextStyle(fontSize: 15, height: 1.55, color: b.muted),
            ),
            const SizedBox(height: 12),
            heldEvidence(),
            checkRow(t('Your story', '나의 이야기'), t('Told', '말씀하셨어요')),
            checkRow(
              t('Proof', '증거'),
              proof == 1
                  ? t('1 document', '서류 1개')
                  : t('$proof documents', '서류 $proof개'),
              ok: proof > 0,
            ),
            if (missing > 0)
              checkRow(
                t('Not added', '추가 안 함'),
                t(
                  '$missing for your lawyer to ask about',
                  '변호사가 물어볼 항목 $missing개',
                ),
                ok: false,
              ),
            if (widget.tenant != 'PH')
              TextButton(
                onPressed: () => context.push(
                  '/lawyers?caseId=${Uri.encodeQueryComponent(widget.caseId)}',
                ),
                child: Text(t('Request a lawyer', '변호사 상담 요청')),
              ),
            TextButton(
              onPressed: () async {
                setState(() => finished = false);
                await load();
              },
              child: Text(t('Add more evidence', '증거 더 추가하기')),
            ),
            TextButton(
              onPressed: () => context.go('/cases'),
              child: Text(t('Go to my cases', '내 사건으로 가기')),
            ),
          ],
        ),
        footer: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => context.go('${_root(widget.caseId)}?tab=overview'),
            child: Text(t('Open my case', '내 사건 열기')),
          ),
        ),
      );
    }

    final added = suggestions.where((s) => s['state'] == 'ADDED').length;
    return _FollowupFrame(
      id: widget.caseId,
      title: t('Add your proof', '증거 추가하기'),
      error: error,
      retry: locked ? null : load,
      content: !loaded
          ? (busy
                ? const Center(child: CircularProgressIndicator())
                : offline
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [offlineNotice()],
                  )
                : const SizedBox())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                // How far along it is, as the web's header.
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: suggestions.isEmpty
                            ? const SizedBox()
                            : Text(
                                t(
                                  '$added of ${suggestions.length} suggested added',
                                  '제안된 ${suggestions.length}개 중 $added개 추가됨',
                                ),
                                style: TextStyle(fontSize: 14, color: b.muted),
                              ),
                      ),
                      Text(
                        t('${docs.length} added', '${docs.length}개 추가됨'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: b.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (kr)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      t(
                        'Remove resident registration numbers before uploading. The original file is stored as uploaded.',
                        '업로드 전에 주민등록번호를 지워 주세요. 추출한 텍스트와 AI 채팅에서는 번호를 가리지만 원본 파일은 업로드한 그대로 저장됩니다.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Row(
                  children: [
                    const Icon(Icons.lock_outline, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        kr
                            ? t(
                                'Adding proof saves it to your case. When you request a consultation, you choose what the lawyer may see after approval.',
                                '추가한 증거는 내 사건에 저장돼요. 상담을 요청할 때 승인 후 변호사가 볼 수 있는 자료를 직접 선택해요.',
                              )
                            : t(
                                'Adding proof saves it to your case.',
                                '추가한 증거는 내 사건에 저장돼요.',
                              ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                if (offline) offlineNotice(),
                if (widget.earlyFiles case final early?)
                  StoryAttachmentStatus(
                    attachments: early,
                    korean:
                        Localizations.localeOf(context).languageCode == 'ko',
                    onStage: locked
                        ? null
                        : (item) => action(() async {
                            await early.stage(item);
                            await refresh();
                          }),
                  ),
                const SizedBox(height: 16),
                addProofCard(),
                if (drafts.isNotEmpty) ...[
                  section(t('In your evidence space', '증거 공간에 있는 자료')),
                  explainedProgress(),
                  for (final d in drafts)
                    ListTile(
                      key: ValueKey('draft-${d['id']}'),
                      leading: const Icon(Icons.pending_outlined),
                      title: Text(d['name'] as String),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          noteStatus(d),
                          Text(
                            (d['note'] as String?)?.isNotEmpty == true
                                ? d['note']
                                : t('Add a note', '메모 추가'),
                          ),
                          if (widget.documents != null &&
                              RegExp(
                                r'\.(png|jpe?g|heic|webp)$',
                                caseSensitive: false,
                              ).hasMatch(d['name'] as String))
                            TextButton.icon(
                              onPressed: locked
                                  ? null
                                  : () => upload(null, true),
                              icon: const Icon(Icons.email_outlined),
                              label: Text(
                                t('Add the original email', '원본 이메일 추가'),
                              ),
                            ),
                          ProofDateChoice(
                            draft: d,
                            chosen: dates[d['id']],
                            onChanged: locked
                                ? null
                                : (choice) => setState(
                                    () => dates[d['id'] as String] = choice,
                                  ),
                          ),
                        ],
                      ),
                      onTap: locked ? null : () => draftNote(d),
                      trailing: IconButton(
                        tooltip: t('Remove from evidence space', '증거 공간에서 제거'),
                        icon: const Icon(Icons.close),
                        onPressed: locked
                            ? null
                            : () => action(() async {
                                await widget.request(
                                  'DELETE',
                                  '$base/evidence/drafts/${Uri.encodeComponent(d['id'])}',
                                );
                                await refresh();
                              }),
                      ),
                    ),
                ],
                section(t('Suggested for your case', '내 사건에 도움이 될 자료')),
                const Divider(),
                if (loadingSuggestions)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: WorkingStatus(
                      t(
                        'Finding what would help your case…',
                        '사건에 도움이 될 자료를 찾고 있어요…',
                      ),
                    ),
                  )
                else if (suggestionsFailed) ...[
                  Text(
                    t(
                      'We couldn’t suggest anything just now. You can still add what you have.',
                      '지금은 추천하지 못했어요. 갖고 계신 자료는 그대로 추가할 수 있어요.',
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: locked ? null : loadSuggestions,
                      icon: const Icon(Icons.refresh),
                      label: Text(t('Try again', '다시 시도')),
                    ),
                  ),
                ] else if (suggestions.isEmpty)
                  Text(
                    t(
                      'No suggestions for this case yet.',
                      '아직 이 사건에 추천된 자료가 없습니다.',
                    ),
                  ),
                for (final (i, s) in suggestions.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  suggestionCard(s),
                ],
                heldEvidence(),
                section(t('In your case', '내 사건에 있는 자료')),
                for (final d in docs)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: Brand.of(context).line),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(d['name'] as String),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!kr && d['note'] != null)
                            Text(d['note'] as String),
                          TextButton(
                            onPressed: locked ? null : () => editNote(d),
                            child: Text(
                              kr
                                  ? t('Review note', '메모 검토하기')
                                  : d['note'] == null
                                  ? t('Add a note', '메모 추가')
                                  : t('Edit note', '메모 수정'),
                            ),
                          ),
                          TextButton(
                            onPressed: locked ? null : () => removeDocument(d),
                            child: Text(t('Remove', '삭제')),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
      footer: !loaded
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (drafts.isNotEmpty)
                  FilledButton(
                    onPressed: locked ? null : finish,
                    child: Text(t('Upload to my case', '내 사건에 저장')),
                  ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () =>
                            context.go('${_root(widget.caseId)}?tab=overview'),
                  child: Text(
                    t('Skip for now, open my case', '지금은 건너뛰고 내 사건 열기'),
                  ),
                ),
              ],
            ),
    );
  }
}
