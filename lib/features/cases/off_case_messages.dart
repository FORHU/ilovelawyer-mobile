/// What the API kept off the case, put back in the Interview where it was said, as the web's
/// lib/cases/off-case-messages.ts (ilovelawyer-api #908, client #927): a general, private or
/// undecided message and its reply, or just the reply to a message only part of which was added.
/// Why is said once, on the client's own message.
library;

/// Why a client's message, or a part of it, isn't on the case.
const offCaseReasons = {'general', 'private', 'unsure', 'partial'};

/// GET .../messages?account=true: the case's [messages] with its `accountMessages` merged in,
/// oldest first. Each kept-off message is marked `offCase`; the client's own carries
/// `offCaseReason`, and a partly added one (still on the case) `offCaseReason: partial` and
/// `leftOut`.
List<Map> withOffCase(List messages, Object? accountMessages) {
  final account = accountMessages is List
      ? accountMessages.whereType<Map>().toList()
      : const <Map>[];
  final onCase = messages.whereType<Map>().toList();
  if (account.isEmpty) return onCase;
  final offCase = {for (final m in account) m['id']};
  // An older API gives the reply no reason, but only its message being partly added leaves it
  // alone here.
  final partly = <Object?, Object?>{
    for (final m in account)
      if (m['role'] == 'assistant' &&
          (m['offCaseReason'] == 'partial' || !m.containsKey('offCaseReason')))
        m['replyToId']: m['leftOut'],
  };
  final merged = <Map>[
    // Still listed as waiting when it was filed between the API's two reads: the filed one is newer.
    for (final m in onCase)
      if (!offCase.contains(m['id']))
        partly.containsKey(m['id'])
            ? {...m, 'offCaseReason': 'partial', 'leftOut': partly[m['id']]}
            : m,
    for (final m in account)
      {
        'id': m['id'],
        'role': m['role'] == 'user' ? 'user' : 'ai',
        'text': m['text'] ?? '',
        'replyStatus': m['role'] == 'user' ? 'DONE' : null,
        'documentIds': m['documentIds'] ?? const [],
        'audioUrl': m['audioUrl'],
        'suggestions': m['suggestions'] ?? const [],
        'createdAt': m['createdAt'],
        'offCase': true,
        if (m['role'] == 'user' && offCaseReasons.contains(m['offCaseReason']))
          'offCaseReason': m['offCaseReason'],
        if (m['replyUnavailable'] == true) 'replyUnavailable': true,
      },
  ];
  // Stable: messages with the same time keep their order.
  final indexed = merged.indexed.toList()
    ..sort((a, b) {
      final at = DateTime.tryParse('${a.$2['createdAt']}');
      final bt = DateTime.tryParse('${b.$2['createdAt']}');
      final byTime = at == null || bt == null ? 0 : at.compareTo(bt);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
  return [for (final (_, m) in indexed) m];
}

/// The AI message the API sends when no reply could be written: only a short note that the
/// client's message (and its files) was recorded (ilovelawyer-api #926). Never an answer: the chat
/// shows it as a muted line under their message, and it isn't the latest answer.
bool isRecordedNote(Map m) =>
    m['role'] != 'user' && m['replyUnavailable'] == true;

/// The words under a client's message that isn't (or isn't all) on the case, in English and
/// Korean, by its reason.
(String, String) offCaseWhy(String reason) => switch (reason) {
  'general' => (
    'Not added to your case. It looked like a general question.',
    '일반적인 질문으로 보여서 사건에 추가하지 않았어요.',
  ),
  'private' => (
    'Not added to your case, because you asked to keep it out.',
    '넣지 말라고 하셔서 사건에 추가하지 않았어요.',
  ),
  'unsure' => (
    'Not added to your case. We weren\'t sure it was about this case.',
    '이 사건에 관한 내용인지 확실하지 않아서 추가하지 않았어요.',
  ),
  _ => (
    'Only part of this message was added to your case.',
    '이 메시지의 일부만 사건에 추가됐어요.',
  ),
};
