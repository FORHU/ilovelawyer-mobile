// The Support Chat's content and conversation, as the client web app's lib/support/types.ts,
// engine.ts and match.ts: the content ilovelawyer-api publishes (GET /api/client/support/content,
// or the public /api/support/content before sign-in), and a pure state machine that walks it.
// `reduce(content, state, action)` gives the next state and the outcomes to report. Nothing here
// waits, fetches or draws.

enum SupportAudience { signedIn, signedOut }

sealed class SupportTarget {
  const SupportTarget();
  static SupportTarget parse(Object? json) {
    final m = json is Map ? json : const {};
    return switch (m['kind']) {
      'STEP' => StepTarget(m['stepId'] as String? ?? ''),
      'FLOW' => FlowTarget(m['flowId'] as String? ?? ''),
      'LINK' => LinkTarget(m['href'] as String? ?? '', m['label'] as String?),
      'TALK_TO_PERSON' => const TalkTarget(),
      _ => const EndTarget(),
    };
  }
}

class StepTarget extends SupportTarget {
  const StepTarget(this.stepId);
  final String stepId;
}

class FlowTarget extends SupportTarget {
  const FlowTarget(this.flowId);
  final String flowId;
}

class LinkTarget extends SupportTarget {
  const LinkTarget(this.href, this.label);
  final String href;
  final String? label;
}

class TalkTarget extends SupportTarget {
  const TalkTarget();
}

class EndTarget extends SupportTarget {
  const EndTarget();
}

class SupportChoice {
  const SupportChoice(this.label, this.target);
  final String label;
  final SupportTarget target;
}

sealed class SupportStep {
  const SupportStep(this.id);
  final String id;
  static SupportStep? parse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'] as String? ?? '';
    return switch (json['type']) {
      'MESSAGE' => MessageStep(
        id,
        json['text'] as String? ?? '',
        json['next'] == null ? null : SupportTarget.parse(json['next']),
      ),
      'CHOICES' => ChoicesStep(
        id,
        json['text'] as String?,
        quickReplies: json['style'] == 'QUICK_REPLIES',
        options: [
          for (final o
              in (json['options'] as List? ?? const []).whereType<Map>())
            SupportChoice(
              o['label'] as String? ?? '',
              SupportTarget.parse(o['target']),
            ),
        ],
      ),
      'ACTION' => ActionStep(
        id,
        json['actionKey'] as String? ?? '',
        SupportTarget.parse(json['onSuccess']),
        SupportTarget.parse(json['onFailure']),
      ),
      'DID_THAT_HELP' => HelpStep(id),
      _ => null,
    };
  }
}

class MessageStep extends SupportStep {
  const MessageStep(super.id, this.text, this.next);
  final String text;
  final SupportTarget? next;
}

class ChoicesStep extends SupportStep {
  const ChoicesStep(
    super.id,
    this.text, {
    required this.quickReplies,
    required this.options,
  });
  final String? text;
  final bool quickReplies;
  final List<SupportChoice> options;
}

class ActionStep extends SupportStep {
  const ActionStep(super.id, this.actionKey, this.onSuccess, this.onFailure);
  final String actionKey;
  final SupportTarget onSuccess, onFailure;
}

class HelpStep extends SupportStep {
  const HelpStep(super.id);
}

class SupportFlow {
  SupportFlow.fromJson(Map json)
    : id = json['id'] as String? ?? '',
      title = json['title'] as String? ?? '',
      triggers = [
        ...(json['triggers'] as List? ?? const []).whereType<String>(),
      ],
      relatedFlowIds = [
        ...(json['relatedFlowIds'] as List? ?? const []).whereType<String>(),
      ],
      startStepId = json['startStepId'] as String? ?? '',
      steps = {
        for (final e in (json['steps'] as Map? ?? const {}).entries)
          '${e.key}': ?SupportStep.parse(e.value),
      };
  final String id, title, startStepId;
  final List<String> triggers, relatedFlowIds;
  final Map<String, SupportStep> steps;
}

class SupportMenuCard {
  const SupportMenuCard(this.id, this.title, this.subtitle, this.flowId);
  final String id, title, flowId;
  final String? subtitle;
}

class SupportContent {
  SupportContent.fromJson(Map json)
    : version = (json['version'] as num?)?.toInt() ?? 0,
      assistantName =
          (json['settings'] as Map?)?['assistantName'] as String? ?? 'Lexi',
      greeting =
          (json['settings'] as Map?)?['greeting'] as String? ??
          'Hi {firstName}, how can we help?',
      responseTimeLine =
          (json['settings'] as Map?)?['responseTimeLine'] as String? ?? '',
      menu = [
        for (final c in (json['menu'] as List? ?? const []).whereType<Map>())
          if (c['enabled'] != false)
            SupportMenuCard(
              c['id'] as String? ?? '',
              c['title'] as String? ?? '',
              c['subtitle'] as String?,
              c['flowId'] as String? ?? '',
            ),
      ],
      flows = {
        for (final e in (json['flows'] as Map? ?? const {}).entries)
          if (e.value is Map) '${e.key}': SupportFlow.fromJson(e.value as Map),
      };
  final int version;
  final String assistantName, greeting, responseTimeLine;
  final List<SupportMenuCard> menu;
  final Map<String, SupportFlow> flows;
}

/// An action's result card, as the API answers it: PAYMENTS, CREDITS, REQUESTS or BLOCKING, with
/// the rows it found.
class SupportCard {
  const SupportCard(this.kind, this.rows);
  final String kind;
  final List<Map<String, dynamic>> rows;
}

class ChatMessage {
  const ChatMessage(this.id, this.fromBot, this.text, {this.link, this.card});
  final int id;
  final bool fromBot;
  final String text;
  final LinkTarget? link;
  final SupportCard? card;
}

/// What the client can do next.
sealed class Prompt {
  const Prompt();
}

class MenuPrompt extends Prompt {
  const MenuPrompt();
}

class ChoicesPrompt extends Prompt {
  const ChoicesPrompt(this.quickReplies, this.options);
  final bool quickReplies;
  final List<SupportChoice> options;
}

class HelpPrompt extends Prompt {
  const HelpPrompt();
}

class SuggestionsPrompt extends Prompt {
  const SuggestionsPrompt(this.flowIds);
  final List<String> flowIds;
}

class TalkOfferPrompt extends Prompt {
  const TalkOfferPrompt();
}

class ActionPrompt extends Prompt {
  const ActionPrompt(this.actionKey, this.onSuccess, this.onFailure);
  final String actionKey;
  final SupportTarget onSuccess, onFailure;
}

/// Handed to a person (a Support Ticket); the assistant has nothing more to say.
class TalkPrompt extends Prompt {
  const TalkPrompt();
}

class OutcomeEvent {
  const OutcomeEvent(this.kind, {this.flowId, this.text, this.version});
  final String kind;
  final String? flowId, text;
  final int? version;
  Map<String, Object> toJson() => {
    'kind': kind,
    'flowId': ?flowId,
    'text': ?text,
    'contentVersion': ?version,
  };
}

class ChatState {
  const ChatState({
    required this.messages,
    required this.prompt,
    this.flowId,
    this.flowPath = const [],
    this.noCount = 0,
    this.misses = 0,
    this.seq = 0,
  });
  final List<ChatMessage> messages;
  final Prompt prompt;
  final String? flowId;

  /// Every flow walked, oldest first: what a ticket says was tried.
  final List<String> flowPath;
  final int noCount, misses, seq;
}

sealed class ChatAction {
  const ChatAction();
}

class StartFlow extends ChatAction {
  const StartFlow(this.flowId, {this.label});
  final String flowId;
  final String? label;
}

class Choose extends ChatAction {
  const Choose(this.index);
  final int index;
}

class TypeText extends ChatAction {
  const TypeText(this.text);
  final String text;
}

class AnswerHelp extends ChatAction {
  const AnswerHelp(this.helped);
  final bool helped;
}

class PickSuggestion extends ChatAction {
  const PickSuggestion(this.flowId);
  final String flowId;
}

class Talk extends ChatAction {
  const Talk();
}

class ShowMenu extends ChatAction {
  const ShowMenu();
}

class ActionResult extends ChatAction {
  const ActionResult(this.ok, {this.text, this.card});
  final bool ok;
  final String? text;
  final SupportCard? card;
}

/// The assistant's fixed lines. Korean is used where the client reads Korean.
class SupportCopy {
  const SupportCopy(this.ko);
  final bool ko;
  String t(String en, String kr) => ko ? kr : en;
  String get didItHelp => t('Did that help?', '도움이 되었나요?');
  String get glad => t('Glad that helped.', '도움이 되었다니 다행입니다.');
  String get anythingElse =>
      t('Is there anything else I can help with?', '더 도와드릴 일이 있을까요?');
  String get suggestions =>
      t("These might be what you're after:", '찾으시는 내용이 이것일 수 있습니다:');
  String get noMatch => t(
    "I'm not sure I understood that. Pick a topic below, or try different words.",
    '잘 이해하지 못했습니다. 아래에서 주제를 고르거나 다른 말로 다시 적어 주세요.',
  );
  String get related => t(
    'Sorry about that. These might help instead:',
    '죄송합니다. 대신 이 내용이 도움이 될 수 있습니다:',
  );
  String get offerPerson => t(
    "I'm sorry I couldn't sort that out. I can pass this to a person on the team.",
    '해결해 드리지 못해 죄송합니다. 담당 팀에 전달해 드릴 수 있습니다.',
  );
  String get broken =>
      t("Sorry, I can't carry on with that one.", '죄송합니다. 이 내용은 더 진행할 수 없습니다.');
  String get menuAgain => t('Here are the topics again.', '주제를 다시 보여 드릴게요.');
  String get yes => t('Yes, thanks', '네, 감사합니다');
  String get no => t('No, not really', '아니요');
  String get talk => t('Talk to a person', '담당자와 이야기하기');
  String get openLink => t('Open this page', '이 페이지 열기');
}

/// The greeting with {firstName} filled in; without a name the placeholder goes with its comma.
String fillGreeting(String greeting, String? firstName) {
  if (firstName != null && firstName.isNotEmpty) {
    return greeting.replaceAll('{firstName}', firstName);
  }
  final bare = greeting
      .replaceAll(RegExp(r'\s*,?\s*\{firstName\}'), '')
      .replaceFirst(RegExp(r'^[\s,!.:;-]+'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return bare.isEmpty ? bare : bare[0].toUpperCase() + bare.substring(1);
}

/// How long the typing dots show before a message: longer for more to read, never long.
Duration typingDelay(ChatMessage message) {
  if (!message.fromBot) return Duration.zero;
  final text = message.text.trim();
  if (text.isEmpty) return const Duration(milliseconds: 300);
  final words = text.split(RegExp(r'\s+')).length;
  return Duration(milliseconds: (250 + words * 30).clamp(0, 900));
}

// ---------------------------------------------------------------------------------------------
// Matching typed text to flows (match.ts)

String _stem(String word) =>
    word.length > 3 && word.endsWith('s') && !word.endsWith('ss')
    ? word.substring(0, word.length - 1)
    : word;

/// Lower case, no punctuation, single spaces, plurals folded. Hangul is kept as letters.
String normalizeText(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[\'’]'), '')
    .replaceAll(RegExp(r'[^a-z0-9가-힣]+'), ' ')
    .trim()
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map(_stem)
    .join(' ');

/// The flows a typed message most likely means, best first: a phrase scores 3, a word 2.
List<String> matchFlows(
  String text,
  Map<String, SupportFlow> flows, {
  int limit = 3,
}) {
  final haystack = ' ${normalizeText(text)} ';
  if (haystack.trim().isEmpty) return const [];
  final scored = <(SupportFlow, int)>[];
  for (final flow in flows.values) {
    var score = 0;
    for (final trigger in flow.triggers) {
      final needle = normalizeText(trigger);
      if (needle.isEmpty || !haystack.contains(' $needle ')) continue;
      score += needle.contains(' ') ? 3 : 2;
    }
    if (score >= 2) scored.add((flow, score));
  }
  scored.sort(
    (a, b) => b.$2 != a.$2 ? b.$2 - a.$2 : a.$1.title.compareTo(b.$1.title),
  );
  return [for (final s in scored.take(limit)) s.$1.id];
}

// ---------------------------------------------------------------------------------------------
// The conversation (engine.ts)

class _Work {
  _Work(ChatState s, this.version, this.copy)
    : messages = [...s.messages],
      prompt = s.prompt,
      flowId = s.flowId,
      flowPath = [...s.flowPath],
      noCount = s.noCount,
      misses = s.misses,
      seq = s.seq;
  final int version;
  final SupportCopy copy;
  final List<ChatMessage> messages;
  Prompt prompt;
  String? flowId;
  final List<String> flowPath;
  int noCount, misses, seq;
  final events = <OutcomeEvent>[];

  void say(String text, {LinkTarget? link, SupportCard? card}) =>
      messages.add(ChatMessage(++seq, true, text, link: link, card: card));
  void said(String text) => messages.add(ChatMessage(++seq, false, text));
  void event(String kind, {String? flowId, String? text}) => events.add(
    OutcomeEvent(kind, flowId: flowId, text: text, version: version),
  );

  ChatState get state => ChatState(
    messages: messages,
    prompt: prompt,
    flowId: flowId,
    flowPath: flowPath,
    noCount: noCount,
    misses: misses,
    seq: seq,
  );
}

const _maxHops = 40, _suggestionLimit = 3;

void _endFlow(_Work w) {
  w.flowId = null;
  w.say(w.copy.anythingElse);
  w.prompt = const MenuPrompt();
}

void _broken(_Work w) {
  w.flowId = null;
  w.say(w.copy.broken);
  w.prompt = const TalkOfferPrompt();
}

void _startFlow(_Work w, SupportContent c, String flowId, int hops) {
  final flow = c.flows[flowId];
  if (flow == null || hops > _maxHops) return _broken(w);
  w.flowId = flowId;
  if (w.flowPath.isEmpty || w.flowPath.last != flowId) w.flowPath.add(flowId);
  w.event('FLOW_STARTED', flowId: flowId);
  _runStep(w, c, flow.startStepId, hops + 1);
}

void _runStep(_Work w, SupportContent c, String stepId, int hops) {
  final step = w.flowId == null ? null : c.flows[w.flowId]?.steps[stepId];
  if (step == null || hops > _maxHops) return _broken(w);
  switch (step) {
    case MessageStep():
      w.say(step.text);
      final next = step.next;
      return next != null ? _follow(w, c, next, hops + 1) : _endFlow(w);
    case ChoicesStep():
      if (step.text case final text? when text.isNotEmpty) w.say(text);
      w.prompt = ChoicesPrompt(step.quickReplies, step.options);
    case ActionStep():
      w.prompt = ActionPrompt(step.actionKey, step.onSuccess, step.onFailure);
    case HelpStep():
      w.say(w.copy.didItHelp);
      w.prompt = const HelpPrompt();
  }
}

void _follow(_Work w, SupportContent c, SupportTarget target, int hops) {
  switch (target) {
    case StepTarget():
      return _runStep(w, c, target.stepId, hops);
    case FlowTarget():
      return _startFlow(w, c, target.flowId, hops);
    case LinkTarget():
      final label = target.label ?? w.copy.openLink;
      w.say(label, link: LinkTarget(target.href, label));
      return _endFlow(w);
    case TalkTarget():
      w.prompt = const TalkPrompt();
    case EndTarget():
      return _endFlow(w);
  }
}

/// The conversation's first state: the greeting and the topics.
ChatState initialChat(SupportContent content, String? firstName) => ChatState(
  messages: [ChatMessage(1, true, fillGreeting(content.greeting, firstName))],
  prompt: const MenuPrompt(),
  seq: 1,
);

({ChatState state, List<OutcomeEvent> events}) reduceChat(
  SupportContent content,
  ChatState state,
  ChatAction action, {
  SupportCopy copy = const SupportCopy(false),
}) {
  final w = _Work(state, content.version, copy);
  final prompt = state.prompt;
  final unchanged = (state: state, events: const <OutcomeEvent>[]);
  switch (action) {
    case StartFlow():
      if (action.label case final label?) w.said(label);
      w.misses = 0;
      w.noCount = 0;
      _startFlow(w, content, action.flowId, 0);
    case Choose():
      final option =
          prompt is ChoicesPrompt &&
              action.index >= 0 &&
              action.index < prompt.options.length
          ? prompt.options[action.index]
          : null;
      if (option == null) return unchanged;
      w.said(option.label);
      _follow(w, content, option.target, 0);
    case PickSuggestion():
      final flow = content.flows[action.flowId];
      if (prompt is! SuggestionsPrompt ||
          !prompt.flowIds.contains(action.flowId) ||
          flow == null) {
        return unchanged;
      }
      w.said(flow.title);
      _startFlow(w, content, action.flowId, 0);
    case TypeText():
      final text = action.text.trim();
      if (text.isEmpty || prompt is TalkPrompt || prompt is ActionPrompt) {
        return unchanged;
      }
      w.said(text);
      final matches = matchFlows(text, content.flows, limit: _suggestionLimit);
      if (matches.isNotEmpty) {
        w.misses = 0;
        w.noCount = 0;
        w.say(copy.suggestions);
        w.prompt = SuggestionsPrompt(matches);
      } else {
        w.misses++;
        w.event('UNMATCHED', text: text);
        if (w.misses >= 2) {
          w.say(copy.offerPerson);
          w.prompt = const TalkOfferPrompt();
        } else {
          w.say(copy.noMatch);
          w.prompt = const MenuPrompt();
        }
      }
    case AnswerHelp():
      if (prompt is! HelpPrompt) return unchanged;
      w.said(action.helped ? copy.yes : copy.no);
      final flowId = w.flowId;
      if (action.helped) {
        w.event('HELPED_YES', flowId: flowId);
        w.noCount = 0;
        w.say(copy.glad);
        _endFlow(w);
        break;
      }
      w.event('HELPED_NO', flowId: flowId);
      w.noCount++;
      final related = [
        for (final id
            in flowId == null
                ? const <String>[]
                : content.flows[flowId]?.relatedFlowIds ?? const <String>[])
          if (id != flowId && content.flows.containsKey(id)) id,
      ].take(_suggestionLimit).toList();
      if (w.noCount == 1 && related.isNotEmpty) {
        w.say(copy.related);
        w.prompt = SuggestionsPrompt(related);
      } else {
        w.say(copy.offerPerson);
        w.prompt = const TalkOfferPrompt();
      }
    case Talk():
      if (prompt is! TalkOfferPrompt) return unchanged;
      w.said(copy.talk);
      w.prompt = const TalkPrompt();
    case ShowMenu():
      if (prompt is ActionPrompt || prompt is TalkPrompt) return unchanged;
      w.flowId = null;
      w.say(copy.menuAgain);
      w.prompt = const MenuPrompt();
    case ActionResult():
      if (prompt is! ActionPrompt) return unchanged;
      if (action.text != null || action.card != null) {
        w.say(action.text ?? '', card: action.card);
      }
      _follow(w, content, action.ok ? prompt.onSuccess : prompt.onFailure, 0);
  }
  return (state: w.state, events: w.events);
}

/// Exporting data, deleting the account and writing to the team need the client's say-so, so the
/// chat shows their own step for them instead of running them.
const interactiveActions = {
  'EXPORT_MY_DATA',
  'DELETE_MY_ACCOUNT',
  'OPEN_TICKET',
};
