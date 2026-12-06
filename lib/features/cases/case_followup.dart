import '../documents/proof_date.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../documents/add_proof_sheet.dart';
import '../documents/documents_repository.dart';
import 'evidence_references.dart';
import 'voice_intake.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';

String _copy(BuildContext context, String en, String ko) =>
    Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
String _root(String id) => '/cases/${Uri.encodeComponent(id)}';
List<Json> _rows(dynamic raw) => (raw as List? ?? const []).cast<Json>();

class _FollowupFrame extends StatelessWidget {
  const _FollowupFrame({
    required this.id,
    required this.title,
    required this.content,
    this.footer,
    this.error,
    this.retry,
  });
  final String id, title;
  final Widget content;
  final Widget? footer;
  final String? error;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) {
    final home = _root(id);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.arrow_back, size: 16),
                    onPressed: () => context.go(home),
                    label: Text(
                      _copy(context, 'Your case', '내 사건'),
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) => context.go(v),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: home,
                        child: Text(_copy(context, 'Case overview', '사건 개요')),
                      ),
                      PopupMenuItem(
                        value: '$home/documents',
                        child: Text(_copy(context, 'Documents', '문서')),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: Row(
                        children: [
                          Text(_copy(context, 'Case details', '사건 정보')),
                          const Icon(Icons.expand_more, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
    );
  }
}

class CaseQuestions extends StatefulWidget {
  const CaseQuestions({
    super.key,
    required this.caseId,
    required this.tenant,
    required this.request,
    required this.openClient,
    this.onReviewConsent,
  });
  final Future<void> Function(BuildContext)? onReviewConsent;
  final String caseId, tenant;
  final CaseRequest request;
  final Future<bool> Function(Uri) openClient;
  @override
  State<CaseQuestions> createState() => _QuestionsState();
}

class _QuestionsState extends State<CaseQuestions> {
  final text = TextEditingController(), scroll = ScrollController();
  Json? state;
  String? dictated;
  bool busy = false;
  String? error;
  String get path => '/client${_root(widget.caseId)}/questions';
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

  void revealQuestion() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await widget.request('POST', path, body: {});
      if (mounted) {
        setState(() => state = response as Json);
        revealQuestion();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.message
              : _copy(
                  context,
                  'Could not load the questions.',
                  '질문을 불러올 수 없습니다.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send(String value, String via) async {
    final id = state?['current']?['id'];
    if (busy || id == null || value.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final skip = via == 'skip';
      final response = await widget.request(
        'POST',
        "$path/${skip ? 'skip' : 'answer'}",
        body: {'questionId': id, 'text': value.trim(), if (!skip) 'via': via},
      );
      if (mounted) {
        text.clear();
        dictated = null;
        setState(() => state = response as Json);
        revealQuestion();
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.statusCode == 409) {
        try {
          final current = await widget.request('GET', path) as Json?;
          if (mounted && current != null) {
            setState(() => state = current);
            if (current['current']?['id'] != id) text.clear();
          }
        } catch (_) {
          /* The screen retains the last known question. */
        }
      }
      if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.message
              : _copy(
                  context,
                  'Could not save your answer. Try again.',
                  '답변을 저장할 수 없습니다. 다시 시도해 주세요.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget prompt(Json turn) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: Brand.of(context).accent,
          child: Icon(
            Icons.info_outline,
            size: 15,
            color: Brand.of(context).onAccent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(turn['question'] as String),
              if ((turn['why'] as String? ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${_copy(context, 'Why we ask', '질문하는 이유')}: ${turn['why']}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final data = state, current = data?['current'] as Json?;
    final done = data?['status'] == 'DONE',
        total = (data?['total'] as int?) ?? 0;
    final completed =
        (data?['answered'] as int? ?? 0) + (data?['skipped'] as int? ?? 0);
    String t(String e, String k) => _copy(context, e, k);
    return _FollowupFrame(
      id: widget.caseId,
      title: t('Questions', '질문'),
      error: error,
      retry: state == null && !busy ? load : null,
      content: data == null
          ? (busy
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LinearProgressIndicator(
                    value: total == 0 ? 1 : (completed / total).clamp(0, 1),
                    backgroundColor: Brand.of(context).line,
                    color: Brand.of(context).accent,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 24,
                    ),
                    children: [
                      for (final h in _rows(data['history'])) ...[
                        prompt(h),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Chip(
                              label: Text(
                                h['answer'] as String? ??
                                    t('I’m not sure.', '잘 모르겠어요.'),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (current != null) ...[
                        prompt(current),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final chip
                                in (current['chips'] as List? ?? const [])
                                    .cast<String>())
                              ActionChip(
                                label: Text(chip),
                                onPressed: busy
                                    ? null
                                    : () => send(chip, 'tap'),
                              ),
                          ],
                        ),
                      ],
                      if (done)
                        Text(
                          t(
                            'That’s everything for now. Next, add any documents you have.',
                            '지금은 여기까지입니다. 다음으로 가지고 있는 문서를 추가하세요.',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
      footer: done
          ? SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => context.go('${_root(widget.caseId)}/evidence'),
                child: Text(t('Add your proof', '증거 추가하기')),
              ),
            )
          : current == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: text,
                  enabled: !busy,
                  maxLines: 3,
                  minLines: 1,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(28)),
                    ),
                    hintText: t('Type your answer', '답변을 입력하세요'),
                    prefixIcon: widget.tenant == 'PH'
                        ? null
                        : IconButton(
                            tooltip: t('Dictate answer', '음성으로 답변'),
                            icon: const Icon(Icons.mic_none),
                            onPressed: busy
                                ? null
                                : () async {
                                    final result =
                                        await showModalBottomSheet<String>(
                                          context: context,
                                          isScrollControlled: true,
                                          useSafeArea: true,
                                          isDismissible: false,
                                          enableDrag: false,
                                          builder: (_) => VoiceIntake(
                                            korean:
                                                widget.tenant == 'KR' &&
                                                Localizations.localeOf(
                                                      context,
                                                    ).languageCode ==
                                                    'ko',
                                            initialText: text.text,
                                            maxLength: 2000,
                                            request: widget.request,
                                            createRecorder:
                                                createMicrophoneRecorder,
                                            onReviewConsent:
                                                widget.onReviewConsent,
                                          ),
                                        );
                                    if (mounted && result != null) {
                                      setState(() {
                                        text.text = result;
                                        dictated = result;
                                      });
                                    }
                                  },
                          ),
                    suffixIcon: IconButton(
                      tooltip: t('Send answer', '답변 보내기'),
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: busy
                          ? null
                          : () => send(
                              text.text,
                              text.text == dictated ? 'voice' : 'typed',
                            ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: busy
                        ? null
                        : () => send(t('I’m not sure.', '잘 모르겠어요.'), 'skip'),
                    child: Text(t('I don’t know, skip', '모르겠어요, 건너뛰기')),
                  ),
                ),
              ],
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
  });
  final DocumentsRepository? documents;
  final VoidCallback? onProofChanged;
  final String caseId, tenant;
  final CaseRequest request;
  final Future<bool> Function(Uri) openClient;
  @override
  State<CaseProof> createState() => _ProofState();
}

class _ProofState extends State<CaseProof> {
  List<Json> docs = [], drafts = [], suggestions = [];
  final dates = <String, ProofDate?>{};
  bool busy = false, loaded = false, finished = false;
  String? error;
  String get base => '/client${_root(widget.caseId)}';
  String t(String e, String k) => _copy(context, e, k);
  @override
  void initState() {
    super.initState();
    load();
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
      if (mounted) {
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
      widget.request('POST', '$base/evidence-suggestions', body: {}),
    ]);
    if (mounted) {
      setState(() {
        docs = _rows(result[0]['documents']);
        drafts = _rows(result[1]);
        suggestions = _rows(result[2]['suggestions']);
        loaded = true;
      });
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

  Future<void> upload([String? suggestionId]) async {
    final documents = widget.documents;
    if (documents == null) {
      await context.push('${_root(widget.caseId)}/documents');
    } else {
      final saved = await showAddProofSheet(
        context,
        documents: documents,
        caseId: widget.caseId,
        tenant: widget.tenant,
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
                suggestedProofDate(seen) == suggestedProofDate(d),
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

  Widget section(String name) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Text(
      name,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final kr = widget.tenant == 'KR';
    if (finished) {
      final missing = suggestions.where((s) => s['state'] != 'ADDED').length;
      return _FollowupFrame(
        id: widget.caseId,
        title: t('All set', '준비가 끝났어요'),
        content: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: Text(t('Your story', '나의 이야기')),
              trailing: const Icon(Icons.check),
            ),
            ListTile(
              title: Text(t('Proof', '증거')),
              trailing: Text('${docs.length + drafts.length}'),
            ),
            if (missing > 0)
              ListTile(
                title: Text(t('Not added', '추가하지 않은 자료')),
                trailing: Text('$missing'),
              ),
            TextButton(
              onPressed: () async {
                setState(() => finished = false);
                await load();
              },
              child: Text(t('Add more proof', '증거 더하기')),
            ),
          ],
        ),
        footer: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => context.go(_root(widget.caseId)),
            child: Text(t('Go to your case', '내 사건으로 이동')),
          ),
        ),
      );
    }

    return _FollowupFrame(
      id: widget.caseId,
      title: t('Add your proof', '증거 추가하기'),
      error: error,
      retry: busy ? null : load,
      content: !loaded
          ? (busy
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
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
                        t(
                          'Only you can see these until you choose a lawyer.',
                          '변호사를 선택하기 전까지는 나만 볼 수 있어요.',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                section(t('Suggested for your case', '내 사건에 도움이 될 자료')),
                const Divider(),
                for (final s in suggestions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s['title'] as String),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s['why'] as String? ?? ''),
                        if (s['state'] == 'OPEN')
                          TextButton(
                            onPressed: busy || widget.documents == null
                                ? null
                                : () => upload(s['id']),
                            child: Text(t('Add suggested proof', '추천 증거 추가')),
                          ),
                        if (s['state'] != 'ADDED' &&
                            !drafts.any((d) => d['suggestionId'] == s['id']))
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => action(() async {
                                    final obj = await widget.request(
                                      'PATCH',
                                      "$base/evidence-suggestions/${Uri.encodeComponent(s['id'] as String)}",
                                      body: {
                                        'dismissed': s['state'] != 'DISMISSED',
                                      },
                                    );
                                    if (mounted) {
                                      setState(
                                        () => suggestions = _rows(
                                          obj['suggestions'],
                                        ),
                                      );
                                    }
                                  }),
                            child: Text(
                              s['state'] == 'DISMISSED'
                                  ? t('Undo', '실행 취소')
                                  : t('I don’t have this', '이 자료가 없어요'),
                            ),
                          ),
                      ],
                    ),
                  ),
                section(t('Add other proof', '다른 증거 추가')),
                OutlinedButton.icon(
                  onPressed: busy ? null : upload,
                  icon: const Icon(Icons.add),
                  label: Text(t('Add proof', '증거 더하기')),
                ),
                if (kr)
                  Card(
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
                  ),
                if (drafts.isNotEmpty) ...[
                  section(t('Pending proof', '보류 중인 증거')),
                  for (final d in drafts)
                    ListTile(
                      leading: const Icon(Icons.pending_outlined),
                      title: Text(d['name'] as String),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d['note'] as String? ?? ''),
                          ProofDateChoice(
                            draft: d,
                            chosen: dates[d['id']],
                            onChanged: busy
                                ? null
                                : (choice) => setState(
                                    () => dates[d['id'] as String] = choice,
                                  ),
                          ),
                        ],
                      ),
                      onTap: busy ? null : () => draftNote(d),
                    ),
                ],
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
                            onPressed: busy ? null : () => editNote(d),
                            child: Text(
                              kr
                                  ? t('Review note', '메모 검토하기')
                                  : d['note'] == null
                                  ? t('Add a note', '메모 추가')
                                  : t('Edit note', '메모 수정'),
                            ),
                          ),
                          TextButton(
                            onPressed: busy ? null : () => removeDocument(d),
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
          : SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : finish,
                child: Text(
                  '${t('Done', '완료')} · ${docs.length + drafts.length}${t(' added', '개 추가됨')}',
                ),
              ),
            ),
    );
  }
}
