import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'graph_labels.dart';

// The client's reply pack, as the web client's lib/cases/reply-pack.ts and reply-pack.tsx: the items
// they pick from the case map to answer with ("Add to reply pack"), and the words they mean to send.
// Kept on this phone only, per case; nothing in it is sent anywhere until the client sends it
// themselves.

class ReplyPack {
  const ReplyPack({this.ids = const [], this.draft = ''});

  /// Item keys, in the order they were added.
  final List<String> ids;

  /// The client's own draft of their reply.
  final String draft;

  static const empty = ReplyPack();

  ReplyPack withDraft(String value) => ReplyPack(ids: ids, draft: value);

  /// The pack with [id] added, or taken out when it's already in.
  ReplyPack toggle(String id) => ReplyPack(
    ids: ids.contains(id) ? [...ids.where((k) => k != id)] : [...ids, id],
    draft: draft,
  );

  ReplyPack without(String id) =>
      ReplyPack(ids: [...ids.where((k) => k != id)], draft: draft);

  String encode() => jsonEncode({'ids': ids, 'draft': draft});

  /// A stored pack, read back safely: anything unreadable is an empty pack.
  static ReplyPack parse(String? raw) {
    if (raw == null || raw.isEmpty) return empty;
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return empty;
      final ids = value['ids'];
      final draft = value['draft'];
      return ReplyPack(
        ids: ids is List ? {...ids.whereType<String>()}.toList() : const [],
        draft: draft is String ? draft : '',
      );
    } catch (_) {
      return empty;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ReplyPack && other.draft == draft && listEquals(other.ids, ids);

  @override
  int get hashCode => Object.hash(draft, Object.hashAll(ids));
}

/// The same key the web keeps the pack under in the browser.
String replyPackKey(String caseId) => 'ilovelawyer:reply-pack:$caseId';

/// Words in a reply that can cost the client their deposit or their case: an admission, an apology,
/// an agreement or a promise to pay. English only for now, as on the web.
final _risky = <(RegExp, String)>[
  (RegExp(r"\bi\s+owe\b|\bowe\s+you\b", caseSensitive: false), 'owe'),
  (RegExp(r'\bsorry\b', caseSensitive: false), 'sorry'),
  (
    RegExp(r'\bapologi[sz]e\b|\bapologies\b', caseSensitive: false),
    'apologise',
  ),
  (RegExp(r'\bmy\s+fault\b', caseSensitive: false), 'my fault'),
  (RegExp(r'\badmit\b', caseSensitive: false), 'admit'),
  (
    RegExp(
      r'\bi\s+(?:agree|accept)\b|\bagreed\b|\baccepted\b',
      caseSensitive: false,
    ),
    'agree',
  ),
  (
    RegExp(r"\bi(?:'|’)?ll\s+pay\b|\bi\s+will\s+pay\b", caseSensitive: false),
    "I'll pay",
  ),
  (
    RegExp(
      r'\bi\s+caused\b|\bi\s+damaged\b|\bi\s+broke\b',
      caseSensitive: false,
    ),
    'I caused',
  ),
];

/// Which risky words a reply uses, in the order the list above gives them.
List<String> riskyWords(String text) => [
  for (final (pattern, word) in _risky)
    if (pattern.hasMatch(text)) word,
];

/// Where packs are kept between visits.
abstract class ReplyPackStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// The phone's own settings store.
class PrefsReplyPackStore implements ReplyPackStore {
  const PrefsReplyPackStore();

  @override
  Future<String?> read(String key) async {
    try {
      return (await SharedPreferences.getInstance()).getString(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await (await SharedPreferences.getInstance()).setString(key, value);
    } catch (_) {
      // The pack still works for this visit.
    }
  }
}

/// One case's pack: read once, and kept on every change.
class ReplyPackController extends ChangeNotifier {
  ReplyPackController({
    required this.caseId,
    this.store = const PrefsReplyPackStore(),
  }) {
    unawaited(_read());
  }

  final String caseId;
  final ReplyPackStore store;
  ReplyPack _pack = ReplyPack.empty;
  bool _changed = false, _disposed = false;

  ReplyPack get pack => _pack;
  set pack(ReplyPack value) {
    if (value == _pack) return;
    _pack = value;
    _changed = true;
    notifyListeners();
    unawaited(store.write(replyPackKey(caseId), value.encode()));
  }

  bool contains(String id) => _pack.ids.contains(id);
  void toggle(String id) => pack = _pack.toggle(id);

  Future<void> _read() async {
    final raw = await store.read(replyPackKey(caseId));
    // A change made before the stored pack came back wins.
    if (_disposed || _changed) return;
    _pack = ReplyPack.parse(raw);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The pill that opens the pack: "Reply pack · 3", once something is in it; nothing at 0.
class ReplyPackPill extends StatelessWidget {
  const ReplyPackPill({super.key, required this.count, required this.onOpen});
  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final b = Brand.of(context);
    return Material(
      key: const Key('reply-pack-pill'),
      color: b.panel.withValues(alpha: 0.92),
      elevation: 1,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                size: 16,
                color: packColor,
              ),
              const SizedBox(width: 6),
              Text(
                words(
                  context,
                  'Reply pack · $count',
                  '답장 묶음 · $count',
                  'Reply pack · $count',
                ),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: b.text,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                words(
                  context,
                  'Build my reply pack',
                  '답장 묶음 만들기',
                  'Buuin ang reply pack ko',
                ),
                style: TextStyle(fontSize: 12, color: b.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The reply pack: the items in it, the client's own reply, a check for words that can cost them,
/// and ways on: copy it, or put it in the chat box (never sent from here).
Future<void> showReplyPackSheet(
  BuildContext context, {
  required ReplyPackController pack,
  required String? Function(String key) titleOf,
  required ValueChanged<String> onPick,
  ValueChanged<String>? onPutInChat,
}) {
  final filipino = GraphLanguage.filipinoOf(context);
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
        child: ReplyPackSheet(
          pack: pack,
          titleOf: titleOf,
          onPick: (key) {
            Navigator.pop(sheet);
            onPick(key);
          },
          onPutInChat: onPutInChat == null
              ? null
              : (text) {
                  Navigator.pop(sheet);
                  onPutInChat(text);
                },
        ),
      ),
    ),
  );
}

class ReplyPackSheet extends StatefulWidget {
  const ReplyPackSheet({
    super.key,
    required this.pack,
    required this.titleOf,
    required this.onPick,
    this.onPutInChat,
    this.copy,
  });
  final ReplyPackController pack;

  /// An item's name on the map; null when it has left the map.
  final String? Function(String key) titleOf;

  /// Shows an item on the map.
  final ValueChanged<String> onPick;

  /// Puts words in the chat box (never sends them); no button when null.
  final ValueChanged<String>? onPutInChat;

  /// Copies text; the phone's clipboard when null.
  final Future<void> Function(String text)? copy;

  @override
  State<ReplyPackSheet> createState() => _ReplyPackSheetState();
}

class _ReplyPackSheetState extends State<ReplyPackSheet> {
  late final _draft = TextEditingController(text: widget.pack.pack.draft);
  bool _copied = false, _copyFailed = false;
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    _draft.addListener(() {
      if (_draft.text != widget.pack.pack.draft) {
        widget.pack.pack = widget.pack.pack.withDraft(_draft.text);
      }
    });
    widget.pack.addListener(_onPack);
  }

  /// The stored draft, when it comes back after the sheet opened.
  void _onPack() {
    final stored = widget.pack.pack.draft;
    if (_draft.text != stored) _draft.text = stored;
  }

  @override
  void dispose() {
    widget.pack.removeListener(_onPack);
    _copiedTimer?.cancel();
    _draft.dispose();
    super.dispose();
  }

  List<({String id, String title})> get _items => [
    for (final id in widget.pack.pack.ids)
      if (widget.titleOf(id) case final title?) (id: id, title: title),
  ];

  String _attachedLabel(BuildContext context) =>
      words(context, 'Attached', '첨부', 'Kalakip');

  String _fullText(BuildContext context) {
    final items = _items;
    return [
      widget.pack.pack.draft.trim(),
      if (items.isNotEmpty)
        '${_attachedLabel(context)}:\n${items.map((i) => '- ${i.title}').join('\n')}',
    ].where((part) => part.isNotEmpty).join('\n\n');
  }

  Future<void> _copy(BuildContext context) async {
    final text = _fullText(context);
    try {
      await (widget.copy ?? (t) => Clipboard.setData(ClipboardData(text: t)))(
        text,
      );
      if (!mounted) return;
      setState(() {
        _copied = true;
        _copyFailed = false;
      });
      _copiedTimer?.cancel();
      _copiedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (_) {
      if (mounted) setState(() => _copyFailed = true);
    }
  }

  void _putInChat(BuildContext context) {
    final list = _items.map((i) => '- ${i.title}').join('\n');
    final draft = widget.pack.pack.draft.trim();
    widget.onPutInChat!(
      [
        words(
          context,
          'Help me write my reply. Use these items from my case:',
          '답장 작성을 도와주세요. 제 사건의 다음 항목을 사용해 주세요:',
          'Tulungan mo akong isulat ang sagot ko. Gamitin ang mga item na ito mula sa kaso ko:',
        ),
        list,
        if (draft.isNotEmpty)
          '${words(context, 'My draft so far:', '지금까지 쓴 초안:', 'Ang draft ko sa ngayon:')}\n$draft',
      ].where((part) => part.isNotEmpty).join('\n\n'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListenableBuilder(
      listenable: widget.pack,
      builder: (context, _) {
        final items = _items;
        final risky = riskyWords(widget.pack.pack.draft);
        final hasAnything =
            items.isNotEmpty || widget.pack.pack.draft.trim().isNotEmpty;
        final heading = TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
          color: b.muted,
        );
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              words(
                context,
                'Your reply pack',
                '내 답장 묶음',
                'Ang iyong reply pack',
              ),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              words(
                context,
                'Kept on this phone only. Nothing is sent until you send it yourself.',
                '이 휴대폰에만 저장됩니다. 직접 보내기 전에는 아무것도 보내지 않습니다.',
                'Nasa teleponong ito lang. Walang maipapadala hangga’t hindi mo ito ipinapadala.',
              ),
              style: TextStyle(fontSize: 13, color: b.muted),
            ),
            const SizedBox(height: 16),
            Text(
              words(
                context,
                'IN YOUR PACK (${items.length})',
                '묶음에 담긴 항목 (${items.length})',
                'NASA PACK MO (${items.length})',
              ),
              style: heading,
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              Text(
                words(
                  context,
                  'Pick an item on the map, then Add to reply pack.',
                  '지도에서 항목을 고른 뒤 "답장 묶음에 담기"를 누르세요.',
                  'Pumili ng item sa mapa, saka pindutin ang Idagdag sa reply pack.',
                ),
                style: TextStyle(fontSize: 14, color: b.muted),
              )
            else
              for (final item in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    border: Border.all(color: b.line),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.circle,
                      size: 10,
                      color: packColor,
                    ),
                    minLeadingWidth: 10,
                    title: Text(
                      item.title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: b.text),
                    ),
                    onTap: () => widget.onPick(item.id),
                    trailing: IconButton(
                      tooltip: words(
                        context,
                        'Take ${item.title} out of the pack',
                        '${item.title} 묶음에서 빼기',
                        'Alisin ang ${item.title} sa pack',
                      ),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () =>
                          widget.pack.pack = widget.pack.pack.without(item.id),
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            Text(
              words(context, 'YOUR REPLY', '내 답장', 'ANG IYONG SAGOT'),
              style: heading,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('reply-pack-draft'),
              controller: _draft,
              minLines: 4,
              maxLines: 8,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: words(
                  context,
                  'Write what you want to say. Keep to the facts and the dates.',
                  '하고 싶은 말을 쓰세요. 사실과 날짜만 적으세요.',
                  'Isulat ang gusto mong sabihin. Manatili sa mga katotohanan at petsa.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              key: const Key('reply-pack-check'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: risky.isNotEmpty ? const Color(0x1FC48A00) : b.raised,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: risky.isNotEmpty ? const Color(0xFFC48A00) : b.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          words(
                            context,
                            'Check before you send',
                            '보내기 전에 확인하세요',
                            'Suriin bago ipadala',
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: b.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          risky.isNotEmpty
                              ? words(
                                  context,
                                  'Your reply says ${risky.map((w) => '"$w"').join(', ')}. Words like these can read as admitting fault or agreeing to pay. Ask your lawyer before you send it.',
                                  '답장에 ${risky.map((w) => '"$w"').join(', ')}(이)라는 표현이 있습니다. 이런 말은 잘못을 인정하거나 돈을 내겠다는 뜻으로 읽힐 수 있습니다. 보내기 전에 변호사와 상의하세요.',
                                  'Sinasabi ng sagot mo ang ${risky.map((w) => '"$w"').join(', ')}. Maaaring mabasa ang mga salitang ito na parang inaamin mo ang pagkakamali o pumapayag kang magbayad. Magtanong muna sa iyong abogado bago ipadala.',
                                )
                              : words(
                                  context,
                                  "Stick to facts you can show. Don't apologise, admit fault or agree to pay before you've asked your lawyer.",
                                  '보여줄 수 있는 사실만 적으세요. 변호사와 상의하기 전에는 사과하거나 잘못을 인정하거나 돈을 내겠다고 하지 마세요.',
                                  'Manatili sa mga katotohanang maipapakita mo. Huwag humingi ng tawad, umamin ng pagkakamali o pumayag magbayad bago ka magtanong sa iyong abogado.',
                                ),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: b.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_copyFailed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  words(
                    context,
                    'Could not copy. Select the text and copy it yourself.',
                    '복사하지 못했습니다. 글을 선택해 직접 복사해 주세요.',
                    'Hindi makopya. Piliin ang teksto at kopyahin ito mismo.',
                  ),
                  style: TextStyle(fontSize: 13, color: b.danger),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('reply-pack-copy'),
                  onPressed: hasAnything ? () => _copy(context) : null,
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(
                    _copied
                        ? words(context, 'Copied', '복사됨', 'Nakopya')
                        : words(context, 'Copy', '복사', 'Kopyahin'),
                  ),
                ),
                if (widget.onPutInChat != null)
                  FilledButton.icon(
                    key: const Key('reply-pack-chat'),
                    onPressed: hasAnything ? () => _putInChat(context) : null,
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: Text(
                      words(
                        context,
                        'Put in chat box',
                        '대화 입력란에 넣기',
                        'Ilagay sa chat box',
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
