import 'dart:async';
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import '../documents/documents_repository.dart';
import '../documents/original_preview.dart';
import '../landing/intake_draft.dart';
import '../lawyers/chosen_lawyer.dart';
import 'unsent_text.dart';
import 'case_pages.dart';
import 'case_repository.dart';
import 'client_shell.dart';
import 'conversation_repository.dart';
import 'voice_intake.dart';

class ConversationListPage extends StatefulWidget {
  const ConversationListPage({
    super.key,
    required this.repo,
    this.filipino = false,
  });
  final ConversationRepository repo;
  final bool filipino;
  @override
  State<ConversationListPage> createState() => _ConversationListState();
}

class _ConversationListState extends State<ConversationListPage> {
  int revision = 0;
  String t(String en, String ko, String tl) =>
      widget.filipino ? tl : label(context, en, ko);
  Future<void> open(String path) async {
    await context.push(path);
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(
        onPressed: () =>
            context.canPop() ? context.pop() : context.go('/cases'),
      ),
      title: Text(t('My conversations', '내 대화', 'Mga usapan ko')),
      actions: [
        IconButton(
          tooltip: t('Refresh', '새로고침', 'I-refresh'),
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(() => revision++),
        ),
      ],
    ),
    body: CaseLoad<List<ConversationSummary>>(
      key: ValueKey(revision),
      load: widget.repo.list,
      render: (rows) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => open('/cases/new'),
            icon: const Icon(Icons.add),
            label: Text(
              t('Start a conversation', '대화 시작', 'Magsimula ng usapan'),
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                t(
                  'Your saved conversations will appear here.',
                  '저장된 대화가 여기에 표시됩니다.',
                  'Lilitaw dito ang mga naka-save mong usapan.',
                ),
              ),
            ),
          for (final row in rows)
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: Text(row.title ?? t('Conversation', '대화', 'Usapan')),
              subtitle: Text(
                [
                  if (row.caseId == null)
                    t('Unfiled', '미분류', 'Hindi pa naka-file'),
                  if (row.updatedAt != null) caseDate(context, row.updatedAt!),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  open('/conversations/${Uri.encodeComponent(row.id)}'),
            ),
        ],
      ),
    ),
  );
}

class ConversationPage extends StatefulWidget {
  const ConversationPage({
    super.key,
    required this.repo,
    required this.cases,
    required this.documents,
    required this.tenant,
    this.conversationId,
    this.caseId,
    this.initialDraft = const IntakeDraft(),
    this.onStarted,
    this.onManual,
    this.confirmConsent,
    this.confirmRecording,
    this.reviewConsent,
    this.pickFiles = openFiles,
    this.createVoiceRecorder = createMicrophoneRecorder,
    this.initialLanguage,
    this.onLanguageChanged,
    this.unsent,
  });
  final ConversationRepository repo;
  final CaseRepository cases;
  final DocumentsRepository documents;
  final String tenant;
  final String? conversationId, caseId;
  final String? initialLanguage;
  final ValueChanged<String?>? onLanguageChanged;
  final IntakeDraft initialDraft;
  final ValueChanged<String>? onStarted;
  final ValueChanged<IntakeDraft>? onManual;
  final Future<bool> Function(BuildContext)? confirmConsent, confirmRecording;
  final Future<void> Function(BuildContext)? reviewConsent;
  final Future<List<XFile>> Function() pickFiles;
  final VoiceRecorder Function() createVoiceRecorder;

  /// Where the message box's unsent text waits while this chat isn't open.
  final UnsentText? unsent;
  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage>
    with WidgetsBindingObserver {
  static const uuid = Uuid();
  late final creationId = uuid.v4();

  /// This chat's place in [ConversationPage.unsent]: its conversation, its case, or a new one.
  late final unsentKey = widget.conversationId != null
      ? 'conversation:${widget.conversationId}'
      : widget.caseId != null
      ? 'case:${widget.caseId}'
      : 'new';
  late final input = TextEditingController(
    text: widget.initialDraft.story.isNotEmpty
        ? widget.initialDraft.story
        : widget.unsent?.read(unsentKey) ?? '',
  );
  late final files = [
    for (final f in widget.initialDraft.files) PendingEvidence(f, null),
  ];
  final uploaded = <PendingEvidence, String>{}, attached = <String>{};
  final sentDocuments = <String, ConversationDocument>{};
  final retryTurns =
      <String, ({String text, List<String> documents, String? language})>{};
  final unsavedDrafts = <String, String>{};
  final uploadControl = UploadControl(), scroll = ScrollController();
  Conversation? thread;
  List<ConversationMessage> accountMessages = [];
  Timer? poll;
  late String? language = widget.initialLanguage;
  String? error, lastSubmission, lastTurnId;
  bool busy = false, consentChecked = false, loading = false;
  String t(String en, String ko, String tl) =>
      language == 'tl' ? tl : label(context, en, ko);
  bool get existing => widget.conversationId != null || widget.caseId != null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    input.addListener(keepUnsent);
    if (existing) load();
  }

  /// The box as it stands, kept for when this chat opens again; a sent message clears it.
  void keepUnsent() => widget.unsent?.write(unsentKey, input.text);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        thread != null &&
        !busy &&
        !loading) {
      load();
    }
  }

  @override
  void dispose() {
    poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    uploadControl.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void accept(Conversation value) {
    // The conversation just became a case: it takes the lawyer chosen first.
    final made = value.caseId;
    if (thread != null &&
        thread!.caseId == null &&
        made != null &&
        widget.caseId == null) {
      ChosenLawyerScope.read(context)?.attach(made);
    }
    setState(() {
      thread = value;
      accountMessages = value.accountMessages;
    });
    poll?.cancel();
    if (value.documents.values.any((d) => d.ragStatus == 'PENDING')) {
      poll = Timer(const Duration(seconds: 8), () {
        if (mounted &&
            !busy &&
            !loading &&
            ModalRoute.of(context)?.isCurrent == true) {
          load(quiet: true);
        }
      });
    }
  }

  Future<void> load({bool quiet = false}) async {
    if (loading || busy) return;
    final opening = thread == null;
    final id = thread?.id ?? widget.conversationId;
    setState(() {
      loading = true;
      if (!quiet) error = null;
    });
    try {
      final state = id == null
          ? await widget.repo.create(creationId, caseId: widget.caseId)
          : await widget.repo.load(id, viewCaseId: widget.caseId);
      if (mounted) {
        accept(state);
        if (opening) scrollToLatest();
      }
    } catch (_) {
      if (mounted && !quiet) {
        setState(
          () => error = t(
            'Could not load the conversation.',
            '대화를 불러오지 못했습니다.',
            'Hindi mabuksan ang usapan.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || loading) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.code == 'CONSENT_REQUIRED') {
        consentChecked = false;
        setState(
          () => error = t(
            'Review your consent choices, then send again.',
            '동의 설정을 확인한 뒤 다시 보내 주세요.',
            'Suriin ang pahintulot at ipadala muli.',
          ),
        );
      } else {
        setState(
          () => error = t(
            'Could not complete this action. Try again.',
            '완료하지 못했습니다. 다시 시도해 주세요.',
            'Hindi ito natapos. Subukang muli.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick() => run(() async {
    final chosen = await widget.pickFiles();
    if (mounted) {
      setState(() => files.addAll(chosen.map((f) => PendingEvidence(f, null))));
    }
  });
  Future<void> record() => run(() async {
    if (widget.confirmRecording != null &&
        !await widget.confirmRecording!(context)) {
      return;
    }
    if (!mounted) return;
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => VoiceIntake(
        korean: korean(context),
        initialText: input.text,
        maxLength: 32000,
        request: widget.repo.request,
        createRecorder: widget.createVoiceRecorder,
        onReviewConsent: widget.reviewConsent,
      ),
    );
    if (mounted && result != null) setState(() => input.text = result);
  });
  Future<bool> ensureConsent() async {
    if (consentChecked || widget.confirmConsent == null) return true;
    consentChecked = await widget.confirmConsent!(context);
    return consentChecked && mounted;
  }

  void scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> send() => run(() async {
    final text = input.text.trim();
    if (text.isEmpty && files.isEmpty && attached.isEmpty) return;
    if (files.length + attached.length > 32) {
      setState(
        () => error = t(
          'Choose up to 32 files per message.',
          '메시지 하나에 최대 32개 파일을 첨부할 수 있습니다.',
          'Hanggang 32 file ang maaaring ilakip sa bawat mensahe.',
        ),
      );
      return;
    }
    if (!await ensureConsent() || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final active =
        thread ?? await widget.repo.create(creationId, caseId: widget.caseId);
    if (!mounted) return;
    accept(active);
    for (final item in files) {
      if (uploaded.containsKey(item)) continue;
      final doc = await widget.documents.uploadConversationFile(
        active.id,
        item,
        uploadControl,
      );
      if (!mounted) return;
      uploaded[item] = doc['id'] as String;
      sentDocuments[uploaded[item]!] = ConversationDocument.from({
        ...doc,
        'name': doc['name'] ?? item.file.name,
      });
    }
    final documentIds = {
      ...attached,
      for (final f in files) uploaded[f]!,
    }.toList();
    final signature = jsonEncode([text, documentIds, language]);
    if (signature != lastSubmission) {
      lastSubmission = signature;
      lastTurnId = uuid.v4();
    }
    final replyLanguage =
        language ??
        (widget.tenant == 'PH'
            ? null
            : korean(context)
            ? 'ko'
            : 'en');
    final state = await widget.repo.send(
      active.id,
      lastTurnId!,
      text,
      documentIds,
      viewCaseId: widget.caseId,
      language: replyLanguage,
    );
    if (!mounted) return;
    if ([
      ...state.messages,
      ...state.accountMessages,
    ].any((m) => m.replyNeedsRetry && m.replyToId == lastTurnId)) {
      retryTurns[lastTurnId!] = (
        text: text,
        documents: documentIds,
        language: replyLanguage,
      );
    }
    input.clear();
    files.clear();
    attached.clear();
    uploaded.clear();
    lastSubmission = null;
    accept(state);
    widget.cases.refresh();
    widget.onStarted?.call(state.id);
    if (mounted) scrollToLatest();
  });
  Future<void> file(ConversationMessage message, String destination) =>
      run(() async {
        if (!await ensureConsent() || !mounted) return;
        String? caseId;
        if (destination == 'existing') {
          final choices = await widget.cases.list();
          if (!mounted) return;
          caseId = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (ctx) => ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(t('Choose a case', '사건 선택', 'Pumili ng kaso')),
                ),
                for (final c in choices.where((c) => c.id != thread?.caseId))
                  ListTile(
                    title: Text(c.title),
                    onTap: () => Navigator.pop(ctx, c.id),
                  ),
                if (!choices.any((c) => c.id != thread?.caseId))
                  ListTile(
                    title: Text(
                      t(
                        'No other cases yet.',
                        '다른 사건이 없습니다.',
                        'Wala pang ibang kaso.',
                      ),
                    ),
                  ),
              ],
            ),
          );
          if (!mounted || caseId == null) return;
        }
        final state = await widget.repo.file(
          thread!.id,
          message.id,
          destination,
          caseId: caseId,
          viewCaseId: widget.caseId,
        );
        if (mounted) {
          accept(state);
          widget.cases.refresh();
        }
      });
  Future<void> editDraft(ConversationMessage message) => run(() async {
    final revised = await showDialog<String>(
      context: context,
      builder: (ctx) => _EditDraft(
        draft: unsavedDrafts[message.id] ?? message.draft!,
        title: t('Edit draft', '초안 수정', 'I-edit ang burador'),
        cancel: t('Cancel', '취소', 'Kanselahin'),
        save: t('Save', '저장', 'I-save'),
      ),
    );
    if (!mounted || revised == null) return;
    if (revised == message.draft) {
      unsavedDrafts.remove(message.id);
      return;
    }
    unsavedDrafts[message.id] = revised;
    final private =
        widget.caseId != null && accountMessages.any((m) => m.id == message.id);
    final state = await widget.repo.editDraft(
      thread!.id,
      message.id,
      revised,
      viewCaseId: private ? null : widget.caseId,
    );
    if (mounted) {
      unsavedDrafts.remove(message.id);
      if (private) {
        final updated = state.messages
            .where((m) => m.id == message.id)
            .firstOrNull;
        if (updated != null) {
          setState(() {
            accountMessages = [
              for (final m in accountMessages) m.id == message.id ? updated : m,
            ];
          });
        }
      } else {
        accept(state);
      }
    }
  });

  String status(ConversationDocument doc) => switch (doc.ragStatus) {
    'READY' => t('Ready to use', '분석 완료', 'Handa na'),
    'FAILED' => t('Analysis failed', '분석 실패', 'Hindi nasuri'),
    _ => t('Awaiting analysis', '분석 대기 중', 'Naghihintay ng pagsusuri'),
  };

  Widget retryReply(ConversationMessage reply, bool accountOnly) {
    final turnId = reply.replyToId;
    final original = (accountOnly ? accountMessages : thread!.messages)
        .where((m) => m.user && m.id == turnId)
        .firstOrNull;
    final payload =
        retryTurns[turnId] ??
        (original == null
            ? null
            : (
                text: original.text,
                documents: original.documentIds,
                language: null,
              ));
    if (turnId == null || payload == null) {
      if (widget.caseId == null) return const SizedBox.shrink();
      return TextButton(
        onPressed: busy
            ? null
            : () => context.push(
                '/conversations/${Uri.encodeComponent(thread!.id)}',
              ),
        child: Text(
          t(
            'Open account conversation to retry',
            '계정 대화에서 다시 시도하기',
            'Buksan ang usapan sa account para subukang muli',
          ),
        ),
      );
    }
    return TextButton(
      onPressed: busy
          ? null
          : () => run(() async {
              if (!await ensureConsent() || !mounted) return;
              final updated = await widget.repo.send(
                thread!.id,
                turnId,
                payload.text,
                payload.documents,
                language: payload.language,
                viewCaseId: widget.caseId,
              );
              if (!mounted) return;
              if (![
                ...updated.messages,
                ...updated.accountMessages,
              ].any((m) => m.replyNeedsRetry && m.replyToId == turnId)) {
                retryTurns.remove(turnId);
              }
              accept(updated);
              widget.cases.refresh();
            }),
      child: Text(t('Retry reply', '답변 다시 받기', 'Subukang muli ang sagot')),
    );
  }

  Widget messageCard(ConversationMessage m, {bool accountOnly = false}) {
    final b = Brand.of(context);
    return Padding(
      key: ValueKey(m.id),
      padding: const EdgeInsets.only(bottom: 12),
      child: BrandPanel(
        color: m.user ? b.panel : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              m.user
                  ? t('You', '나', 'Ikaw')
                  : t('Assistant', 'AI 도우미', 'Katulong na AI'),
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: b.muted),
            ),
            if (m.text.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(m.text),
            ],
            for (final id in m.documentIds)
              if ((thread?.documents[id] ??
                      (accountOnly ? sentDocuments[id] : null))
                  case final doc?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(doc.name),
                  subtitle: Text(status(doc)),
                  trailing: doc.caseId == null
                      ? null
                      : const Icon(Icons.open_in_new, size: 18),
                  onTap: doc.caseId == null
                      ? null
                      : () => run(
                          () => showCaseOriginal(
                            context,
                            widget.documents,
                            doc.caseId!,
                            doc.id,
                            doc.name,
                          ),
                        ),
                ),
            if (m.replyNeedsRetry) retryReply(m, accountOnly),
            if (m.draft != null) ...[
              const Divider(),
              SelectableText(m.draft!),
              TextButton.icon(
                onPressed: busy ? null : () => editDraft(m),
                icon: const Icon(Icons.edit_outlined),
                label: Text(t('Edit draft', '초안 수정', 'I-edit ang burador')),
              ),
            ],
            if (m.suggestions.isNotEmpty)
              Wrap(
                spacing: 6,
                children: [
                  for (final suggestion in m.suggestions)
                    ActionChip(
                      label: Text(suggestion),
                      onPressed: busy
                          ? null
                          : () => setState(
                              () => input.value = TextEditingValue(
                                text: suggestion,
                                selection: TextSelection.collapsed(
                                  offset: suggestion.length,
                                ),
                              ),
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget filingChoices(ConversationMessage message) {
    final material = [
      if (message.text.isNotEmpty) message.text,
      for (final id in message.documentIds) ?thread?.documents[id]?.name,
    ].join(' · ');
    return BrandPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t(
              'Where should this material go?',
              '이 자료를 어디에 정리할까요?',
              'Saan dapat ilagay ito?',
            ),
          ),
          if (material.isNotEmpty)
            Text(material, maxLines: 2, overflow: TextOverflow.ellipsis),
          Wrap(
            spacing: 6,
            children: [
              for (final choice in [
                if (thread?.caseId != null)
                  ('current', t('This case', '현재 사건', 'Kasong ito')),
                ('existing', t('Another case', '다른 사건', 'Ibang kaso')),
                ('new', t('New case', '새 사건', 'Bagong kaso')),
                (
                  'unfiled',
                  t('Keep unfiled', '미분류로 보관', 'Huwag munang i-file'),
                ),
              ])
                ActionChip(
                  label: Text(choice.$2),
                  onPressed: busy ? null : () => file(message, choice.$1),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = thread;
    final locked = busy || loading;
    final canSend =
        !locked &&
        (input.text.trim().isNotEmpty ||
            files.isNotEmpty ||
            attached.isNotEmpty);
    final usedDocuments = {
      for (final m in state?.messages ?? <ConversationMessage>[])
        ...m.documentIds,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(state?.title ?? t('Conversation', '대화', 'Usapan')),
        actions: [
          if (state?.caseId case final caseId?)
            IconButton(
              tooltip: t('Graph', '관계도', 'Graph'),
              icon: const Icon(Icons.account_tree_outlined),
              onPressed: () =>
                  context.push('/cases/${Uri.encodeComponent(caseId)}/graph'),
            ),
          if (state != null)
            IconButton(
              tooltip: t('Refresh', '새로고침', 'I-refresh'),
              icon: const Icon(Icons.refresh),
              onPressed: locked ? null : load,
            ),
          if (widget.tenant == 'PH')
            PopupMenuButton<String>(
              icon: const Icon(Icons.translate),
              tooltip: t('Reply language', '답변 언어', 'Wika ng sagot'),
              onSelected: (value) {
                setState(() => language = value == 'auto' ? null : value);
                widget.onLanguageChanged?.call(language);
              },
              itemBuilder: (_) => [
                for (final choice in [
                  ('auto', 'Auto'),
                  ('en', 'English'),
                  ('tl', 'Filipino'),
                ])
                  CheckedPopupMenuItem(
                    value: choice.$1,
                    checked: choice.$1 == (language ?? 'auto'),
                    child: Text(choice.$2),
                  ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                if (locked && ModalRoute.isCurrentOf(context) != false)
                  const LinearProgressIndicator(),
                // A lawyer chosen first goes with the case this conversation makes.
                if (widget.caseId == null && state?.caseId == null)
                  ChosenLawyerBanner(
                    tenant: widget.tenant,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  ),
                // Pinned above the messages, so the case stays one tap away in a long chat.
                if (state?.caseId case final caseId?)
                  CaseFileBar(
                    label: t('Open case file', '사건 파일 열기', 'Buksan ang kaso'),
                    onOpen: () => context.push(
                      '/cases/${Uri.encodeComponent(caseId)}?tab=overview',
                    ),
                  ),
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if ((state == null && !existing) ||
                          (state != null &&
                              state.messages.isEmpty &&
                              accountMessages.isEmpty)) ...[
                        Text(
                          t(
                            'What would you like help with?',
                            '무엇을 도와드릴까요?',
                            'Ano ang maitutulong namin?',
                          ),
                          style: display(29),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          t(
                            'Ask a question, describe something you’re dealing with or planning for, or share a file.',
                            '궁금한 점이나 지금 겪고 있는 일, 앞으로 대비하려는 일을 알려 주세요. 파일만 보내도 됩니다.',
                            'Magtanong, magkuwento tungkol sa kasalukuyan o inaasahang problema, o magbahagi ng file.',
                          ),
                        ),
                        if (widget.onManual != null)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              onPressed: locked
                                  ? null
                                  : () => widget.onManual!(
                                      IntakeDraft(
                                        story: input.text,
                                        files: files
                                            .map((f) => f.file)
                                            .toList(),
                                      ),
                                    ),
                              child: Text(
                                t(
                                  'Prefer a form? Fill it in instead',
                                  '양식이 편하신가요? 양식으로 작성하기',
                                  'Mas gusto mo ba ang form? Sagutan ito',
                                ),
                              ),
                            ),
                          ),
                      ],
                      for (final m
                          in state?.messages ?? <ConversationMessage>[])
                        messageCard(m),
                      if (accountMessages.isNotEmpty) ...[
                        const Divider(),
                        Text(
                          t(
                            'Only in your account conversation',
                            '계정 대화에만 표시됨',
                            'Sa usapan lang ng iyong account',
                          ),
                        ),
                        for (final m in accountMessages)
                          messageCard(m, accountOnly: true),
                        TextButton(
                          onPressed: () => context.push(
                            '/conversations/${Uri.encodeComponent(state!.id)}',
                          ),
                          child: Text(
                            t(
                              'Open account conversation',
                              '계정 대화 열기',
                              'Buksan ang usapan sa account',
                            ),
                          ),
                        ),
                      ],
                      for (final m in [...?state?.messages, ...accountMessages])
                        if (m.filingPending) filingChoices(m),
                      if (state != null)
                        for (final d in state.documents.values.where(
                          (d) =>
                              !usedDocuments.contains(d.id) &&
                              !uploaded.containsValue(d.id),
                        ))
                          FilterChip(
                            label: Text('${d.name} · ${status(d)}'),
                            selected: attached.contains(d.id),
                            onSelected: locked
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      attached.add(d.id);
                                    } else {
                                      attached.remove(d.id);
                                    }
                                  }),
                          ),
                    ],
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(child: Text(error!, semanticsLabel: error)),
                        if (existing && state == null)
                          TextButton(
                            onPressed: locked ? null : load,
                            child: Text(t('Retry', '다시 시도', 'Subukang muli')),
                          ),
                      ],
                    ),
                  ),
                if (!existing || state != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (files.isNotEmpty)
                          SizedBox(
                            height: 48,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                for (final item in files)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      end: 6,
                                    ),
                                    child: InputChip(
                                      label: Text(item.file.name),
                                      onDeleted: locked
                                          ? null
                                          : () => setState(
                                              () => files.remove(item),
                                            ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        TextField(
                          key: const Key('conversation-input'),
                          controller: input,
                          readOnly: busy,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 32000,
                          onChanged: (_) => setState(() {}),
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: t(
                              'Write a message',
                              '메시지 입력',
                              'Sumulat ng mensahe',
                            ),
                            counterText: '',
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              tooltip: t(
                                'Attach files',
                                '파일 첨부',
                                'Maglakip ng file',
                              ),
                              onPressed: locked ? null : pick,
                              icon: const Icon(Icons.attach_file),
                            ),
                            IconButton(
                              tooltip: t('Add by voice', '음성으로 추가', 'Magdikta'),
                              onPressed: locked ? null : record,
                              icon: const Icon(Icons.mic_none),
                            ),
                            const Spacer(),
                            FilledButton.icon(
                              key: const Key('conversation-send'),
                              onPressed: canSend ? send : null,
                              icon: const Icon(Icons.arrow_upward),
                              label: Text(t('Send', '보내기', 'Ipadala')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditDraft extends StatefulWidget {
  const _EditDraft({
    required this.draft,
    required this.title,
    required this.cancel,
    required this.save,
  });
  final String draft, title, cancel, save;
  @override
  State<_EditDraft> createState() => _EditDraftState();
}

class _EditDraftState extends State<_EditDraft> {
  late final input = TextEditingController(text: widget.draft);
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: input,
      autofocus: true,
      minLines: 2,
      maxLines: 9,
      maxLength: 64000,
      decoration: const InputDecoration(counterText: ''),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.cancel),
      ),
      FilledButton(
        onPressed: input.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, input.text),
        child: Text(widget.save),
      ),
    ],
  );
}

/// The bar under the conversation's top bar that opens its case. It stays put while the messages
/// scroll, unlike a button inside the list.
class CaseFileBar extends StatelessWidget {
  const CaseFileBar({super.key, required this.label, required this.onOpen});
  final String label;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: const Key('case-file-bar'),
      color: colors.surfaceContainerLow,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: Semantics(
            button: true,
            child: Row(
              children: [
                Icon(
                  Icons.folder_open_outlined,
                  size: 20,
                  color: colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: colors.primary),
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: colors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
