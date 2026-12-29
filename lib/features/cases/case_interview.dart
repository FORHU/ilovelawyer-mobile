import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/app_socket.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'client_shell.dart';
import '../../core/network/api_client.dart';
import 'after_answer.dart';
import 'listening_bar.dart';
import 'voice_intake.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import '../documents/documents_repository.dart';
import 'chat_attachments.dart';
import 'unsent_text.dart';
import 'citation_text.dart';
import '../../design_system/brand_sheet.dart';
import '../voice/live_dictation.dart';

/// What a message is about: the whole case, one document, or a general question.
class InterviewScope {
  const InterviewScope.wholeCase()
    : kind = 'case',
      documentId = null,
      name = null;
  const InterviewScope.general()
    : kind = 'general',
      documentId = null,
      name = null;
  const InterviewScope.document(String this.documentId, String this.name)
    : kind = 'document';
  final String kind;
  final String? documentId, name;
  Map<String, Object> get json => {'kind': kind, 'documentId': ?documentId};
}

class CaseInterview extends StatefulWidget {
  /// The scope chip, for the API's message scope (backend B7). On unless built with
  /// --dart-define=INTERVIEW_SCOPE=false; an API without B7 ignores the scope.
  static bool scopeOffered = const bool.fromEnvironment(
    'INTERVIEW_SCOPE',
    defaultValue: true,
  );

  const CaseInterview({
    super.key,
    required this.id,
    required this.repo,
    required this.tenant,
    this.createRecorder = createMicrophoneRecorder,
    this.onReviewConsent,
    this.placeKnown = false,
    this.documents,
    this.pickFiles = pickChatFiles,
    this.uploadFile,
    this.openLink = openInBrowser,
    this.live,
    this.unsent,
  });
  final String id, tenant;

  /// Where the message box's unsent text waits while this chat isn't open.
  final UnsentText? unsent;

  /// Live dictation, where the site has it; the app's own connector when not given.
  final LiveDictationConnector? live;

  /// Uploads files attached to a message; without it the chat takes text and voice only.
  final DocumentsRepository? documents;
  final Future<List<XFile>> Function(AttachSource source) pickFiles;

  /// Stands in for [documents]' upload (tests).
  final UploadToCase? uploadFile;

  /// Opens a citation's source page.
  final Future<bool> Function(Uri) openLink;

  /// Whether the case already answers the interview's jurisdiction or province question.
  final bool placeKnown;
  final CaseRepository repo;
  final VoiceRecorder Function() createRecorder;

  /// Opens the AI consent screen when transcription is refused for want of it.
  final Future<void> Function(BuildContext)? onReviewConsent;
  @override
  State<CaseInterview> createState() => _CaseInterviewState();
}

enum _Mic { idle, listening, transcribing }

class _CaseInterviewState extends State<CaseInterview>
    with WidgetsBindingObserver {
  /// This chat's place in [CaseInterview.unsent]: its case.
  late final unsentKey = 'case:${widget.id}';
  late final text = TextEditingController(
    text: widget.unsent?.read(unsentKey) ?? '',
  );
  _Mic mic = _Mic.idle;
  late bool placeKnown = widget.placeKnown;
  VoiceRecorder? recorder;

  /// The words coming back while the client talks; null when this recording isn't live.
  LiveDictation? live;
  Timer? clock;
  int seconds = 0;
  List<dynamic> messages = [];
  bool loading = true, waiting = false, sending = false, failed = false;
  Timer? poll;
  StreamSubscription<LiveEvent>? liveEvents;
  AppSocket? liveSocket;

  /// The Stop button's request is in flight; [stoppedId] is the message whose answer it stopped,
  /// so the button stays away until that answer is no longer pending.
  bool stopping = false;
  String? stoppedId;
  ChatAttachments? attachments;

  /// The intake's questions still to cover (the Overview's "Still needed"), and whether they're
  /// showing as chips.
  List<String> gaps = const [];
  bool showGaps = false;

  /// Document ids on sent messages whose names were looked up already.
  final _named = <String>{};
  String get path => '/client/cases/${Uri.encodeComponent(widget.id)}/messages';

  /// The box as it stands, kept for when this chat opens again; a sent message clears it.
  void keepUnsent() => widget.unsent?.write(unsentKey, text.text);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    text.addListener(keepUnsent);
    final documents = widget.documents;
    final upload =
        widget.uploadFile ??
        (documents == null
            ? null
            : (
                PendingEvidence item,
                UploadControl control,
                void Function(int, int) progress,
              ) => documents.upload(
                widget.id,
                item,
                control,
                progress: progress,
                confirming: () {},
              ));
    if (upload != null && widget.tenant != 'PH') {
      attachments = ChatAttachments(
        caseId: widget.id,
        request: widget.repo.request,
        upload: upload,
      )..addListener(_attachmentsChanged);
    }
    load();
  }

  void _attachmentsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(CaseInterview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.placeKnown != widget.placeKnown ||
        oldWidget.id != widget.id) {
      placeKnown = widget.placeKnown;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final socket = LiveUpdates.maybeOf(context);
    if (identical(socket, liveSocket)) return;
    liveEvents?.cancel();
    liveSocket = socket;
    liveEvents = socket?.events.listen((event) {
      const answers = {
        'chat:done',
        'chat:error',
        'chat:cancelled',
        'chat:voice-transcribed',
      };
      if (answers.contains(event.name) && event.data['caseId'] == widget.id) {
        unawaited(load());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app mid-recording drops it rather than sending half a thought.
    if (state == AppLifecycleState.paused && mic == _Mic.listening) {
      unawaited(dropRecording());
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    poll?.cancel();
    liveEvents?.cancel();
    clock?.cancel();
    final r = recorder;
    if (r != null) unawaited(r.dispose());
    live?.dispose();
    attachments?.dispose();
    text.dispose();
    super.dispose();
  }

  void notice(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> load() async {
    poll?.cancel();
    try {
      final result = await widget.repo.request('GET', path) as Json;
      if (!mounted) return;
      setState(() {
        messages = result['messages'] as List;
        waiting = result['replying'] == true;
        loading = false;
        failed = false;
      });
      // With live events the answer arrives as an event; the poll is only a fallback.
      if (waiting) {
        poll = Timer(
          Duration(seconds: liveSocket?.connected == true ? 20 : 4),
          load,
        );
      }
      nameSentFiles();
      if (!waiting) unawaited(loadGaps());
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  /// What's still to cover, from the intake. Held back while the case's questions are under way,
  /// so only one count shows (as on the web).
  Future<void> loadGaps() async {
    if (widget.tenant != 'UK' && widget.tenant != 'KR') return;
    final base = '/client/cases/${Uri.encodeComponent(widget.id)}';
    try {
      final results = await Future.wait([
        widget.repo.request('GET', '$base/intake'),
        widget.repo
            .request('GET', '$base/questions')
            .then<Object?>((v) => v, onError: (_) => null),
      ]);
      final intake = results[0];
      final questions = results[1];
      final underway = questions is Map && questions['status'] == 'OPEN';
      final missing = intake is Map && intake['missing'] is List
          ? [
              for (final g in (intake['missing'] as List).whereType<Map>())
                if (g['question'] is String &&
                    (g['question'] as String).trim().isNotEmpty)
                  (g['question'] as String).trim(),
            ]
          : const <String>[];
      if (mounted) setState(() => gaps = underway ? const [] : missing);
    } catch (_) {
      // Nothing to suggest.
    }
  }

  Widget stillToCover(BuildContext context) {
    final b = Brand.of(context);
    final n = gaps.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          ActionChip(
            key: const Key('chat-gaps'),
            backgroundColor: b.panel,
            side: BorderSide(color: b.line),
            shape: const StadiumBorder(),
            label: Text(
              n == 1
                  ? label(
                      context,
                      '1 thing still to cover. See the Overview tab, or tap to ask here',
                      '아직 다룰 내용이 1개 있어요. 개요 탭을 보거나, 눌러서 여기서 물어보세요',
                    )
                  : label(
                      context,
                      '$n things still to cover. See the Overview tab, or tap to ask here',
                      '아직 다룰 내용이 $n개 있어요. 개요 탭을 보거나, 눌러서 여기서 물어보세요',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: b.muted),
            ),
            onPressed: () => setState(() => showGaps = !showGaps),
          ),
          if (showGaps)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                container: true,
                label: label(context, 'Still to cover', '아직 다룰 내용'),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, question) in gaps.indexed)
                      ActionChip(
                        key: ValueKey('chat-gap-$i'),
                        label: Text(question),
                        backgroundColor: b.canvas,
                        side: BorderSide(color: b.line),
                        shape: const StadiumBorder(),
                        onPressed: sending || waiting
                            ? null
                            : () {
                                setState(() => showGaps = false);
                                send(question);
                              },
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Looks up the names of files on sent messages, once each.
  void nameSentFiles() {
    final a = attachments;
    if (a == null) return;
    final unknown = {
      for (final m in messages.whereType<Map>())
        for (final id in (m['documentIds'] as List? ?? const []))
          if (id is String && !a.names.containsKey(id) && !_named.contains(id))
            id,
    };
    if (unknown.isEmpty) return;
    _named.addAll(unknown);
    unawaited(a.refresh());
  }

  Future<void> send([String? typed]) async {
    final value = (typed ?? text.text).trim();
    final files = attachments?.sendable ?? const <ChatAttachment>[];
    if ((value.isEmpty && files.isEmpty) || sending || waiting) return;
    if (attachments?.busy ?? false) return;
    setState(() => sending = true);
    try {
      await widget.repo.request(
        'POST',
        path,
        body: {
          // Files alone still need words for the AI: their names, never the client's voice.
          'text': value.isEmpty ? attachedOnlyText(files) : value,
          if (files.isNotEmpty) 'documentIds': [for (final f in files) f.id],
          if (CaseInterview.scopeOffered) 'scope': scope.json,
        },
      );
      if (!mounted) return;
      if (typed == null) text.clear();
      attachments?.sent();
      await load();
    } on ApiException catch (e) {
      if (mounted && e.code == 'DOCUMENTS_NOT_READY') {
        notice(
          label(
            context,
            'A file is still being read. Try again in a moment.',
            '아직 파일을 읽는 중입니다. 잠시 후 다시 시도하세요.',
          ),
        );
        unawaited(attachments?.refresh());
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              label(
                context,
                'Message could not be confirmed. Check the conversation before retrying.',
                '전송 여부를 확인할 수 없습니다. 다시 보내기 전에 대화를 확인하세요.',
              ),
            ),
          ),
        );
      }
      await load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              label(
                context,
                'Message could not be confirmed. Check the conversation before retrying.',
                '전송 여부를 확인할 수 없습니다. 다시 보내기 전에 대화를 확인하세요.',
              ),
            ),
          ),
        );
      }
      await load();
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  /// The mic: records in the message box (up to 3 minutes). Stop sends what was said.
  Future<void> record() async {
    if (mic != _Mic.idle || sending || waiting) return;
    final r = widget.createRecorder();
    try {
      if (!await r.hasPermission()) {
        unawaited(r.dispose());
        if (!mounted) return;
        notice(
          label(
            context,
            'Allow microphone access in your device settings, or type your answer.',
            '기기 설정에서 마이크 사용을 허용하거나 직접 입력해 주세요.',
          ),
        );
        return;
      }
      await r.start();
    } catch (_) {
      unawaited(r.dispose());
      if (!mounted) return;
      notice(
        label(
          context,
          'Could not start the microphone. Try again or type your answer.',
          '마이크를 켤 수 없습니다. 다시 시도하거나 직접 입력해 주세요.',
        ),
      );
      return;
    }
    if (!mounted) {
      unawaited(r.dispose());
      return;
    }
    // Streams the recording as it's made, so the words show while the client talks.
    final connector = widget.live ?? liveDictation;
    final session = r is LivePcm
        ? connector?.create(korean: korean(context))
        : null;
    if (session != null) {
      unawaited(
        session.start((r as LivePcm).pcm).then((ok) {
          // It couldn't open: the recording is transcribed when it stops, as before.
          if (!ok && mounted && identical(live, session)) setState(() {});
        }),
      );
    }
    setState(() {
      recorder = r;
      live = session;
      seconds = 0;
      mic = _Mic.listening;
    });
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      seconds++;
      if (seconds >= 180) unawaited(stopAndSend());
    });
  }

  Future<void> dropRecording() async {
    clock?.cancel();
    live?.dispose();
    live = null;
    final r = recorder;
    recorder = null;
    if (mounted) setState(() => mic = _Mic.idle);
    if (r != null) {
      try {
        await r.stop();
      } catch (_) {}
      await r.dispose();
    }
  }

  /// Stops recording, turns it into words and sends them as the answer.
  Future<void> stopAndSend() async {
    final r = recorder;
    if (mic != _Mic.listening || r == null) return;
    clock?.cancel();
    setState(() => mic = _Mic.transcribing);
    String spoken;
    try {
      final clip = await r.stop();
      final session = live;
      live = null;
      final heard = await session?.stop();
      session?.dispose();
      if (heard != null && heard.isNotEmpty) {
        spoken = heard;
      } else {
        // Not live, or live input failed or heard nothing: the recording goes the usual way.
        if (clip.isEmpty) {
          throw const _NoWords();
        }
        spoken = await dictate(
          widget.repo.request,
          clip,
          seconds: seconds,
          alive: () => mounted,
        );
      }
      if (spoken.isEmpty) throw const _NoWords();
    } catch (e) {
      if (!mounted) return;
      if (e is _NoWords) {
        notice(
          label(
            context,
            'No words were recognized. Try again or type your answer.',
            '말소리를 인식하지 못했습니다. 다시 시도하거나 직접 입력해 주세요.',
          ),
        );
      } else if (e is ApiException && e.code == 'CONSENT_REQUIRED') {
        final review = widget.onReviewConsent;
        notice(
          label(
            context,
            'Voice answers need your consent to transcription.',
            '음성으로 답하려면 음성 변환에 동의해야 합니다.',
          ),
          action: review == null
              ? null
              : SnackBarAction(
                  label: label(context, 'Review', '확인'),
                  onPressed: () => review(context),
                ),
        );
      } else {
        notice(
          label(
            context,
            'Transcription is unavailable. Try again or type your answer.',
            '지금은 음성을 글로 바꿀 수 없습니다. 다시 시도하거나 직접 입력해 주세요.',
          ),
        );
      }
      return;
    } finally {
      recorder = null;
      unawaited(r.dispose());
      if (mounted) setState(() => mic = _Mic.idle);
    }
    await send(spoken);
  }

  /// The client's last message whose answer is still being written (as on the web).
  String? get pendingId {
    for (final m in messages.reversed.whereType<Map>()) {
      if (m['role'] == 'user' && m['replyStatus'] == 'PENDING') {
        return m['id'] as String?;
      }
    }
    return null;
  }

  bool get canStop =>
      waiting && !stopping && pendingId != null && pendingId != stoppedId;

  /// The Stop button: the API keeps what was written so far.
  Future<void> stopAnswer() async {
    final id = pendingId;
    if (id == null || stopping) return;
    setState(() => stopping = true);
    try {
      final res = await widget.repo.cancelMessage(widget.id, id);
      if (!mounted) return;
      setState(() => stoppedId = id);
      final status = res['replyStatus'];
      if (status == 'DONE') {
        notice(
          label(context, 'That answer had already finished.', '이미 끝난 답변입니다.'),
        );
      } else if (status == 'FAILED') {
        notice(
          label(context, 'That answer had already failed.', '이미 실패한 답변입니다.'),
        );
      }
      await load();
    } catch (_) {
      if (mounted) {
        notice(
          label(
            context,
            'Couldn\'t stop it. Try again.',
            '멈추지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => stopping = false);
    }
  }

  /// A message whose answer never came: removes it and
  /// sends its words again. A voice message has no words to resend, so it is only removed.
  Future<void> retry(Map message) async {
    if (sending || waiting) return;
    setState(() => sending = true);
    try {
      await widget.repo.request(
        'DELETE',
        '$path/${Uri.encodeComponent(message['id'] as String)}',
      );
    } catch (_) {
      if (mounted) {
        setState(() => sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              label(
                context,
                'Couldn\'t retry. Check your connection and try again.',
                '다시 시도하지 못했습니다. 연결을 확인하고 다시 시도하세요.',
              ),
            ),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => sending = false);
    final words = (message['text'] as String? ?? '').trim();
    if (message['audioUrl'] == null && words.isNotEmpty) {
      await send(words);
    } else {
      await load();
    }
  }

  /// Copy and Delete under a message, as the design has them. Delete takes the turn with it: the
  /// message and its answer, as the API removes them together.
  Widget tools(BuildContext context, Map message, {required bool mine}) {
    final b = Brand.of(context);
    final id = message['id'] as String;
    final words = (message['text'] as String? ?? '').trim();
    final style = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      foregroundColor: b.muted,
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(start: mine ? 0 : 38, top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (words.isNotEmpty)
            IconButton(
              key: ValueKey('msg-copy-$id'),
              tooltip: label(context, 'Copy', '복사'),
              style: style,
              iconSize: 16,
              icon: const Icon(Icons.copy_outlined),
              onPressed: () async {
                final plain = [
                  for (final s in citationSegments(words))
                    switch (s) {
                      TextSegment(:final text) => text,
                      LinkSegment(:final label) => label,
                    },
                ].join();
                await Clipboard.setData(ClipboardData(text: plain));
                if (context.mounted) {
                  notice(label(context, 'Copied', '복사했습니다'));
                }
              },
            ),
          IconButton(
            key: ValueKey('msg-delete-$id'),
            tooltip: label(context, 'Delete', '삭제'),
            style: style,
            iconSize: 16,
            icon: const Icon(Icons.delete_outline),
            onPressed: sending || waiting ? null : () => remove(message),
          ),
        ],
      ),
    );
  }

  Future<void> remove(Map message) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(label(context, 'Delete this message?', '이 메시지를 삭제할까요?')),
        content: Text(
          label(
            context,
            'The message and its answer are removed from your interview. This can’t be undone.',
            '메시지와 그 답변이 인터뷰에서 삭제됩니다. 되돌릴 수 없습니다.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(label(context, 'Cancel', '취소')),
          ),
          FilledButton(
            key: const ValueKey('msg-delete-confirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(label(context, 'Delete', '삭제')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await widget.repo.request(
        'DELETE',
        '$path/${Uri.encodeComponent(message['id'] as String)}',
      );
      if (mounted) await load();
    } on ApiException catch (e) {
      if (mounted) {
        notice(
          e.code == 'TURN_IN_PROGRESS'
              ? label(
                  context,
                  'An answer is still being written. Stop it first, then delete.',
                  '답변을 작성하는 중입니다. 먼저 멈춘 뒤 삭제하세요.',
                )
              : label(
                  context,
                  'Couldn’t delete it. Try again.',
                  '삭제하지 못했습니다. 다시 시도하세요.',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        notice(
          label(
            context,
            'Couldn’t delete it. Try again.',
            '삭제하지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    }
  }

  InterviewScope scope = const InterviewScope.wholeCase();

  /// The chat follows its newest message: a new message, or the answer starting, scrolls to it.
  final scroll = ScrollController();
  (int, bool)? followed;
  void follow() {
    final now = (messages.length, waiting);
    if (now == followed) return;
    followed = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  String scopeLabel(BuildContext context) => switch (scope.kind) {
    'document' => label(context, 'About ${scope.name}', '${scope.name}에 대해'),
    'general' => label(context, 'A general question', '일반적인 질문'),
    _ => label(context, 'Your whole case', '사건 전체'),
  };

  /// The chip above the box: what the next message is about.
  Widget scopeChip(BuildContext context) {
    final b = Brand.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: ActionChip(
          key: const Key('chat-scope'),
          avatar: Icon(Icons.adjust, size: 16, color: b.accent),
          label: Text('${scopeLabel(context)} ▾'),
          labelStyle: TextStyle(fontSize: 13, color: b.text),
          backgroundColor: b.panel,
          side: BorderSide(color: b.line),
          shape: const StadiumBorder(),
          onPressed: sending || waiting ? null : () => chooseScope(context),
        ),
      ),
    );
  }

  Future<void> chooseScope(BuildContext context) async {
    final docs = widget.documents;
    final library = docs
        ?.load(widget.id)
        .catchError((_) => CaseLibrary([], []));
    final chosen = await showBrandSheet<InterviewScope>(
      context,
      page: SheetPage(
        title: label(context, 'What is this about?', '무엇에 대한 질문인가요?'),
        body: (sheet) {
          final b = Brand.of(sheet);
          Widget row(
            Key key,
            IconData icon,
            String title,
            String hint,
            InterviewScope value,
          ) => ListTile(
            key: key,
            leading: Icon(icon, color: b.accent),
            title: Text(title),
            subtitle: Text(hint),
            selected:
                scope.kind == value.kind &&
                scope.documentId == value.documentId,
            onTap: () => Navigator.pop(sheet, value),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(
                const ValueKey('scope-case'),
                Icons.folder_open_outlined,
                label(sheet, 'Your whole case', '사건 전체'),
                label(
                  sheet,
                  'The assistant uses everything in the case.',
                  '사건의 모든 내용을 바탕으로 답합니다.',
                ),
                const InterviewScope.wholeCase(),
              ),
              row(
                const ValueKey('scope-general'),
                Icons.help_outline,
                label(sheet, 'A general question', '일반적인 질문'),
                label(sheet, 'Not about your case.', '사건과 관계없는 질문입니다.'),
                const InterviewScope.general(),
              ),
              if (library != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    label(sheet, 'One document', '서류 하나'),
                    style: eyebrowStyle(sheet),
                  ),
                ),
                FutureBuilder<CaseLibrary>(
                  future: library,
                  builder: (context, snap) {
                    final files = snap.data?.files ?? const <EvidenceFile>[];
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: LinearProgressIndicator(),
                      );
                    }
                    if (files.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          label(
                            context,
                            'No documents in this case yet.',
                            '아직 사건에 서류가 없습니다.',
                          ),
                          style: TextStyle(color: b.muted),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (final f in files)
                          row(
                            ValueKey('scope-document-${f.id}'),
                            Icons.description_outlined,
                            f.name,
                            label(
                              context,
                              'Ask about this document only.',
                              '이 서류에 대해서만 묻습니다.',
                            ),
                            InterviewScope.document(f.id, f.name),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
    if (chosen != null && mounted) setState(() => scope = chosen);
  }

  Widget bubble(BuildContext context, Map message) {
    final b = Brand.of(context);
    final mine = message['role'] == 'user';
    final body = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * (mine ? .78 : .74),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: mine ? b.inverse : b.panel,
        border: mine ? null : Border.all(color: b.line),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 6),
          bottomRight: Radius.circular(mine ? 6 : 18),
        ),
      ),
      child: mine
          ? SelectableText(
              message['text'] as String? ?? '',
              style: TextStyle(fontSize: 15, height: 1.45, color: b.onInverse),
            )
          : CitationText(
              message['text'] as String? ?? '',
              open: widget.openLink,
              chipsBelow: true,
              style: TextStyle(fontSize: 15, height: 1.45, color: b.text),
            ),
    );
    final failed = mine && message['replyStatus'] == 'FAILED';
    final voice = message['audioUrl'] != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[const _Monogram(), const SizedBox(width: 10)],
              Flexible(child: body),
            ],
          ),
          if (mine && (message['documentIds'] as List? ?? const []).isNotEmpty)
            SentFiles(
              ids: [...(message['documentIds'] as List).whereType<String>()],
              names: attachments?.names ?? const {},
            ),
          if (failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 16, color: b.danger),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label(context, 'No answer came back.', '답변을 받지 못했습니다.'),
                        style: TextStyle(fontSize: 12.5, color: b.muted),
                      ),
                    ),
                    TextButton(
                      onPressed: sending || waiting
                          ? null
                          : () => retry(message),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text(
                        voice
                            ? label(context, 'Remove', '삭제')
                            : label(context, 'Try again', '다시 시도'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!failed && message['id'] is String)
            tools(context, message, mine: mine),
        ],
      ),
    );
  }

  /// Ways to start, as on the web chat (use-consultation.ts PROMPTS): above the message box while
  /// the chat is empty, in a row that scrolls sideways. A tap sends the prompt as it is.
  Widget starters(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      container: true,
      label: label(context, 'Ways to start', '시작하는 방법'),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (en, ko) in const [
                ('Tell you what happened', '어떤 일이 있었는지 설명할게요'),
                ('Add a date or event', '날짜나 사건 추가'),
                ('Add someone involved', '관련된 사람 추가'),
                ('I have a question for a lawyer', '변호사에게 물어볼 게 있어요'),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    label: Text(label(context, en, ko)),
                    labelStyle: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: b.text,
                    ),
                    backgroundColor: b.panel,
                    side: BorderSide(color: b.line),
                    shape: const StadiumBorder(),
                    onPressed: sending
                        ? null
                        : () => send(label(context, en, ko)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Saves a picked place on the case, then sends it as the answer. False when the save failed.
  Future<bool> pickPlace(String place) async {
    try {
      await widget.repo.request(
        'PATCH',
        '/client/cases/${Uri.encodeComponent(widget.id)}',
        body: placeFields(widget.tenant, place),
      );
    } catch (_) {
      return false;
    }
    if (!mounted) return true;
    setState(() => placeKnown = true);
    await send(place);
    return true;
  }

  /// Under the AI's latest answer: the place picker when it asked where the case is, else the
  /// lawyer offer (on sites whose lawyers take requests), then its suggested replies.
  List<Widget> suggestions(BuildContext context) {
    final last = messages.whereType<Map>().lastOrNull;
    if (last == null || last['role'] != 'ai') return const [];
    final options = ((last['suggestions'] as List?) ?? const [])
        .whereType<String>()
        .where((o) => o.trim().isNotEmpty)
        .toList();
    final places = placeQuestion(widget.tenant, options);
    if (places != null && !placeKnown) {
      // The picker covers this question; its plain chips would only send the words, unsaved.
      return [
        PlacePicker(tenant: widget.tenant, options: places, onPick: pickPlace),
      ];
    }
    final offer = widget.tenant == 'UK' || widget.tenant == 'KR'
        ? LawyerOffer(
            key: ValueKey(last['id']),
            caseId: widget.id,
            tenant: widget.tenant,
            request: widget.repo.request,
          )
        : null;
    if (options.isEmpty || places != null) return [?offer];
    final b = Brand.of(context);
    return [
      ?offer,
      Padding(
        padding: const EdgeInsets.only(left: 38, bottom: 14),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              ActionChip(
                label: Text(option),
                side: BorderSide(color: b.accent.withValues(alpha: .55)),
                onPressed: () => send(option),
              ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failed) {
      return Center(
        child: TextButton(
          onPressed: load,
          child: Text(label(context, 'Retry conversation', '대화 다시 불러오기')),
        ),
      );
    }
    final b = Brand.of(context);
    follow();
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
            children: [
              if (gaps.isNotEmpty && !waiting && !sending)
                stillToCover(context),
              bubble(context, {
                'role': 'ai',
                'text': label(
                  context,
                  'What would you like help with? You can tell me what happened or what you want to prepare for.',
                  '어떤 도움이 필요하신가요? 있었던 일이나 미리 준비하고 싶은 내용을 말씀해 주세요.',
                ),
              }),
              for (final message in messages.whereType<Map>())
                bubble(context, message),
              if (!waiting && !sending) ...suggestions(context),
              if (waiting)
                Semantics(
                  liveRegion: true,
                  label: label(context, 'ilovelawyer is writing', '답변 작성 중'),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 38, top: 2),
                    child: _TypingDots(),
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (messages.isEmpty && !waiting && mic == _Mic.idle)
                  starters(context),
                if (attachments case final a? when !a.isEmpty)
                  AttachmentChips(attachments: a),
                if (mic == _Mic.listening && (live?.failed == false))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: LiveTranscriptBox(
                      transcript: live!.transcript,
                      korean: korean(context),
                      maxLines: 4,
                    ),
                  ),
                if (CaseInterview.scopeOffered && mic == _Mic.idle)
                  scopeChip(context),
                if (mic != _Mic.idle && recorder != null)
                  ListeningBar(
                    levels: recorder!.inputLevels,
                    transcribing: mic == _Mic.transcribing,
                    onStop: stopAndSend,
                  )
                else
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 4, 5, 4),
                    decoration: BoxDecoration(
                      color: b.panel,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: b.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('chat-input'),
                            controller: text,
                            enabled: !sending && !waiting,
                            minLines: 1,
                            maxLines: 4,
                            style: TextStyle(fontSize: 15, color: b.text),
                            decoration: InputDecoration(
                              hintText: label(
                                context,
                                'Write a message',
                                '메시지 입력',
                              ),
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        if (attachments case final a?) ...[
                          IconButton(
                            key: const Key('chat-attach'),
                            onPressed: sending || waiting
                                ? null
                                : () => showAttachSheet(
                                    context,
                                    attachments: a,
                                    pickFiles: widget.pickFiles,
                                  ),
                            tooltip: label(context, 'Attach files', '파일 첨부'),
                            style: IconButton.styleFrom(
                              foregroundColor: b.text,
                              minimumSize: const Size(44, 44),
                            ),
                            icon: const Icon(Icons.attach_file, size: 20),
                          ),
                          const SizedBox(width: 2),
                        ],
                        IconButton.outlined(
                          key: const Key('chat-mic'),
                          onPressed: sending || waiting ? null : record,
                          tooltip: label(
                            context,
                            'Record your answer',
                            '음성으로 답하기',
                          ),
                          style: IconButton.styleFrom(
                            foregroundColor: b.text,
                            side: BorderSide(color: b.line),
                            minimumSize: const Size(44, 44),
                          ),
                          icon: const Icon(Icons.mic_none, size: 19),
                        ),
                        const SizedBox(width: 6),
                        if (waiting)
                          IconButton.filled(
                            key: const Key('chat-stop-answer'),
                            onPressed: canStop ? stopAnswer : null,
                            tooltip: label(
                              context,
                              'Stop the answer',
                              '답변 멈추기',
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: b.accent,
                              foregroundColor: b.onAccent,
                              minimumSize: const Size(44, 44),
                            ),
                            icon: const Icon(Icons.stop_rounded, size: 20),
                          )
                        else
                          IconButton.filled(
                            key: const Key('chat-send'),
                            onPressed: sending || (attachments?.busy ?? false)
                                ? null
                                : send,
                            tooltip: label(context, 'Send', '전송'),
                            style: IconButton.styleFrom(
                              backgroundColor: b.accent,
                              foregroundColor: b.onAccent,
                              minimumSize: const Size(44, 44),
                            ),
                            icon: const Icon(Icons.arrow_upward, size: 20),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  attachments?.busy ?? false
                      ? label(context, 'Uploading…', '업로드 중…')
                      : label(
                          context,
                          'AI guidance, not legal advice. Check dates before you rely on them.',
                          'AI 안내는 법률 자문이 아닙니다. 날짜는 확인 후 사용하세요.',
                        ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: b.faint),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The assistant's "iL" avatar next to its messages.
class _Monogram extends StatelessWidget {
  const _Monogram();
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: b.accent.withValues(alpha: .7)),
        ),
        child: Text('iL', style: display(11).copyWith(color: b.accent)),
      ),
    );
  }
}

/// Three bouncing dots while the assistant writes.
class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.stop();
    } else if (!controller.isAnimating) {
      controller.repeat();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: controller,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Transform.translate(
                offset: Offset(
                  0,
                  -5 *
                      math.max(
                        0,
                        math.sin((controller.value - i * .125) * math.pi * 2),
                      ),
                ),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: b.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A recording with nothing to send: silence, or no words recognised.
class _NoWords implements Exception {
  const _NoWords();
}
