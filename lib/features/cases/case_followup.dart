import 'dart:async';
import '../documents/proof_date.dart';
import 'story_attachments.dart';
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

  void showQuestions(Json response) {
    setState(() => state = response);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<Json?> requestQuestions(
    String method,
    String route, {
    Json? body,
  }) async {
    final changed = widget.onCaseChanged;
    final response = await widget.request(method, route, body: body) as Json?;
    // Planning can save a location, and an answer can finish saving after the client goes back.
    if (response != null) changed?.call();
    return response;
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await requestQuestions(
        'POST',
        path,
        body: {'mode': 'conversation'},
      );
      if (mounted) showQuestions(response!);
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
    final messages = state?['messages'] as List?;
    final id = state?['current']?['id'];
    if (busy || (messages == null && id == null) || value.trim().isEmpty) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final skip = via == 'skip';
      final response = await requestQuestions(
        'POST',
        "$path/${messages != null
            ? 'conversation'
            : skip
            ? 'skip'
            : 'answer'}",
        body: messages != null
            ? {
                'after': messages.isEmpty ? null : messages.last['id'],
                'text': value.trim(),
              }
            : {'questionId': id, 'text': value.trim(), if (!skip) 'via': via},
      );
      if (mounted) {
        if (via != 'tap') text.clear();
        dictated = null;
        showQuestions(response!);
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.statusCode == 409) {
        try {
          final current = messages == null
              ? await requestQuestions('GET', path)
              : await requestQuestions(
                  'POST',
                  path,
                  body: {'mode': 'conversation'},
                );
          if (mounted && current != null) {
            showQuestions(current);
            if (messages == null && current['current']?['id'] != id) {
              text.clear();
            }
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

  Widget assistantMessage(String message, {String? why}) => Padding(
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
              Text(message),
              if (why != null && why.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${_copy(context, 'Why we ask', '질문하는 이유')}: $why',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Iterable<Widget> thread(List<Json> history, Json? current) sync* {
    String? clarifying;
    for (final turn in history) {
      if (clarifying == null || turn['id'] != clarifying) {
        yield assistantMessage(
          turn['question'] as String,
          why: turn['why'] as String?,
        );
      }
      yield Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Chip(
            label: Text(
              turn['answer'] as String? ??
                  _copy(context, 'I’m not sure.', '잘 모르겠어요.'),
            ),
          ),
        ),
      );
      final reply = turn['reply'] as String?;
      if (reply != null && reply.isNotEmpty) yield assistantMessage(reply);
      clarifying = turn['clarification'] == true && reply?.isNotEmpty == true
          ? turn['id'] as String?
          : null;
    }
    if (current != null &&
        (clarifying == null || current['id'] != clarifying)) {
      yield assistantMessage(
        current['question'] as String,
        why: current['why'] as String?,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = state, current = data?['current'] as Json?;
    final messages = data?['messages'] as List?;
    final conversational = messages != null;
    final last = messages?.lastOrNull;
    final suggestions =
        (conversational
                ? (last is Map && last['role'] == 'assistant'
                      ? last['suggestions']
                      : null)
                : current?['chips'])
            as List?;
    final done = !conversational && data?['status'] == 'DONE',
        total = (data?['total'] as int?) ?? 0;
    final completed =
        (data?['answered'] as int? ?? 0) + (data?['skipped'] as int? ?? 0);
    String t(String e, String k) => _copy(context, e, k);
    return _FollowupFrame(
      id: widget.caseId,
      title: conversational ? t('Your story', '나의 이야기') : t('Questions', '질문'),
      error: error,
      retry: state == null && !busy ? load : null,
      content: data == null
          ? (busy
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox())
          : Column(
              children: [
                if (!conversational)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LinearProgressIndicator(
                      value: busy
                          ? null
                          : total == 0
                          ? 1
                          : (completed / total).clamp(0, 1),
                      backgroundColor: Brand.of(context).line,
                      color: Brand.of(context).accent,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                if (busy)
                  Semantics(
                    liveRegion: true,
                    child: Text(t('Saving your response…', '답변을 저장하는 중…')),
                  ),
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 24,
                    ),
                    children: [
                      if (conversational)
                        for (final message in _rows(data['messages']))
                          if (message['role'] == 'assistant')
                            assistantMessage(message['text'] as String)
                          else
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(message['text'] as String),
                              ),
                            )
                      else
                        ...thread(_rows(data['history']), current),
                      if (!busy &&
                          suggestions != null &&
                          suggestions.isNotEmpty) ...[
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final chip in suggestions.whereType<String>())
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
          : current == null && !conversational
          ? (busy
                ? null
                : OutlinedButton(
                    onPressed: () =>
                        context.go('${_root(widget.caseId)}/evidence'),
                    child: Text(t('Continue to evidence', '증거 공간으로 계속')),
                  ))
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
                    hintText: conversational
                        ? t('Message', '메시지')
                        : t('Type your answer', '답변을 입력하세요'),
                    prefixIcon: IconButton(
                            tooltip: t('Dictate answer', '음성으로 답변'),
                            icon: const Icon(Icons.mic_none),
                            onPressed: busy
                                ? null
                                : () async {
                                    if (widget.confirmRecording != null &&
                                        (await widget.confirmRecording!(
                                                  context,
                                                ) !=
                                                true ||
                                            !context.mounted)) {
                                      return;
                                    }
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
                                                widget.createVoiceRecorder,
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
                    onPressed: conversational
                        ? () => context.go('${_root(widget.caseId)}/evidence')
                        : busy
                        ? null
                        : () => send(t('I’m not sure.', '잘 모르겠어요.'), 'skip'),
                    child: Text(
                      conversational
                          ? t('Add your proof', '증거 추가하기')
                          : t('I don’t know, skip', '모르겠어요, 건너뛰기'),
                    ),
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
  final dates = <String, ProofDate?>{};
  bool busy = false, loaded = false, finished = false;
  bool suggestionsFailed = false, loadingSuggestions = false;
  int suggestionGeneration = 0;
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
    } catch (_) {
      if (mounted && generation == suggestionGeneration) {
        setState(() => suggestionsFailed = true);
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
  ]) async {
    final documents = widget.documents;
    if (documents == null) {
      await context.push('${_root(widget.caseId)}/documents');
    } else {
      final saved = await showAddProofSheet(
        context,
        documents: documents,
        caseId: widget.caseId,
        tenant: widget.tenant,
        stagingOnly: true,
        addOriginalEmail: addOriginalEmail,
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
              onPressed: () => context.go('/cases'),
              child: Text(t('Go to my home', '내 홈으로 이동')),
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
              child: Text(t('Add more proof', '증거 더하기')),
            ),
          ],
        ),
        footer: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => context.go('${_root(widget.caseId)}?tab=overview'),
            child: Text(t('Open your case', '내 사건 열기')),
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
                          'Adding proof here does not send it to a lawyer.',
                          '여기에 증거를 추가해도 변호사에게 전송되지 않습니다.',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                if (widget.earlyFiles case final early?)
                  StoryAttachmentStatus(
                    attachments: early,
                    korean:
                        Localizations.localeOf(context).languageCode == 'ko',
                    onStage: busy
                        ? null
                        : (item) => action(() async {
                            await early.stage(item);
                            await refresh();
                          }),
                  ),
                section(t('Suggested for your case', '내 사건에 도움이 될 자료')),
                const Divider(),
                if (loadingSuggestions)
                  Text(t('Looking for suggestions…', '추천 자료를 찾고 있습니다…'))
                else if (suggestionsFailed) ...[
                  Text(
                    t(
                      'Suggestions could not be loaded. You can still add your own proof.',
                      '추천 자료를 불러오지 못했습니다. 증거는 직접 추가할 수 있습니다.',
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: busy ? null : loadSuggestions,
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
                  section(t('In your evidence space', '증거 공간에 있는 자료')),
                  for (final d in drafts)
                    ListTile(
                      leading: const Icon(Icons.pending_outlined),
                      title: Text(d['name'] as String),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                              onPressed: busy ? null : () => upload(null, true),
                              icon: const Icon(Icons.email_outlined),
                              label: Text(
                                t('Add the original email', '원본 이메일 추가'),
                              ),
                            ),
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
                      trailing: IconButton(
                        tooltip: t('Remove from evidence space', '증거 공간에서 제거'),
                        icon: const Icon(Icons.close),
                        onPressed: busy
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
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (drafts.isNotEmpty)
                  FilledButton(
                    onPressed: busy ? null : finish,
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
