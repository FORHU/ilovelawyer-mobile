import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../design_system/theme.dart';
import '../cases/citation_text.dart';
import '../cases/conversation_repository.dart';
import 'chat_items.dart';
import 'graph_labels.dart';

// The Graph tab's chat, as the web client's graph-chat.tsx and chat-drop.ts: a box under the map
// that asks the case's own assistant (the case conversation's messages, consent step and limits).
// A dot dragged onto it, or Ask about this in an item's sheet, puts that item in the box as a chip;
// Send waits for a typed question, so the assistant never takes the item for a new upload.

/// Follows one drag from the map: says whether the finger is over the chat box, and on release
/// whether it was let go there.
class ChatDropTracker {
  ChatDropTracker(this.box);

  /// Where the chat box is on screen; null when it isn't showing.
  final Rect? Function() box;

  /// Whether the finger is over the box now.
  bool over = false;

  bool _contains(Offset global) => box()?.contains(global) ?? false;

  /// The finger moved; true when that changed whether it is over the box.
  bool move(Offset global) {
    final next = _contains(global);
    if (next == over) return false;
    over = next;
    return true;
  }

  /// Ends the drag; true when it was let go over the box. With no point (the drag was called off),
  /// where it last was counts.
  bool end(Offset? global) {
    final hit = global != null ? _contains(global) : over;
    over = false;
    return hit;
  }
}

/// The case chat behind the bar and the assistant sheet: the question being typed, the item it is
/// about, and the case conversation as last read.
class GraphChat extends ChangeNotifier {
  GraphChat({
    required this.repo,
    required this.caseId,
    this.language,
    this.confirmConsent,
  }) {
    input.addListener(notifyListeners);
  }

  final ConversationRepository repo;
  final String caseId;

  /// The language the assistant should answer in; the API's own choice when it gives null.
  final String? Function()? language;

  /// The conversation's consent step, asked once before the first question.
  final Future<bool> Function(BuildContext context)? confirmConsent;

  static const _uuid = Uuid();
  final input = TextEditingController();
  final focus = FocusNode();

  AskTarget? _target;

  /// The item the next question is about, shown as a chip in the box.
  AskTarget? get target => _target;
  set target(AskTarget? value) {
    if (value == _target) return;
    _target = value;
    notifyListeners();
  }

  /// Puts [item] in the box and moves to the question, which is typed next.
  void ask(AskTarget item) {
    target = item;
    focus.requestFocus();
  }

  bool _dropOver = false;

  /// Whether a dot dragged from the map is over the box, for its highlight.
  bool get dropOver => _dropOver;
  set dropOver(bool value) {
    if (value == _dropOver) return;
    _dropOver = value;
    notifyListeners();
  }

  Conversation? _thread;

  /// The case conversation as last read or answered; null until the first question or look.
  Conversation? get thread => _thread;

  bool _sending = false, _loading = false, _failed = false, _consented = false;
  bool get sending => _sending;
  bool get loading => _loading;

  /// The last question didn't go through; it stays in the box to send again.
  bool get failed => _failed;

  String? _signature, _turnId;

  /// Whether Send works: a typed question, and nothing already on its way.
  bool get ready => !_sending && canAsk(text: input.text, target: _target);

  /// Reads the case conversation, for the assistant sheet opened before any question.
  Future<void> load() async {
    if (_loading || _sending) return;
    _loading = true;
    notifyListeners();
    try {
      _thread = await repo.create(_uuid.v4(), caseId: caseId);
    } catch (_) {
      // The sheet says there is nothing yet; asking still works.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Sends the question, with the item it is about. True when it went; the box then empties.
  Future<bool> send(BuildContext context) async {
    if (!ready) return false;
    if (!_consented && confirmConsent != null) {
      _consented = await confirmConsent!(context);
      if (!_consented) return false;
    }
    final about = _target;
    final ask = askAbout(about, input.text);
    _sending = true;
    _failed = false;
    notifyListeners();
    try {
      final active = _thread ?? await repo.create(_uuid.v4(), caseId: caseId);
      _thread = active;
      // The same question sent again keeps its turn, so a retry never answers twice.
      final signature = jsonEncode([ask.text, ask.documentIds]);
      if (signature != _signature) {
        _signature = signature;
        _turnId = _uuid.v4();
      }
      _thread = await repo.send(
        active.id,
        _turnId!,
        ask.text,
        ask.documentIds,
        viewCaseId: caseId,
        language: language?.call(),
      );
      _signature = null;
      input.clear();
      // Another item picked while it was sending stays for the next question.
      if (_target == about) _target = null;
      return true;
    } catch (_) {
      _failed = true;
      return false;
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }
}

/// The box: the item chip, the question and Send. Under the map it also opens the assistant.
class GraphChatBar extends StatelessWidget {
  const GraphChatBar({
    super.key,
    required this.chat,
    required this.onSent,
    this.onOpen,
    this.boxKey,
  });
  final GraphChat chat;

  /// After a question went: the map opens the assistant to show the answer.
  final VoidCallback onSent;

  /// Opens the assistant; no button when null (the assistant's own box).
  final VoidCallback? onOpen;

  /// Marks the box, so a drag from the map can tell when it is over it.
  final Key? boxKey;

  Future<void> _submit(BuildContext context) async {
    if (await chat.send(context)) onSent();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListenableBuilder(
      listenable: chat,
      builder: (context, _) {
        final target = chat.target;
        final over = chat.dropOver;
        final asking = words(
          context,
          'Ask about your case',
          '사건에 대해 물어보기',
          'Magtanong tungkol sa iyong kaso',
        );
        return Container(
          key: boxKey,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: b.panel,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: over ? b.accent : b.line,
              width: over ? 2 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (over)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
                  child: Text(
                    words(
                      context,
                      'Let go to ask about this item',
                      '놓으면 이 항목에 대해 물어볼 수 있어요',
                      'Bitawan para magtanong tungkol dito',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: b.text,
                    ),
                  ),
                ),
              if (target != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                  child: InputChip(
                    key: const Key('graph-chat-target'),
                    label: Text(target.title, overflow: TextOverflow.ellipsis),
                    onDeleted: () => chat.target = null,
                    deleteButtonTooltipMessage: words(
                      context,
                      'Remove ${target.title}',
                      '${target.title} 빼기',
                      'Alisin ang ${target.title}',
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (onOpen != null)
                    IconButton(
                      key: const Key('graph-chat-open'),
                      tooltip: words(
                        context,
                        'Open the chat',
                        '대화 열기',
                        'Buksan ang usapan',
                      ),
                      onPressed: onOpen,
                      icon: const Icon(Icons.forum_outlined, size: 20),
                    ),
                  Expanded(
                    child: TextField(
                      key: const Key('graph-chat-input'),
                      controller: chat.input,
                      focusNode: chat.focus,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submit(context),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        hintText: target != null
                            ? words(
                                context,
                                'Type a question about this item',
                                '이 항목에 대한 질문을 입력하세요',
                                'Isulat ang tanong tungkol dito',
                              )
                            : asking,
                      ),
                    ),
                  ),
                  IconButton.filled(
                    key: const Key('graph-chat-send'),
                    tooltip: words(context, 'Send', '보내기', 'Ipadala'),
                    onPressed: chat.ready ? () => _submit(context) : null,
                    icon: chat.sending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_upward, size: 18),
                  ),
                ],
              ),
              if (chat.failed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                  child: Text(
                    words(
                      context,
                      "That didn't go through. Try asking again.",
                      '보내지 못했습니다. 다시 물어봐 주세요.',
                      'Hindi naipadala. Subukang magtanong ulit.',
                    ),
                    style: TextStyle(fontSize: 12.5, color: b.danger),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The assistant: the case conversation, with each message's items as chips that pick them on the
/// map, and the box to ask the next question.
Future<void> showGraphAssistant(
  BuildContext context, {
  required GraphChat chat,
  required List<AskTarget> items,
  required ValueChanged<String> onPick,
}) {
  final filipino = GraphLanguage.filipinoOf(context);
  if (chat.thread == null) chat.load();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Brand.of(context).canvas,
    builder: (sheet) => GraphLanguage(
      filipino: filipino,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * 0.78,
          child: GraphAssistant(
            chat: chat,
            items: items,
            onPick: (key) {
              Navigator.pop(sheet);
              onPick(key);
            },
            onClose: () => Navigator.pop(sheet),
          ),
        ),
      ),
    ),
  );
}

class GraphAssistant extends StatefulWidget {
  const GraphAssistant({
    super.key,
    required this.chat,
    required this.items,
    required this.onPick,
    required this.onClose,
  });
  final GraphChat chat;
  final List<AskTarget> items;
  final ValueChanged<String> onPick;
  final VoidCallback onClose;

  @override
  State<GraphAssistant> createState() => _GraphAssistantState();
}

class _GraphAssistantState extends State<GraphAssistant> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListenableBuilder(
      listenable: widget.chat,
      builder: (context, _) {
        final chat = widget.chat;
        final messages = chat.thread?.messages ?? const <ConversationMessage>[];
        final empty = messages.isEmpty && !chat.sending;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      words(
                        context,
                        'Ask about your case',
                        '사건에 대해 물어보기',
                        'Magtanong tungkol sa iyong kaso',
                      ),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: words(context, 'Close', '닫기', 'Isara'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: b.line),
            Expanded(
              child: empty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: chat.loading
                          ? const Center(child: CircularProgressIndicator())
                          : Text(
                              words(
                                context,
                                'Ask anything about your case. To ask about one item, pick it on the map and tap Ask about this, or hold it and drag it into the box.',
                                '사건에 대해 무엇이든 물어보세요. 한 항목에 대해 물으려면 지도에서 골라 "이 항목에 대해 묻기"를 누르거나, 길게 눌러 입력란으로 끌어 오세요.',
                                'Magtanong ng kahit ano tungkol sa iyong kaso. Para magtanong tungkol sa isang item, piliin ito sa mapa at pindutin ang Magtanong tungkol dito, o pindutin nang matagal at i-drag sa kahon.',
                              ),
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: b.muted,
                              ),
                            ),
                    )
                  : ListView(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (chat.sending)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              words(
                                context,
                                'Thinking…',
                                '생각하는 중…',
                                'Nag-iisip…',
                              ),
                              style: TextStyle(fontSize: 14, color: b.muted),
                            ),
                          ),
                        for (final m in messages.reversed)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: _Message(
                              message: m,
                              chips: itemChips(
                                text: m.text,
                                documentIds: m.documentIds,
                                items: widget.items,
                              ),
                              onPick: widget.onPick,
                            ),
                          ),
                      ],
                    ),
            ),
            Divider(height: 1, color: b.line),
            Padding(
              padding: const EdgeInsets.all(12),
              child: GraphChatBar(chat: chat, onSent: () {}),
            ),
          ],
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.message,
    required this.chips,
    required this.onPick,
  });
  final ConversationMessage message;
  final List<AskTarget> chips;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final user = message.user;
    final chipRow = chips.isEmpty
        ? null
        : Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: user ? WrapAlignment.end : WrapAlignment.start,
            children: [
              for (final chip in chips)
                ActionChip(
                  label: Text(chip.title, overflow: TextOverflow.ellipsis),
                  onPressed: () => onPick(chip.key),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          );
    if (user) {
      // The item it was about, when no chip stands for it (two items share its title, or it left
      // the map).
      final about = aboutOf(message.text);
      final aboutShown =
          about == null ||
          chips.any(
            (c) =>
                c.title
                    .trim()
                    .replaceAll('[', '(')
                    .replaceAll(']', ')')
                    .toLowerCase() ==
                about.toLowerCase(),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!aboutShown)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Chip(
                label: Text(about, overflow: TextOverflow.ellipsis),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.8,
            ),
            child: DecoratedBox(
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
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  withoutAbout(message.text),
                  style: TextStyle(fontSize: 14, height: 1.45, color: b.text),
                ),
              ),
            ),
          ),
          if (chipRow != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: chipRow),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CitationText(
          message.text,
          style: TextStyle(fontSize: 14, height: 1.5, color: b.text),
        ),
        if (chipRow != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: chipRow),
      ],
    );
  }
}
