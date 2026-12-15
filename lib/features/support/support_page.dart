import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/theme.dart';
import '../session/session_controller.dart';
import 'account_actions.dart';
import 'support_engine.dart';
import 'turnstile.dart';

// Help and support, as the client web app's support sheet (components/support/*): the assistant
// walks the help topics ilovelawyer-api publishes, runs the account actions they ask for (payments,
// credits, lawyer requests, a password reset, the data export, closing the account), and hands over
// to a person. A signed-in client's conversation with the team is a thread that refreshes while
// it's open; a visitor who isn't signed in writes with an email address and a Turnstile check, and
// is answered by email.

typedef SupportRequest =
    Future<dynamic> Function(String method, String path, {Object? body});

const ticketMessageMax = 4000;

class SupportPage extends StatefulWidget {
  const SupportPage({
    super.key,
    required this.audience,
    required this.tenant,
    required this.session,
    this.startFlowId,
    this.page = '/settings',
    this.save = saveWithSystem,
    this.paced = true,
    this.pollEvery = const Duration(seconds: 8),
    this.openPath,
  });
  final SupportAudience audience;
  final String tenant;
  final SessionController session;

  /// A topic to start on, such as "delete-account".
  final String? startFlowId;

  /// The screen support was opened from, sent with a ticket.
  final String page;
  final SaveFile save;

  /// The assistant's messages come out one at a time, with typing dots.
  final bool paced;

  /// How often an open conversation with the team checks for replies.
  final Duration pollEvery;

  /// Opens a page in the app a topic links to; go_router's push unless a test supplies one.
  final ValueChanged<String>? openPath;
  @override
  State<SupportPage> createState() => _SupportState();
}

enum _View { chat, team }

class _SupportState extends State<SupportPage> with WidgetsBindingObserver {
  SupportContent? content;
  ChatState? chat;
  bool failed = false;

  /// The signed-in client's conversation with the team (null: never written).
  Map<String, dynamic>? thread;
  bool threadLoaded = false;
  _View? chosen;

  /// How many of the chat's messages are out; the rest wait behind the typing dots.
  int shown = 1;
  Timer? reveal, poll;
  final composer = TextEditingController();
  final scroller = ScrollController();
  int ranAction = -1;

  bool get signedIn => widget.audience == SupportAudience.signedIn;
  bool get ko =>
      widget.tenant == 'KR' &&
      Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String kr) => ko ? kr : en;
  SupportCopy get copy => SupportCopy(ko);
  String get base => signedIn ? '/client/support' : '/support';

  Future<dynamic> request(String method, String path, {Object? body}) =>
      signedIn
      ? widget.session.request(method, path, body: body)
      : widget.session.accountRequest(widget.tenant, method, path, body: body);

  bool get activeThread =>
      signedIn && thread != null && thread!['status'] != 'RESOLVED';

  _View get view =>
      chosen ??
      (activeThread &&
              (chat?.messages.length ?? 1) <= 1 &&
              widget.startFlowId == null
          ? _View.team
          : _View.chat);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reveal?.cancel();
    poll?.cancel();
    composer.dispose();
    scroller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && signedIn) loadThread();
  }

  Future<void> load() async {
    setState(() => failed = false);
    Future<String?> name = Future.value(null);
    if (signedIn) {
      loadThread();
      name = request('GET', '/users/me').then<String?>((me) {
        final full = me is Map ? '${me['name'] ?? ''}'.trim() : '';
        return full.isEmpty ? null : full.split(RegExp(r'\s+')).first;
      }, onError: (_) => null);
    }
    try {
      final data = await request('GET', '$base/content');
      final first = await name;
      if (!mounted) return;
      final c = SupportContent.fromJson(data as Map);
      setState(() {
        content = c;
        chat = initialChat(c, first);
        shown = 1;
      });
      if (widget.startFlowId case final id?) act(StartFlow(id));
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
    schedulePoll();
  }

  Future<void> loadThread() async {
    if (!signedIn) return;
    try {
      final data = await request('GET', '/client/support/ticket');
      if (!mounted) return;
      setState(() {
        thread = data is Map ? data.cast<String, dynamic>() : null;
        threadLoaded = true;
      });
      if (view == _View.team) markRead();
    } catch (_) {
      if (mounted) setState(() => threadLoaded = true);
    }
  }

  /// While the team's conversation is on screen, it checks for replies.
  void schedulePoll() {
    poll?.cancel();
    if (!signedIn) return;
    poll = Timer.periodic(widget.pollEvery, (_) {
      if (mounted && view == _View.team) loadThread();
    });
  }

  bool marking = false;
  Future<void> markRead() async {
    if (marking || ((thread?['unreadCount'] as num?) ?? 0) == 0) return;
    marking = true;
    try {
      await request('POST', '/client/support/ticket/read', body: {});
      if (mounted) setState(() => thread = {...?thread, 'unreadCount': 0});
    } catch (_) {
      // The dot stays until the next open.
    } finally {
      marking = false;
    }
  }

  void openTeam() {
    setState(() => chosen = _View.team);
    markRead();
    loadThread();
  }

  void act(ChatAction action) {
    final c = content, s = chat;
    if (c == null || s == null) return;
    final next = reduceChat(c, s, action, copy: copy);
    if (identical(next.state, s)) return;
    setState(() => chat = next.state);
    if (next.events.isNotEmpty) report(next.events);
    pace();
  }

  void report(List<OutcomeEvent> events) {
    request(
      'POST',
      '$base/outcomes',
      body: {
        'events': [for (final e in events) e.toJson()],
      },
    ).then((_) {}, onError: (_) {});
  }

  /// Lets the next message out after its typing delay, then runs an action the step asks for.
  void pace() {
    reveal?.cancel();
    final s = chat;
    if (s == null) return;
    // The client's own words show at once; only the assistant types.
    var next = shown;
    while (next < s.messages.length && !s.messages[next].fromBot) {
      next++;
    }
    if (next != shown) setState(() => shown = next);
    if (shown >= s.messages.length) {
      runAction();
      scrollDown();
      return;
    }
    final instant =
        !widget.paced ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final delay = instant ? Duration.zero : typingDelay(s.messages[shown]);
    if (delay == Duration.zero) {
      setState(() => shown = s.messages.length);
      runAction();
      scrollDown();
      return;
    }
    reveal = Timer(delay, () {
      if (!mounted) return;
      setState(() => shown++);
      scrollDown();
      pace();
    });
  }

  void scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroller.hasClients) {
        scroller.jumpTo(scroller.position.maxScrollExtent);
      }
    });
  }

  /// Payments, credits, lawyer requests and a password reset run straight away.
  Future<void> runAction() async {
    final s = chat;
    final prompt = s?.prompt;
    if (s == null ||
        prompt is! ActionPrompt ||
        interactiveActions.contains(prompt.actionKey) ||
        ranAction == s.seq) {
      return;
    }
    ranAction = s.seq;
    final result = await executeAction(prompt.actionKey);
    if (mounted && identical(chat, s)) act(result);
  }

  Future<ActionResult> executeAction(String key) async {
    if (!signedIn) {
      return ActionResult(
        false,
        text: t("I can't do that from here just yet.", '여기에서는 아직 할 수 없습니다.'),
      );
    }
    try {
      final data =
          await request('POST', '/client/support/actions/$key', body: {})
              as Map;
      List<Map<String, dynamic>> rows(String field) => [
        for (final r in (data[field] as List? ?? const []).whereType<Map>())
          r.cast<String, dynamic>(),
      ];
      switch (key) {
        case 'CHECK_PAYMENT':
          final p = rows('payments');
          return p.isEmpty
              ? ActionResult(
                  true,
                  text: t(
                    "I can't see any payments from the last 30 days.",
                    '최근 30일 동안의 결제가 없습니다.',
                  ),
                )
              : ActionResult(
                  true,
                  text: t(
                    'Here are your payments from the last 30 days.',
                    '최근 30일 동안의 결제입니다.',
                  ),
                  card: SupportCard('PAYMENTS', p),
                );
        case 'SHOW_CREDITS':
          final c = rows('cases');
          return c.isEmpty
              ? ActionResult(
                  true,
                  text: t(
                    "You don't have any cases with Chat Credits yet.",
                    '아직 채팅 크레딧이 있는 사건이 없습니다.',
                  ),
                )
              : ActionResult(
                  true,
                  text: t(
                    'Here are the Chat Credits on each of your cases.',
                    '사건별 채팅 크레딧입니다.',
                  ),
                  card: SupportCard('CREDITS', c),
                );
        case 'SHOW_LAWYER_REQUESTS':
          final r = rows('requests');
          return r.isEmpty
              ? ActionResult(
                  true,
                  text: t(
                    "You haven't asked for a lawyer on any case yet.",
                    '아직 변호사를 요청한 사건이 없습니다.',
                  ),
                )
              : ActionResult(
                  true,
                  text: t('Here are your lawyer requests.', '변호사 요청 목록입니다.'),
                  card: SupportCard('REQUESTS', r),
                );
        case 'SEND_PASSWORD_RESET':
          return data['sent'] == true
              ? const ActionResult(true)
              : ActionResult(
                  true,
                  text: t(
                    "You sign in with Google, so there's no password to reset. Use Sign in with Google.",
                    'Google로 로그인하는 계정이라 재설정할 비밀번호가 없습니다. Google로 로그인해 주세요.',
                  ),
                );
        default:
          return ActionResult(
            false,
            text: t(
              "I can't do that from here just yet.",
              '여기에서는 아직 할 수 없습니다.',
            ),
          );
      }
    } catch (_) {
      return const ActionResult(false);
    }
  }

  void open(String path) {
    if (!path.startsWith('/')) return;
    if (widget.openPath != null) return widget.openPath!(path);
    try {
      context.push(path);
    } catch (_) {
      // A page this app doesn't have stays a line in the chat.
    }
  }

  Map<String, Object> ticketContext() => {
    if (chat?.flowPath case final path? when path.isNotEmpty)
      'flowPath': path
          .where((id) => RegExp(r'^[\w-]{1,80}$').hasMatch(id))
          .toList()
          .reversed
          .take(12)
          .toList()
          .reversed
          .toList(),
    'page': widget.page,
  };

  // -------------------------------------------------------------------------------------------

  Widget bubble(ChatMessage m) {
    final b = Brand.of(context);
    final mine = !m.fromBot;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .82,
        ),
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (m.text.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: mine ? b.accent : b.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: mine ? null : Border.all(color: b.line),
                ),
                child: Text(
                  m.text,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: mine ? b.onAccent : b.text,
                  ),
                ),
              ),
            if (m.link case final link?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: () => open(link.href),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(link.label ?? copy.openLink),
                ),
              ),
            if (m.card case final card?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SupportCardView(
                  card: card,
                  ko: ko,
                  onOpen: widget.openPath,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget choices(List<(String, VoidCallback, {bool primary})> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, item) in items.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: item.primary
              ? FilledButton(
                  key: ValueKey('support-choice-$i'),
                  onPressed: item.$2,
                  child: Text(item.$1),
                )
              : OutlinedButton(
                  key: ValueKey('support-choice-$i'),
                  onPressed: item.$2,
                  child: Text(item.$1),
                ),
        ),
    ],
  );

  (String, VoidCallback, {bool primary}) get backToTopics => (
    t('Back to topics', '주제로 돌아가기'),
    () => act(const ShowMenu()),
    primary: false,
  );

  Widget? promptView(Prompt prompt) {
    final c = content!;
    final b = Brand.of(context);
    switch (prompt) {
      case MenuPrompt():
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final card in c.menu)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: b.panel,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: b.line),
                  ),
                  child: InkWell(
                    key: ValueKey('support-topic-${card.id}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => act(StartFlow(card.flowId, label: card.title)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  card.title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: b.text,
                                  ),
                                ),
                                if (card.subtitle case final s?
                                    when s.isNotEmpty)
                                  Text(
                                    s,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: b.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: b.muted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      case ChoicesPrompt():
        if (prompt.quickReplies) return null;
        return choices([
          for (final (i, o) in prompt.options.indexed)
            (o.label, () => act(Choose(i)), primary: false),
        ]);
      case SuggestionsPrompt():
        return choices([
          for (final id in prompt.flowIds)
            (
              c.flows[id]?.title ?? id,
              () => act(PickSuggestion(id)),
              primary: false,
            ),
          backToTopics,
        ]);
      case TalkOfferPrompt():
        return choices([
          (copy.talk, () => act(const Talk()), primary: true),
          backToTopics,
        ]);
      case ActionPrompt():
        void done(ActionResult r) => act(r);
        return switch (prompt.actionKey) {
          'EXPORT_MY_DATA' when signedIn => ExportDataPanel(
            session: widget.session,
            ko: ko,
            save: widget.save,
            onDone: done,
          ),
          'DELETE_MY_ACCOUNT' when signedIn =>
            widget.tenant == 'UK'
                ? Text(
                    t(
                      'Self-service account closure is currently unavailable. Contact support for help with your account.',
                      '현재 직접 계정을 해지할 수 없습니다. 계정 관련 도움은 고객지원에 문의해 주세요.',
                    ),
                  )
                : CloseAccountPanel(
                    session: widget.session,
                    ko: ko,
                    save: widget.save,
                    onDone: done,
                  ),
          'OPEN_TICKET' => talkToPerson(
            onOpened: () => done(const ActionResult(true)),
          ),
          _ when interactiveActions.contains(prompt.actionKey) => choices([
            (
              t("I can't do that from here just yet.", '여기에서는 아직 할 수 없습니다.'),
              () => done(const ActionResult(false)),
              primary: false,
            ),
          ]),
          _ => null,
        };
      case TalkPrompt():
        return talkToPerson();
      case HelpPrompt():
        return null;
    }
  }

  void escalated() {
    final path = chat?.flowPath ?? const [];
    report([
      OutcomeEvent(
        'ESCALATED',
        flowId: path.isEmpty ? null : path.last,
        version: content?.version,
      ),
    ]);
  }

  Widget talkToPerson({VoidCallback? onOpened}) {
    if (!signedIn) {
      return VisitorTicketForm(
        tenant: widget.tenant,
        ko: ko,
        send: (email, message, token) => request(
          'POST',
          '/support/tickets',
          body: {
            'email': email,
            'message': message,
            'turnstileToken': token,
            'context': ticketContext(),
          },
        ),
        onSent: () {
          escalated();
          onOpened?.call();
        },
        onBack: () => act(const ShowMenu()),
      );
    }
    if (activeThread) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t(
              'You already have a conversation open with the team. Anything you write there joins it.',
              '이미 담당 팀과 대화가 열려 있습니다. 그곳에 쓰는 내용은 같은 대화에 이어집니다.',
            ),
          ),
          const SizedBox(height: 8),
          choices([
            (t('Open the conversation', '대화 열기'), openTeam, primary: true),
            backToTopics,
          ]),
        ],
      );
    }
    return TicketStarter(
      ko: ko,
      send: (body) async {
        final reply = await request(
          'POST',
          '/client/support/ticket/messages',
          body: {'body': body, 'context': ticketContext()},
        );
        if (mounted && reply is Map) {
          setState(() => thread = reply.cast<String, dynamic>());
        }
      },
      onOpened: () {
        escalated();
        onOpened?.call();
        openTeam();
      },
      onBack: () => act(const ShowMenu()),
    );
  }

  Widget teamCard() {
    final b = Brand.of(context);
    final unread = (thread?['unreadCount'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: b.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: b.line),
        ),
        child: InkWell(
          key: const ValueKey('support-team-card'),
          borderRadius: BorderRadius.circular(14),
          onTap: openTeam,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.support_agent, color: b.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('Your conversation with the team', '담당 팀과의 대화'),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: b.text,
                        ),
                      ),
                      Text(
                        unread > 0
                            ? t(
                                '$unread new ${unread == 1 ? 'reply' : 'replies'}',
                                '새 답변 $unread개',
                              )
                            : t('Open it to read or reply', '열어서 읽거나 답장하세요'),
                        style: TextStyle(fontSize: 13, color: b.muted),
                      ),
                    ],
                  ),
                ),
                if (unread > 0)
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: b.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                Icon(Icons.chevron_right, color: b.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final c = content, s = chat;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          view == _View.team
              ? t('Support team', '담당 팀')
              : c?.assistantName ?? t('Help', '도움말'),
        ),
      ),
      body: SafeArea(
        child: failed
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      t(
                        "Help isn't available right now.",
                        '지금은 도움말을 불러올 수 없습니다.',
                      ),
                    ),
                    TextButton(
                      onPressed: load,
                      child: Text(t('Try again', '다시 시도')),
                    ),
                  ],
                ),
              )
            : c == null || s == null
            ? const Center(child: CircularProgressIndicator())
            : view == _View.team
            ? TeamThread(
                thread: thread,
                ko: ko,
                responseTimeLine: c.responseTimeLine,
                send: (body, newTicket) async {
                  final reply = await request(
                    'POST',
                    '/client/support/ticket/messages',
                    body: {
                      'body': body,
                      if (newTicket) 'context': ticketContext(),
                    },
                  );
                  if (mounted && reply is Map) {
                    setState(() => thread = reply.cast<String, dynamic>());
                  }
                },
                onBack: () => setState(() => chosen = _View.chat),
              )
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      key: const ValueKey('support-conversation'),
                      controller: scroller,
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (activeThread) teamCard(),
                        for (final m in s.messages.take(shown)) bubble(m),
                        if (shown < s.messages.length)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '•••',
                                key: const ValueKey('support-typing'),
                                style: TextStyle(color: b.muted, fontSize: 18),
                              ),
                            ),
                          ),
                        if (shown >= s.messages.length) ?promptView(s.prompt),
                      ],
                    ),
                  ),
                  composerBar(s),
                ],
              ),
      ),
    );
  }

  Widget composerBar(ChatState s) {
    final b = Brand.of(context);
    final settled = shown >= s.messages.length;
    final prompt = settled ? s.prompt : null;
    final off = prompt is ActionPrompt || prompt is TalkPrompt;
    final replies = <(String, VoidCallback)>[
      if (prompt case ChoicesPrompt(quickReplies: true, :final options))
        for (final (i, o) in options.indexed) (o.label, () => act(Choose(i))),
      if (prompt is HelpPrompt) ...[
        (copy.yes, () => act(const AnswerHelp(true))),
        (copy.no, () => act(const AnswerHelp(false))),
      ],
    ];
    void send() {
      final text = composer.text.trim();
      if (text.isEmpty || off) return;
      act(TypeText(text));
      composer.clear();
    }

    return Container(
      decoration: BoxDecoration(
        color: b.panel,
        border: Border(top: BorderSide(color: b.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replies.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (i, r) in replies.indexed)
                    ActionChip(
                      key: ValueKey('support-reply-$i'),
                      label: Text(r.$1),
                      onPressed: r.$2,
                    ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('support-input'),
                  controller: composer,
                  enabled: !off,
                  maxLength: 300,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => send(),
                  decoration: InputDecoration(
                    hintText: t('Type your question…', '질문을 입력하세요…'),
                    counterText: '',
                    border: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('support-send'),
                tooltip: t('Send', '보내기'),
                onPressed: off ? null : send,
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Talk to a person" for a signed-in client: the first message of a Support Ticket.
class TicketStarter extends StatefulWidget {
  const TicketStarter({
    super.key,
    required this.ko,
    required this.send,
    required this.onOpened,
    required this.onBack,
  });
  final bool ko;
  final Future<void> Function(String body) send;
  final VoidCallback onOpened, onBack;
  @override
  State<TicketStarter> createState() => _TicketStarterState();
}

class _TicketStarterState extends State<TicketStarter> {
  final message = TextEditingController();
  bool busy = false;
  String? error;
  String t(String en, String ko) => widget.ko ? ko : en;
  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final body = message.text.trim();
    if (busy || body.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.send(body);
      widget.onOpened();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = t(
            "We couldn't send that. Check your connection and try again.",
            '보내지 못했습니다. 연결을 확인하고 다시 시도하세요.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        TextField(
          key: const ValueKey('ticket-message'),
          controller: message,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: ticketMessageMax,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: t(
              'What would you like to tell the team?',
              '담당 팀에 어떤 내용을 전할까요?',
            ),
          ),
        ),
        Text(
          t(
            "We'll include the help topics you looked at and the page you're on. We don't send your case documents or chats.",
            '살펴본 도움말 주제와 현재 화면을 함께 보냅니다. 사건 서류나 채팅은 보내지 않습니다.',
          ),
          style: TextStyle(fontSize: 13, color: b.muted),
        ),
        if (error != null) Text(error!, style: TextStyle(color: b.danger)),
        FilledButton(
          key: const ValueKey('ticket-send'),
          onPressed: busy || message.text.trim().isEmpty ? null : submit,
          child: Text(
            busy ? t('Sending…', '보내는 중…') : t('Send to the team', '담당 팀에 보내기'),
          ),
        ),
        TextButton(
          onPressed: busy ? null : widget.onBack,
          child: Text(t('Back to topics', '주제로 돌아가기')),
        ),
      ],
    );
  }
}

/// "Talk to a person" for someone who isn't signed in: an email address, the message, and a check
/// that they're a person. The answer is the same whether or not the address has an account.
class VisitorTicketForm extends StatefulWidget {
  const VisitorTicketForm({
    super.key,
    required this.tenant,
    required this.ko,
    required this.send,
    required this.onSent,
    this.onBack,
  });
  final String tenant;
  final bool ko;
  final Future<void> Function(String email, String message, String token) send;
  final VoidCallback onSent;
  final VoidCallback? onBack;
  @override
  State<VisitorTicketForm> createState() => _VisitorState();
}

class _VisitorState extends State<VisitorTicketForm> {
  final email = TextEditingController(), message = TextEditingController();
  String token = '';
  int resetKey = 0;
  bool busy = false, sent = false;
  String? error;
  String t(String en, String ko) => widget.ko ? ko : en;
  @override
  void dispose() {
    email.dispose();
    message.dispose();
    super.dispose();
  }

  bool get ready =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.text.trim()) &&
      message.text.trim().isNotEmpty &&
      (!turnstileEnabled || token.isNotEmpty);

  Future<void> submit() async {
    if (busy || !ready) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.send(email.text.trim(), message.text.trim(), token);
      if (!mounted) return;
      setState(() => sent = true);
      widget.onSent();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        token = '';
        resetKey++;
        error = e is ApiException && e.code == 'CAPTCHA_FAILED'
            ? t(
                "We couldn't check that you're not a robot. Please try again.",
                '로봇이 아닌지 확인하지 못했습니다. 다시 시도해 주세요.',
              )
            : e is ApiException && e.statusCode == 429
            ? t(
                "That's a lot of messages. Please wait a few minutes and try again.",
                '메시지가 너무 많습니다. 몇 분 뒤에 다시 시도해 주세요.',
              )
            : e is ApiException &&
                  e.statusCode == 400 &&
                  e.details?['message'] is String
            ? e.details!['message'] as String
            : t(
                "We couldn't send that. Check your connection and try again.",
                '보내지 못했습니다. 연결을 확인하고 다시 시도하세요.',
              );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (sent) {
      return Container(
        key: const ValueKey('visitor-sent'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: b.success.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              t('Message sent', '메시지를 보냈습니다'),
              style: TextStyle(fontWeight: FontWeight.w700, color: b.text),
            ),
            Text(
              t(
                "We'll reply by email within one working day.",
                '영업일 기준 하루 안에 이메일로 답변드리겠습니다.',
              ),
              style: TextStyle(color: b.text),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          t(
            "Tell us what's happened. A person will reply by email.",
            '어떤 일이 있었는지 알려 주세요. 담당자가 이메일로 답변드립니다.',
          ),
        ),
        TextField(
          key: const ValueKey('visitor-email'),
          controller: email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          maxLength: 254,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: t('Your email address', '이메일 주소'),
            counterText: '',
          ),
        ),
        TextField(
          key: const ValueKey('visitor-message'),
          controller: message,
          minLines: 3,
          maxLines: 6,
          maxLength: ticketMessageMax,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: t('Your message', '문의 내용')),
        ),
        Text(
          t(
            "Please don't include passwords. We'll use your email address only to reply.",
            '비밀번호는 적지 마세요. 이메일 주소는 답변에만 사용합니다.',
          ),
          style: TextStyle(fontSize: 13, color: b.muted),
        ),
        if (turnstileEnabled)
          TurnstileCheck(
            tenant: widget.tenant,
            resetKey: resetKey,
            onToken: (value) {
              if (mounted) setState(() => token = value);
            },
          ),
        if (error != null)
          Text(
            error!,
            key: const ValueKey('visitor-error'),
            style: TextStyle(color: b.danger),
          ),
        FilledButton(
          key: const ValueKey('visitor-send'),
          onPressed: busy || !ready ? null : submit,
          child: Text(
            busy ? t('Sending…', '보내는 중…') : t('Send to the team', '담당 팀에 보내기'),
          ),
        ),
        if (widget.onBack != null)
          TextButton(
            onPressed: busy ? null : widget.onBack,
            child: Text(t('Back to topics', '주제로 돌아가기')),
          ),
      ],
    );
  }
}

/// The client's conversation with the team: theirs on the right, the team's on the left, the
/// app's own notes (a conversation closed after a week) in the middle.
class TeamThread extends StatefulWidget {
  const TeamThread({
    super.key,
    required this.thread,
    required this.ko,
    required this.responseTimeLine,
    required this.send,
    required this.onBack,
  });
  final Map<String, dynamic>? thread;
  final bool ko;
  final String responseTimeLine;

  /// Sends a message; `newTicket` when there's no open conversation to join.
  final Future<void> Function(String body, bool newTicket) send;
  final VoidCallback onBack;
  @override
  State<TeamThread> createState() => _TeamThreadState();
}

class _TeamThreadState extends State<TeamThread> {
  final text = TextEditingController();
  final scroller = ScrollController();
  bool busy = false;
  String? error;
  String t(String en, String ko) => widget.ko ? ko : en;

  @override
  void initState() {
    super.initState();
    toEnd();
  }

  @override
  void didUpdateWidget(TeamThread old) {
    super.didUpdateWidget(old);
    if ((old.thread?['messages'] as List?)?.length !=
        (widget.thread?['messages'] as List?)?.length) {
      toEnd();
    }
  }

  void toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroller.hasClients) scroller.jumpTo(scroller.position.maxScrollExtent);
  });

  @override
  void dispose() {
    text.dispose();
    scroller.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final body = text.text.trim();
    if (busy || body.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    final thread = widget.thread;
    try {
      await widget.send(body, thread == null || thread['status'] == 'RESOLVED');
      text.clear();
    } catch (_) {
      error = t(
        "We couldn't send that. Check your connection and try again.",
        '보내지 못했습니다. 연결을 확인하고 다시 시도하세요.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final thread = widget.thread;
    final closed = thread?['status'] == 'RESOLVED';
    final messages = [
      for (final m
          in (thread?['messages'] as List? ?? const []).whereType<Map>())
        m,
    ];
    String when(Object? iso) {
      final d = DateTime.tryParse('$iso')?.toLocal();
      if (d == null) return '';
      String two(int n) => n.toString().padLeft(2, '0');
      return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
    }

    Widget note(String text) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: b.line.withValues(alpha: .4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(fontSize: 14, color: b.text)),
    );

    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('team-thread'),
            controller: scroller,
            padding: const EdgeInsets.all(16),
            children: [
              if (thread == null)
                note(
                  t(
                    "You haven't written to the team yet.",
                    '아직 담당 팀에 보낸 메시지가 없습니다.',
                  ),
                ),
              if (thread?['status'] == 'OPEN' &&
                  widget.responseTimeLine.isNotEmpty)
                note(widget.responseTimeLine),
              if (closed)
                note(
                  t(
                    'This conversation is closed. Send a message to start a new one.',
                    '이 대화는 종료되었습니다. 메시지를 보내면 새 대화가 시작됩니다.',
                  ),
                ),
              for (final m in messages)
                if (m['author'] == 'SYSTEM')
                  Center(child: note('${m['body'] ?? ''}'))
                else
                  Align(
                    alignment: m['author'] == 'CLIENT'
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .86,
                      ),
                      child: Column(
                        crossAxisAlignment: m['author'] == 'CLIENT'
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m['author'] == 'CLIENT' ? t('You', '나') : t('Support team', '담당 팀')} · ${when(m['createdAt'])}',
                            style: TextStyle(fontSize: 12, color: b.muted),
                          ),
                          Container(
                            margin: const EdgeInsets.only(top: 4, bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: m['author'] == 'CLIENT'
                                  ? b.accent
                                  : b.panel,
                              borderRadius: BorderRadius.circular(16),
                              border: m['author'] == 'CLIENT'
                                  ? null
                                  : Border.all(color: b.line),
                            ),
                            child: SelectableText(
                              '${m['body'] ?? ''}',
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.45,
                                color: m['author'] == 'CLIENT'
                                    ? b.onAccent
                                    : b.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: b.panel,
            border: Border(top: BorderSide(color: b.line)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null)
                Text(error!, style: TextStyle(color: b.danger)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('team-input'),
                      controller: text,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: ticketMessageMax,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: closed || thread == null
                            ? t('Write to the team…', '담당 팀에 메시지 쓰기…')
                            : t('Reply to the team…', '담당 팀에 답장…'),
                        counterText: '',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('team-send'),
                    tooltip: t('Send message', '메시지 보내기'),
                    onPressed: busy || text.text.trim().isEmpty ? null : send,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ],
              ),
              TextButton(
                key: const ValueKey('team-back'),
                onPressed: widget.onBack,
                child: Text(t('Back to help topics', '도움말 주제로 돌아가기')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

const supportEmailAddress = 'ilovelawyer@forhu.ai';

/// /contact: the team's email address, a message form for someone who isn't signed in, and the help
/// topics. A signed-in client is pointed to their own help and support instead.
class ContactPage extends StatelessWidget {
  const ContactPage({
    super.key,
    required this.tenant,
    required this.session,
    required this.onHelpTopics,
  });
  final String tenant;
  final SessionController session;
  final VoidCallback onHelpTopics;

  @override
  Widget build(BuildContext context) {
    final ko =
        tenant == 'KR' && Localizations.localeOf(context).languageCode == 'ko';
    String t(String en, String kr) => ko ? kr : en;
    final b = Brand.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('Contact', '문의하기'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              t('Get help', '도움 받기'),
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: b.text,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const SelectableText(supportEmailAddress),
              subtitle: Text(t('Email the team', '담당 팀에 이메일 보내기')),
              trailing: IconButton(
                tooltip: t('Copy email address', '이메일 주소 복사'),
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(
                    const ClipboardData(text: supportEmailAddress),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          t('Email address copied', '이메일 주소를 복사했습니다'),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('contact-help-topics'),
              onPressed: onHelpTopics,
              icon: const Icon(Icons.help_outline),
              label: Text(
                session.signedIn
                    ? t('Open help and support', '도움말 및 고객지원 열기')
                    : t('Browse help topics', '도움말 주제 보기'),
              ),
            ),
            if (!session.signedIn) ...[
              const SizedBox(height: 24),
              Text(
                t('Send us a message', '메시지 보내기'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: b.text,
                ),
              ),
              const SizedBox(height: 8),
              VisitorTicketForm(
                tenant: tenant,
                ko: ko,
                send: (email, message, token) => session.accountRequest(
                  tenant,
                  'POST',
                  '/support/tickets',
                  body: {
                    'email': email,
                    'message': message,
                    'turnstileToken': token,
                    'context': {'page': '/contact'},
                  },
                ),
                onSent: () {},
              ),
            ],
          ],
        ),
      ),
    );
  }
}
