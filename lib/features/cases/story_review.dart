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
  });
  final CaseRepository repo;
  final String caseId;
  final bool korean;
  final VoidCallback onOpen;
  @override
  State<StoryReview> createState() => _StoryReviewState();
}

class _StoryReviewState extends State<StoryReview> {
  final correction = TextEditingController();
  Timer? deadline, poll;
  int generation = 0;
  bool ready = false,
      failed = false,
      timedOut = false,
      editing = false,
      saving = false;
  int? documents, events, questions;
  String? summary, error;
  List<String> lines = [], facts = [];
  String get path => '/client/cases/${Uri.encodeComponent(widget.caseId)}';
  String t(String en, String ko) => widget.korean ? ko : en;
  bool current(int run) => mounted && run == generation;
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
    ready = failed = timedOut = false;
    documents = events = questions = null;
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
      if (current(run)) setState(() => failed = true);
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
        setState(() => failed = true);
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
      if (current(run)) setState(() => questions = questionSet['total'] as int);
    } catch (_) {
      if (current(run)) setState(() => failed = true);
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
    final canOpen = complete || failed || timedOut;
    Widget row(String label, bool done, [int? count]) => ListTile(
      leading: Icon(done ? Icons.check_circle_outline : Icons.schedule),
      title: Text(label),
      trailing: count == null ? null : Text('$count'),
    );
    return Scaffold(
      appBar: AppBar(title: Text(t('Your case', '내 사건'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(t('Building your case', '사건 준비 중'), style: display(32)),
            row(t('Reading your story', '이야기 읽기'), ready),
            row(t('Building the timeline', '타임라인 작성'), events != null, events),
            row(
              t('Matching your documents', '문서 확인'),
              documents != null,
              documents,
            ),
            row(
              t('Preparing follow-up questions', '추가 질문 준비'),
              questions != null,
              questions,
            ),
            if (facts.isNotEmpty)
              Wrap(
                spacing: 6,
                children: [for (final fact in facts) Chip(label: Text(fact))],
              ),
            if (ready) ...[
              const SizedBox(height: 12),
              Text(t('What we understood', 'AI가 이해한 내용'), style: display(22)),
              if (summary?.isNotEmpty == true) Text(summary!),
              if (summary?.isNotEmpty != true)
                for (final line in lines) Text(line),
              if (editing) ...[
                TextField(
                  key: const Key('story-correction'),
                  controller: correction,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 1500,
                  decoration: InputDecoration(
                    labelText: t('What should we change?', '어떤 내용을 수정할까요?'),
                  ),
                ),
                if (error != null) Text(error!),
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
              ] else
                TextButton(
                  onPressed: () => setState(() => editing = true),
                  child: Text(t('Correct the story', '이야기 수정')),
                ),
            ],
            if ((failed || timedOut) && !complete)
              Text(
                t(
                  'Your case is saved. You can open it now.',
                  '사건이 저장되었습니다. 지금 열 수 있습니다.',
                ),
              ),
            if (canOpen)
              FilledButton(
                key: const Key('story-open'),
                onPressed: saving ? null : widget.onOpen,
                child: Text(t('Open your case', '내 사건 열기')),
              ),
          ],
        ),
      ),
    );
  }
}
