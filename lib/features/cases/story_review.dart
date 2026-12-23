import '../../design_system/readable_width.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'conversation_repository.dart';
import 'story_flow.dart';
import 'package:uuid/uuid.dart';

/// Where the reading of a story is (the web's StoryReading).
enum StoryReading {
  /// Still being read, and not for long.
  reading,

  /// Still being read, longer than the client should wait: they may carry on.
  slow,

  /// Read: what we understood is there to show.
  understood,

  /// Not read (it failed, or asking kept failing): the client carries on without it.
  unread,
}

/// After the story is sent (/cases/:id/story), as the web's story screen: "Understanding your
/// story…" with the facts picked out of it popping in, then "Here's your story so far", or "We've
/// saved your story" when it couldn't be read. "Something's not right" sends a fix to read again.
class StoryReview extends StatefulWidget {
  const StoryReview({
    super.key,
    required this.repo,
    required this.caseId,
    required this.korean,
    required this.onOpen,
    this.story,
    this.onRequestLawyer,
    this.onQuestions,
    this.onEvidence,
  });
  final CaseRepository repo;
  final String caseId;
  final bool korean;

  /// What the client sent, while it's read. Without it (the screen opened again later), the case's
  /// own notes stand in.
  final String? story;
  final VoidCallback onOpen;
  final VoidCallback? onRequestLawyer, onEvidence;
  final Future<void> Function()? onQuestions;
  @override
  State<StoryReview> createState() => _StoryReviewState();
}

class _StoryReviewState extends State<StoryReview> {
  final fix = TextEditingController();
  Timer? poll, patience, reveal;
  int run = 0, failures = 0;
  Json? intake, questions;
  // Which came first, the reading or the facts: a count of what has arrived, in order.
  int arrivals = 0;
  int? intakeAt, factsAt;

  /// How long the facts have been showing, in ms, counted by their own tick.
  int factsElapsed = -1;
  bool slow = false, lookFailed = false, fixing = false, sendingFix = false;
  bool factsAsked = false, refreshed = false;

  /// Asks for the AI's first reply still under way. While one is and no reply shows yet, the
  /// screen says so: the story lines alone looked like the end of it.
  int replyAsks = 0;
  List<Json> facts = const [];
  late String story = widget.story?.trim() ?? '';
  // The fix being sent, and its turn id: sending the same fix again reuses the id.
  String? lastCorrection, correctionId;
  String? error;
  String get path => '/client/cases/${Uri.encodeComponent(widget.caseId)}';
  String t(String en, String ko) => widget.korean ? ko : en;
  bool live(int at) => mounted && at == run;

  @override
  void initState() {
    super.initState();
    if (story.isEmpty) unawaited(readStory());
    beginReading();
  }

  @override
  void dispose() {
    poll?.cancel();
    patience?.cancel();
    reveal?.cancel();
    fix.dispose();
    super.dispose();
  }

  Future<void> readStory() async {
    try {
      final saved = await widget.repo.get(widget.caseId);
      if (mounted && story.isEmpty) setState(() => story = saved.notes.trim());
    } catch (_) {
      /* The quote is only shown while reading; the screen is fine without it. */
    }
  }

  /// Waits for the reading from now: [first] is the intake already known (a fix's answer), else
  /// it's asked for.
  void beginReading([Json? first]) {
    final at = ++run;
    poll?.cancel();
    patience?.cancel();
    slow = lookFailed = false;
    failures = 0;
    patience = Timer(readingPatience, () {
      if (live(at)) setState(() => slow = true);
    });
    if (first != null) {
      setIntake(first);
      if (first['status'] == 'RUNNING') {
        poll = Timer(readingPoll, () => readIntake(at));
      }
    } else {
      unawaited(readIntake(at));
    }
    unawaited(askFacts());
  }

  Future<void> readIntake(int at) async {
    try {
      final data = await widget.repo.request('GET', '$path/intake') as Json;
      if (!live(at)) return;
      failures = 0;
      setIntake(data);
      if (data['status'] == 'RUNNING') {
        poll = Timer(readingPoll, () => readIntake(at));
      }
    } catch (_) {
      if (!live(at)) return;
      // Tried a few times, as the web's query does, before there's nothing more to wait for here.
      if (++failures <= 3) {
        poll = Timer(Duration(seconds: failures), () => readIntake(at));
      } else {
        setState(() => lookFailed = true);
      }
    }
  }

  void setIntake(Json data) {
    setState(() {
      intake = data;
      intakeAt = ++arrivals;
    });
    if (rawReading == StoryReading.understood) understood();
  }

  /// A story case gets a suggested title and type of issue with its reading, and the AI's first
  /// reply is shown under what we understood.
  void understood() {
    if (!refreshed) {
      refreshed = true;
      widget.repo.refresh();
    }
    unawaited(readReply());
  }

  Future<void> readReply() async {
    setState(() => replyAsks++);
    try {
      final state = await startQuestions(
        widget.repo.request,
        widget.caseId,
        alive: () => mounted,
      );
      if (mounted) setState(() => questions = state);
    } catch (_) {
      /* The reply is extra: the Questions step asks again. */
    } finally {
      if (mounted) setState(() => replyAsks--);
    }
  }

  /// The facts picked out of the story, asked for once while it's read. Never retried: the screen
  /// is fine without them.
  Future<void> askFacts() async {
    if (factsAsked) return;
    factsAsked = true;
    try {
      final data = await widget.repo.request(
        'POST',
        '$path/story/facts',
        body: <String, dynamic>{},
      );
      final list = ((data as Map?)?['facts'] as List? ?? const [])
          .whereType<Map>()
          .map((fact) => fact.cast<String, dynamic>())
          .where((fact) => fact['label'] is String && fact['value'] is String)
          .toList();
      if (!mounted || list.isEmpty) return;
      setState(() {
        facts = list;
        factsAt = ++arrivals;
        factsElapsed = 0;
      });
      final until = factsRevealMs(list.length);
      reveal = Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (!mounted) return timer.cancel();
        setState(() => factsElapsed += 100);
        if (factsElapsed >= until) timer.cancel();
      });
    } catch (_) {
      /* No chips, then. */
    }
  }

  StoryReading get rawReading {
    final status = intake?['status'];
    if (intake == null || status == 'RUNNING') {
      if (lookFailed) return StoryReading.unread;
      return slow ? StoryReading.slow : StoryReading.reading;
    }
    if (status == 'READY' || status == 'STALE') return StoryReading.understood;
    return StoryReading.unread;
  }

  /// Still "reading" while its facts finish popping in. Facts that came after the reading was
  /// already done never take the screen back.
  StoryReading get reading {
    final raw = rawReading;
    final at = factsAt, read = intakeAt;
    if (raw == StoryReading.understood &&
        at != null &&
        read != null &&
        at <= read &&
        factsElapsed < factsRevealMs(facts.length)) {
      return StoryReading.reading;
    }
    return raw;
  }

  Future<void> openQuestions() async {
    await widget.onQuestions!();
    if (mounted && rawReading == StoryReading.understood) {
      unawaited(readReply());
    }
  }

  Future<void> sendFix() async {
    final value = fix.text.trim();
    if (value.isEmpty || sendingFix) return;
    setState(() {
      sendingFix = true;
      error = null;
    });
    try {
      // The fix goes into the case's conversation, as the rest of the intake does.
      final conversations = ConversationRepository(widget.repo.request);
      final thread = await conversations.create(
        const Uuid().v4(),
        caseId: widget.caseId,
      );
      if (lastCorrection != value) {
        lastCorrection = value;
        correctionId = const Uuid().v4();
      }
      await conversations.send(
        thread.id,
        correctionId!,
        value,
        [],
        viewCaseId: widget.caseId,
        language: widget.korean ? 'ko' : null,
      );
      lastCorrection = correctionId = null;
      if (!mounted) return;
      fix.clear();
      setState(() => fixing = false);
      beginReading();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException && e.message.isNotEmpty
              ? e.message
              : t(
                  'We couldn’t send your fix. Try again.',
                  '수정 내용을 보내지 못했습니다. 다시 시도해 주세요.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => sendingFix = false);
    }
  }

  Widget quote(int? lines) {
    final b = Brand.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: b.canvas,
        border: Border.all(color: b.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        story,
        maxLines: lines,
        overflow: lines == null ? null : TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, height: 1.5, color: b.text),
      ),
    );
  }

  Widget factChip(Json fact) {
    final b = Brand.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: factPop),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(
        opacity: v.clamp(0, 1),
        child: Transform.scale(scale: .85 + .15 * v, child: child),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: b.accent.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: fact['label'] as String,
                style: TextStyle(fontWeight: FontWeight.w600, color: b.accent),
              ),
              TextSpan(text: ' ${fact['value']}'),
            ],
          ),
          style: TextStyle(fontSize: 13, height: 1.3, color: b.text),
        ),
      ),
    );
  }

  Widget storyLines(List<Map> lines) {
    final b = Brand.of(context);
    return Semantics(
      label: t('What we understood', '저희가 이해한 내용'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: line['kind'] == 'DEADLINE'
                        ? Icon(
                            Icons.error_outline,
                            size: 18,
                            color: b.danger,
                            semanticLabel: t('Deadline', '기한'),
                          )
                        : Icon(Icons.check, size: 18, color: b.success),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          for (final (part, bold) in storySegments(
                            line['text'] as String,
                          ))
                            TextSpan(
                              text: part,
                              style: bold
                                  ? const TextStyle(fontWeight: FontWeight.w600)
                                  : null,
                            ),
                          if (line['kind'] == 'DEADLINE')
                            TextSpan(
                              text:
                                  ' ${t('We’ll keep that date in front of you.', '이 날짜는 계속 눈에 띄게 보여 드릴게요.')}',
                              style: TextStyle(color: b.muted),
                            ),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 15.5,
                        height: 1.5,
                        color: b.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> body(StoryReading now) {
    final b = Brand.of(context);
    if (fixing) {
      return [
        StoryHeading(
          eyebrow: t('What we understood', '저희가 이해한 내용'),
          title: t('What did we get wrong?', '어떤 부분이 틀렸나요?'),
          subtitle: t(
            'Tell us what to fix. We’ll read your story again with it.',
            '고칠 내용을 알려 주세요. 그 내용을 반영해 이야기를 다시 읽을게요.',
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('story-fix'),
          controller: fix,
          autofocus: true,
          enabled: !sendingFix,
          minLines: 4,
          maxLines: 8,
          maxLength: storyFixMaxLength,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: t('What to fix', '고칠 내용'),
            floatingLabelBehavior: FloatingLabelBehavior.never,
            hintText: t(
              'For example: It was my supervisor, not my manager.',
              '예: 제 상사가 아니라 감독자였어요.',
            ),
          ),
        ),
      ];
    }
    switch (now) {
      case StoryReading.reading || StoryReading.slow:
        final shown = facts.take(factsShown(facts.length, factsElapsed));
        return [
          StoryHeading(
            eyebrow: t('Your story', '나의 이야기'),
            title: t('Understanding your story…', '이야기를 이해하는 중…'),
            subtitle: now == StoryReading.slow
                ? t(
                    'This is taking longer than usual. You can carry on, and it will be on your case when it’s ready.',
                    '평소보다 오래 걸리고 있어요. 계속 진행하셔도 되고, 준비되면 사건에 표시됩니다.',
                  )
                : t('This takes a few seconds.', '몇 초 정도 걸립니다.'),
          ),
          const SizedBox(height: 20),
          if (story.isNotEmpty) quote(6),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: 12),
            Semantics(
              label: t('What we picked out', '파악한 내용'),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final fact in shown) factChip(fact)],
              ),
            ),
          ],
          const SizedBox(height: 20),
          WorkingStatus(
            t('Reading what you told us', '말씀하신 내용을 읽는 중'),
            orb: true,
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.check, size: 16, color: b.success),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t(
                    'Saved to your cases. You can come back to it any time.',
                    '내 사건에 저장했어요. 언제든 다시 돌아올 수 있어요.',
                  ),
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: b.muted,
                  ),
                ),
              ),
            ],
          ),
        ];
      case StoryReading.unread:
        return [
          StoryHeading(
            eyebrow: t('Your story', '나의 이야기'),
            title: t('We’ve saved your story', '이야기를 저장했습니다'),
            subtitle: t(
              'We couldn’t read it just now. You can carry on, and we’ll ask about anything we need.',
              '지금은 내용을 읽지 못했어요. 계속 진행하시면 필요한 건 저희가 여쭤볼게요.',
            ),
          ),
          if (story.isNotEmpty) ...[const SizedBox(height: 20), quote(null)],
        ];
      case StoryReading.understood:
        final lines = (intake?['storySoFar'] as List? ?? const [])
            .whereType<Map>()
            .where((line) => line['text'] is String)
            .toList();
        final summary = intake?['summary'] as String?;
        final messages = questions?['messages'] as List?;
        final last = messages == null || messages.isEmpty
            ? null
            : messages.last as Map;
        final reply = last?['role'] == 'assistant' && last?['text'] is String
            ? last!['text'] as String
            : null;
        return [
          StoryHeading(
            eyebrow: t('What we understood', '저희가 이해한 내용'),
            title: t('Here’s your story so far', '지금까지 말씀하신 내용이에요'),
          ),
          const SizedBox(height: 20),
          if (lines.isNotEmpty)
            storyLines(lines)
          else
            Text(
              summary?.isNotEmpty == true ? summary! : story,
              style: TextStyle(fontSize: 15.5, height: 1.55, color: b.text),
            ),
          if (reply != null) ...[
            const SizedBox(height: 12),
            // The design's reply bubble: who is speaking, then the reply.
            Container(
              key: const Key('story-reply'),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: b.panel,
                border: Border.all(color: b.line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Eyebrow('ilovelawyer'),
                  const SizedBox(height: 4),
                  Text(
                    reply,
                    style: TextStyle(fontSize: 15, height: 1.5, color: b.text),
                  ),
                ],
              ),
            ),
          ] else if (replyAsks > 0) ...[
            const SizedBox(height: 16),
            WorkingStatus(
              key: const Key('story-reply-loading'),
              t('Writing a reply to your story…', '이야기에 대한 답변을 작성하는 중…'),
            ),
          ],
        ];
    }
  }

  List<Widget> actions(StoryReading now) {
    if (fixing) {
      return [
        Row(
          children: [
            TextButton(
              onPressed: sendingFix
                  ? null
                  : () => setState(() {
                      error = null;
                      fixing = false;
                    }),
              child: Text(t('Cancel', '취소')),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: const Key('story-send-fix'),
                onPressed: fix.text.trim().isEmpty || sendingFix
                    ? null
                    : sendFix,
                icon: sendingFix
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const SizedBox.shrink(),
                label: Text(t('Send fix', '수정 보내기')),
              ),
            ),
          ],
        ),
      ];
    }
    final big = const Size.fromHeight(48);
    return [
      if (widget.onQuestions != null)
        FilledButton(
          key: const Key('story-questions'),
          style: FilledButton.styleFrom(minimumSize: big),
          onPressed: openQuestions,
          child: Text(t('Start questions', '질문 시작하기')),
        ),
      if (now == StoryReading.unread && widget.onEvidence != null)
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: big),
          onPressed: widget.onEvidence,
          child: Text(t('Add your proof', '증거 추가하기')),
        ),
      OutlinedButton(
        key: const Key('story-open'),
        style: OutlinedButton.styleFrom(minimumSize: big),
        onPressed: widget.onOpen,
        child: Text(t('Open your case', '내 사건 열기')),
      ),
      if (widget.onRequestLawyer != null)
        OutlinedButton(
          key: const Key('story-request-lawyer'),
          style: OutlinedButton.styleFrom(minimumSize: big),
          onPressed: widget.onRequestLawyer,
          child: Text(t('Request a lawyer', '변호사 상담 요청')),
        ),
      if (now == StoryReading.understood || now == StoryReading.unread)
        TextButton(
          key: const Key('story-something-wrong'),
          onPressed: () => setState(() {
            error = null;
            fixing = true;
          }),
          child: Text(t('Something’s not right', '틀린 부분이 있어요')),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final now = reading;
    final bar = actions(now);
    return Scaffold(
      appBar: AppBar(),
      bottomNavigationBar: SafeArea(
        top: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: b.line)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              12 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, action) in bar.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  action,
                ],
              ],
            ),
          ),
        ),
      ),
      body: ReadableWidth(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            children: [
              ...body(now),
              if (error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(error!, style: TextStyle(color: b.danger)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
