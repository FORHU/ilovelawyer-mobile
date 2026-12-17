/// Map items in the Graph tab's chat: what a question about one sends, and which items a message
/// names. Ported from the web's lib/cases/chat-items.ts.
library;

/// An item on the map the chat can be asked about: a document, a date, a missing item or a name.
class AskTarget {
  const AskTarget({required this.key, required this.title, this.documentId});

  /// The item's key on the canvas.
  final String key;
  final String title;

  /// Set for a document, which goes with the message so the assistant reads it.
  final String? documentId;

  @override
  bool operator ==(Object other) =>
      other is AskTarget &&
      other.key == key &&
      other.title == title &&
      other.documentId == documentId;

  @override
  int get hashCode => Object.hash(key, title, documentId);
}

/// Titles shorter than this are too likely to match an ordinary word.
const _minTitleLength = 6;

final _aboutMark = RegExp(r'^\[About: ([^\]]*)\] ');

/// Whether the chat bar can send: a question about a map item needs the question itself (with
/// nothing typed it would go as a bare attachment, and the assistant takes the file for a new upload
/// instead of answering about it). A file added to the box can still go on its own. Nothing goes
/// while a file is still uploading.
bool canAsk({
  required String text,
  required AskTarget? target,
  int attachedCount = 0,
  bool attachmentPending = false,
}) {
  if (attachmentPending) return false;
  if (text.trim().isNotEmpty) return true;
  return target == null && attachedCount > 0;
}

/// What a question about [target] sends: a document goes by its id, anything else by its title in
/// the text, marked the way an attachment is so it never reads as the client's own words.
({String text, List<String> documentIds}) askAbout(
  AskTarget? target,
  String raw,
) {
  final text = raw.trim();
  if (target == null) return (text: text, documentIds: const []);
  final id = target.documentId;
  if (id != null) return (text: text, documentIds: [id]);
  if (text.isEmpty) return (text: '', documentIds: const []);
  // A bracket in the title would end the mark early.
  final title = _rounded(target.title);
  return (text: '[About: $title] $text', documentIds: const []);
}

String _rounded(String title) =>
    title.replaceAll('[', '(').replaceAll(']', ')');

/// The title a question about an item named in its mark, or null for any other message.
String? aboutOf(String text) => _aboutMark.firstMatch(text)?.group(1);

/// A question about an item as the client typed it, without the mark [askAbout] put in front.
String withoutAbout(String text) => text.replaceFirst(_aboutMark, '');

final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Where [title] first stands in [text] as whole words, or -1. Both are lower case.
int _wholeWordsAt(String text, String title) {
  for (
    var at = text.indexOf(title);
    at >= 0;
    at = text.indexOf(title, at + 1)
  ) {
    final before = at > 0 ? text[at - 1] : null;
    final end = at + title.length;
    final after = end < text.length ? text[end] : null;
    if ((before == null || !_word.hasMatch(before)) &&
        (after == null || !_word.hasMatch(after))) {
      return at;
    }
  }
  return -1;
}

/// The items a message is about, for chips under it: the item a question was asked about, the
/// documents it carries, then each item whose title the text names as whole words, in the order
/// named. A title two items share names neither.
List<AskTarget> itemChips({
  required String text,
  List<String> documentIds = const [],
  required List<AskTarget> items,
}) {
  final byDocument = <String, AskTarget>{
    for (final i in items) ?i.documentId: i,
  };
  final chips = <AskTarget>[];
  final seen = <String>{};
  void add(AskTarget? item) {
    if (item == null || !seen.add(item.key)) return;
    chips.add(item);
  }

  String titleOf(AskTarget item) => item.title.trim().toLowerCase();

  // The asked-about item, whatever its length; askAbout wrote brackets in its title as round ones.
  final about = aboutOf(text)?.toLowerCase();
  if (about != null) {
    final asked = items.where((i) => _rounded(titleOf(i)) == about).toList();
    if (asked.length == 1) add(asked.single);
  }
  for (final id in documentIds) {
    add(byDocument[id]);
  }

  final titleCount = <String, int>{};
  for (final item in items) {
    final title = titleOf(item);
    if (title.length >= _minTitleLength) {
      titleCount[title] = (titleCount[title] ?? 0) + 1;
    }
  }
  final body = withoutAbout(text).toLowerCase();
  final named = [
    for (final (index, item) in items.indexed)
      if (titleCount[titleOf(item)] == 1)
        (item: item, at: _wholeWordsAt(body, titleOf(item)), index: index),
  ].where((e) => e.at >= 0).toList();
  // By where each is named; two named at the same place keep their order on the map.
  named.sort(
    (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.index.compareTo(b.index),
  );
  for (final e in named) {
    add(e.item);
  }
  return chips;
}
