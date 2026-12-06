import 'dart:async';
import 'package:flutter/material.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';

class StoryReview extends StatefulWidget {
  const StoryReview({
    super.key,
    required this.repo,
    required this.caseId,
    required this.korean,
    required this.onOpen,
    this.onRequestLawyer,
    this.onQuestions,
    this.onEvidence,
  });
  final CaseRepository repo;
  final String caseId;
  final bool korean;
  final VoidCallback onOpen;
  final VoidCallback? onRequestLawyer, onQuestions, onEvidence;
  @override
  State<StoryReview> createState() => _StoryReviewState();
}

class _StoryReviewState extends State<StoryReview> {
  final correction = TextEditingController();
  Timer? deadline, poll;
  int generation = 0;
  bool ready = false,
      documentError = false,
      intakeError = false,
      questionError = false,
      timedOut = false,
      editing = false,
      saving = false;
  int? documents, events, questions;
  int answeredOrSkipped = 0;
  String? summary, error;
  List<String> lines = [], facts = [];
  String get path => '/client/cases/${Uri.encodeComponent(widget.caseId)}';
  String t(String en, String ko) => widget.korean ? ko : en;
  bool current(int run) => mounted && run == generation;
  bool get failed => documentError || intakeError || questionError;
  bool get complete =>
      ready && documents != null && events != null && questions != null;

  @override
  void initState() {
    super.initState();
    begin();
  }

  @override
  void dispose() {
    poll?.cancel();
    deadline?.cancel();
    correction.dispose();
    super.dispose();
  }

  void begin() {
    poll?.cancel();
    deadline?.cancel();
    final run = ++generation;
    ready = documentError = intakeError = questionError = timedOut = false;
    documents = events = questions = null;
    answeredOrSkipped = 0;
    summary = error = null;
    lines = [];
    facts = [];
    deadline = Timer(const Duration(seconds: 45), () {
      if (current(run)) setState(() => timedOut = true);
    });
    unawaited(readFacts(run));
    unawaited(readDocuments(run));
    unawaited(readIntake(run));
  }

  Future<void> readFacts(int run) async {
    try {
      final response = await widget.repo.request(
        'POST',
        '$path/story/facts',
        body: {},
      );
      final values = [
        for (final f in (response['facts'] as List).whereType<Map>())
          if (f['value'] is String) '${f['label']}: ${f['value']}',
      ];
      if (current(run)) setState(() => facts = values);
    } catch (_) {
      /* Facts are optional while the intake runs. */
    }
  }

  Future<void> readDocuments(int run) async {
    try {
      final record = await widget.repo.get(widget.caseId);
      if (current(run)) setState(() => documents = record.documentCount);
    } catch (_) {
      if (current(run)) setState(() => documentError = true);
    }
  }

  Future<void> readIntake(int run) async {
    try {
      final data = await widget.repo.request('GET', '$path/intake');
      if (!current(run)) return;
      if (data['status'] == 'RUNNING') {
        poll = Timer(const Duration(seconds: 2), () => readIntake(run));
        return;
      }
      if (data['status'] != 'READY' && data['status'] != 'STALE') {
        setState(() => intakeError = true);
        return;
      }
      setState(() {
        ready = true;
        summary = data['summary'] as String?;
        lines = [
          for (final line
              in (data['storySoFar'] as List? ?? []).whereType<Map>())
            if (line['text'] is String)
              (line['text'] as String).replaceAll('**', ''),
        ];
        events = (data['timeline'] as List?)?.length;
      });
      final questionSet = await widget.repo.request(
        'POST',
        '$path/questions',
        body: {},
      );
      if (current(run)) {
        setState(() {
          questions = questionSet['total'] as int;
          answeredOrSkipped = questionSet['status'] == 'DONE'
              ? questions!
              : (questionSet['answered'] as int? ?? 0) +
                    (questionSet['skipped'] as int? ?? 0);
        });
      }
    } catch (_) {
      if (current(run)) {
        setState(() {
          if (ready) {
            questionError = true;
          } else {
            intakeError = true;
          }
        });
      }
    }
  }

  Future<void> sendCorrection() async {
    final text = correction.text.trim();
    if (text.isEmpty || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repo.request('POST', '$path/story', body: {'text': text});
      if (!mounted) return;
      correction.clear();
      setState(() {
        editing = false;
        begin();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Could not send this correction. Please try again.',
            '수정 사항을 보내지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = Brand.of(context);
    final text = Theme.of(context).textTheme;
    final progress = failed
        ? t('Some case details could not be loaded.', '일부 사건 정보를 불러오지 못했습니다.')
        : timedOut && !complete
        ? t('The review is taking longer than usual.', '검토가 평소보다 오래 걸리고 있습니다.')
        : !ready
        ? t('We are preparing your case summary.', '사건 요약을 준비하고 있습니다.')
        : null;
    final remaining = ((questions ?? 0) - answeredOrSkipped).clamp(
      0,
      questions ?? 0,
    );
    final ask = widget.onQuestions != null && remaining > 0;
    final proof = ready && !ask && widget.onEvidence != null;
    final open = !ask && !proof;
    Widget detail(IconData icon, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: brand.muted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: text.bodySmall?.copyWith(color: brand.muted),
          ),
        ),
      ],
    );
    Widget link(
      IconData icon,
      String label,
      VoidCallback? action, {
      Key? key,
    }) => ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: saving ? null : action,
    );
    return Scaffold(
      appBar: AppBar(title: Text(t('Your case', '내 사건'))),
      bottomNavigationBar: editing
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: FilledButton(
                key: open ? const Key('story-open') : null,
                onPressed: saving
                    ? null
                    : ask
                    ? widget.onQuestions
                    : proof
                    ? widget.onEvidence
                    : widget.onOpen,
                child: Text(
                  ask
                      ? (answeredOrSkipped > 0
                            ? t('Continue questions', '질문 계속하기')
                            : t('Start questions', '질문 시작'))
                      : proof
                      ? t('Add your proof', '증거 추가하기')
                      : t('Open your case', '내 사건 열기'),
                ),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          children: [
            Text(t('Your story is saved', '이야기가 저장되었습니다'), style: display(30)),
            if (progress != null) ...[
              const SizedBox(height: 8),
              Semantics(liveRegion: true, child: Text(progress)),
              if (failed)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: saving ? null : () => setState(begin),
                    child: Text(t('Check again', '다시 확인')),
                  ),
                ),
            ],
            if (ready) ...[
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(
                  color: brand.panel,
                  border: Border.all(color: brand.line),
                  borderRadius: BorderRadius.circular(16),
                ),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('What we understood', 'AI가 이해한 내용'),
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (summary?.isNotEmpty == true)
                      Text(summary!, style: text.bodyLarge)
                    else
                      for (final line in lines)
                        Text(line, style: text.bodyLarge),
                    if (facts.isNotEmpty)
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final fact in facts) Chip(label: Text(fact)),
                        ],
                      ),
                    if (editing) ...[
                      TextField(
                        key: const Key('story-correction'),
                        controller: correction,
                        minLines: 2,
                        maxLines: 5,
                        maxLength: 1500,
                        decoration: InputDecoration(
                          labelText: t(
                            'What should we change?',
                            '어떤 내용을 수정할까요?',
                          ),
                        ),
                      ),
                      if (error != null) Text(error!),
                      Wrap(
                        children: [
                          OutlinedButton(
                            onPressed: saving ? null : sendCorrection,
                            child: Text(t('Send correction', '수정 사항 보내기')),
                          ),
                          TextButton(
                            onPressed: saving
                                ? null
                                : () => setState(() => editing = false),
                            child: Text(t('Cancel', '취소')),
                          ),
                        ],
                      ),
                    ] else
                      TextButton.icon(
                        onPressed: () => setState(() => editing = true),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: Text(t('Correct the story', '이야기 수정')),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                if (events != null)
                  detail(
                    Icons.event_outlined,
                    events == 0
                        ? t('No timeline events yet', '아직 일정이 없습니다')
                        : t(
                            '$events timeline ${events == 1 ? 'event' : 'events'}',
                            '일정 $events개',
                          ),
                  ),
                if (documents != null)
                  detail(
                    Icons.attach_file,
                    documents == 0
                        ? t('No documents attached', '첨부한 문서가 없습니다')
                        : t(
                            '$documents ${documents == 1 ? 'document' : 'documents'} attached',
                            '첨부 문서 $documents개',
                          ),
                  ),
              ],
            ),
            if (ask) ...[
              const SizedBox(height: 20),
              Text(t('Follow-up questions', '추가 질문'), style: text.titleMedium),
              const SizedBox(height: 4),
              Text(
                t(
                  '$remaining ${remaining == 1 ? 'question' : 'questions'} remaining',
                  '남은 질문 $remaining개',
                ),
                style: text.bodyMedium?.copyWith(color: brand.muted),
              ),
            ],
            const SizedBox(height: 16),
            const Divider(height: 1),
            if (!proof && widget.onEvidence != null)
              link(
                Icons.add_photo_alternate_outlined,
                t('Add your proof', '증거 추가하기'),
                widget.onEvidence,
              ),
            if (!open || editing)
              link(
                Icons.folder_open_outlined,
                t('Open your case', '내 사건 열기'),
                widget.onOpen,
                key: const Key('story-open'),
              ),
            if (widget.onRequestLawyer != null)
              link(
                Icons.person_outline,
                t('Request a lawyer', '변호사 상담 요청'),
                widget.onRequestLawyer,
                key: const Key('story-request-lawyer'),
              ),
          ],
        ),
      ),
    );
  }
}
