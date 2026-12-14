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
    required this.ukRegion,
    required this.onOpen,
    this.onRequestLawyer,
    this.onQuestions,
    this.onEvidence,
  });
  final CaseRepository repo;
  final String caseId;
  final bool korean;
  final bool ukRegion;
  final VoidCallback onOpen;
  final VoidCallback? onRequestLawyer, onEvidence;
  final Future<void> Function()? onQuestions;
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
  List<String> lines = [];
  Json intake = {}, questionState = {};
  ClientCase? record;
  bool awaitingStoryCorrection = false;
  String get path => '/client/cases/${Uri.encodeComponent(widget.caseId)}';
  String t(String en, String ko) => widget.korean ? ko : en;
  bool current(int run) => mounted && run == generation;
  bool get failed => documentError || intakeError || questionError;
  bool get complete =>
      ready && documents != null && events != null && questions != null;
  // A stale narrative can still describe a fact that was just corrected in Questions.
  bool get showNarrative =>
      intake['status'] == 'READY' ||
      (questions != null &&
          (questionState['correctedDetails'] as Map? ?? const {}).isEmpty);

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
    intake = {};
    questionState = {};
    record = null;
    deadline = Timer(const Duration(seconds: 45), () {
      if (current(run)) setState(() => timedOut = true);
    });
    unawaited(readDocuments(run));
    unawaited(readIntake(run));
  }

  Future<void> readDocuments(int run) async {
    try {
      final saved = await widget.repo.get(widget.caseId);
      if (current(run)) {
        setState(() {
          record = saved;
          documents = saved.documentCount;
        });
      }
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
      if (data['status'] != 'READY' &&
          (data['status'] != 'STALE' || awaitingStoryCorrection)) {
        setState(() => intakeError = true);
        return;
      }
      setState(() {
        ready = true;
        awaitingStoryCorrection = false;
        intake = data as Json;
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
        body: {'mode': 'conversation'},
      );
      if (current(run)) {
        setState(() {
          questionState = questionSet as Json;
          questions = questionSet['total'] as int;
          answeredOrSkipped = questionSet['status'] == 'DONE'
              ? questions!
              : (questionSet['answered'] as int? ?? 0) +
                    (questionSet['skipped'] as int? ?? 0);
        });
        widget.repo.refresh();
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

  Future<void> openQuestions() async {
    await widget.onQuestions!();
    if (mounted) setState(begin);
  }

  List<String> reviewFacts() {
    final fields = intake['formFields'] as Map? ?? const {};
    String values(dynamic rows, String key) => (rows as List? ?? const [])
        .whereType<Map>()
        .map((row) => row[key])
        .whereType<String>()
        .where((text) => text.trim().isNotEmpty)
        .join(' · ');
    final town = fields['incidentTown'] as Map?;
    final saved = record;
    final region = widget.ukRegion
        ? (saved?.ukJurisdiction ?? (town?['ukJurisdiction'] as String?))
        : null;
    final compatibleTown =
        !widget.ukRegion ||
        saved?.ukJurisdiction == null ||
        saved?.ukJurisdiction == town?['ukJurisdiction'];
    final savedTown = saved?.location.trim() ?? '';
    final place = widget.ukRegion && saved?.outsideUk == true
        ? saved!.placeLabel(korean: widget.korean)
        : [
            if (savedTown.isNotEmpty)
              savedTown
            else if (compatibleTown && town?['text'] is String)
              town!['text'] as String,
            ?region,
          ].join(', ');
    final details = <String, String>{
      'otherSide': values(fields['opponents'], 'name'),
      'relationship': values(fields['relationship'], 'text'),
      'terms': values(fields['roleAndTerms'], 'text'),
      'reasonGiven': values(fields['reasonGiven'], 'text'),
      'status': values(fields['currentStatus'], 'text'),
      'place': place.isNotEmpty ? place : fields['venue'] as String? ?? '',
      'witnesses': values(fields['witnesses'], 'name'),
      'goal': values(fields['clientGoals'], 'text'),
    };
    final answered = <String, List<String>>{};
    for (final turn
        in (questionState['history'] as List? ?? const []).whereType<Map>()) {
      final value = turn['value'];
      final id = turn['id'];
      if (turn['skipped'] != true &&
          id is String &&
          value is String &&
          value.trim().isNotEmpty) {
        (answered[id.split('.').first] ??= []).add(value.trim());
      }
    }
    for (final entry in answered.entries) {
      details[entry.key] = entry.value.join(' · ');
    }
    final edits = questionState['correctedDetails'] as Map? ?? const {};
    for (final entry in edits.entries) {
      if (entry.key is String && entry.value is String) {
        details[entry.key] = entry.key == 'place' && region != null &&
                entry.value == region && saved?.outsideUk != true && place.isNotEmpty
            ? place
            : entry.value;
      }
    }
    final labels = {
      'otherSide': t('The other side', '상대방'),
      'relationship': t('Relationship', '관계'),
      'terms': t('Role and terms', '역할과 조건'),
      'reasonGiven': t('Reason given', '상대방이 밝힌 이유'),
      'status': t('Where things stand', '현재 상황'),
      'place': t('Where', '장소'),
      'witnesses': t('Witnesses', '목격자'),
      'goal': t('What you want', '원하는 결과'),
    };
    return [
      for (final entry in labels.entries)
        if (details[entry.key]?.isNotEmpty == true)
          '${entry.value}: ${details[entry.key]}',
      if (showNarrative)
        for (final fact
            in (intake['facts'] as List? ?? const []).whereType<Map>())
          if (fact['text'] is String &&
              (fact['text'] as String).trim().isNotEmpty)
            fact['text'] as String,
    ];
  }

  Future<void> sendCorrection() async {
    final text = correction.text.trim();
    if (text.isEmpty || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final messages = questionState['messages'] as List?;
      if (messages == null) {
        await widget.repo.request('POST', '$path/story', body: {'text': text});
      } else {
        await widget.repo.request(
          'POST',
          '$path/questions/conversation',
          body: {
            'after': messages.isEmpty ? null : messages.last['id'],
            'text': text,
          },
        );
      }
      if (!mounted) return;
      correction.clear();
      setState(() {
        editing = false;
        awaitingStoryCorrection = true;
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
    final conversational = questionState['messages'] is List;
    final ask = widget.onQuestions != null && (conversational || remaining > 0);
    final proof = ready && !ask && widget.onEvidence != null;
    final open = !ask && !proof;
    final facts = questions == null ? const <String>[] : reviewFacts();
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
                    ? openQuestions
                    : proof
                    ? widget.onEvidence
                    : widget.onOpen,
                child: Text(
                  ask
                      ? (conversational
                            ? t('Continue conversation', '대화 계속하기')
                            : answeredOrSkipped > 0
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
                    if (showNarrative && summary?.isNotEmpty == true)
                      Text(summary!, style: text.bodyLarge)
                    else if (showNarrative)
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
            if (conversational &&
                (questionState['messages'] as List).isNotEmpty &&
                (questionState['messages'] as List).last['role'] == 'assistant')
              Text((questionState['messages'] as List).last['text'] as String),
            if (ask && !conversational) ...[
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
