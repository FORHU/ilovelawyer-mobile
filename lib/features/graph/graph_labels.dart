import 'package:flutter/widgets.dart';

import '../cases/client_shell.dart';
import 'document_graph.dart';

// The words the graph shows, as the web client's components/case/graph/labels.ts. Graphify sends
// an English reason with each link; the app composes its own from the link's kind and the names in
// its evidence instead, so the reason translates.

/// Whether the graph speaks Filipino. The app keeps Filipino as the client's reply language
/// rather than a locale, so the graph page passes it down; a sheet or dialog opened from the
/// page wraps its own route in one, because a new route doesn't inherit it.
class GraphLanguage extends InheritedWidget {
  const GraphLanguage({
    super.key,
    required this.filipino,
    required super.child,
  });

  final bool filipino;

  static bool filipinoOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GraphLanguage>()?.filipino ??
      false;

  @override
  bool updateShouldNotify(GraphLanguage oldWidget) =>
      filipino != oldWidget.filipino;
}

/// The graph's words in English, Korean or Filipino.
String words(BuildContext context, String en, String ko, String tl) =>
    GraphLanguage.filipinoOf(context) ? tl : label(context, en, ko);

/// "A", "A, B", "A, B and 2 more": the first names a link is about.
String listNames(BuildContext context, List<String> names, [int max = 3]) {
  if (names.length <= max) return names.join(', ');
  final shown = names.take(max).join(', ');
  final more = names.length - max;
  return words(
    context,
    '$shown and $more more',
    '$shown 외 $more개',
    '$shown at $more pa',
  );
}

/// Why two documents are linked, in the client's words.
String linkReason(
  BuildContext context,
  LinkKind kind,
  List<LinkEvidence>? evidence,
) {
  final names = listNames(context, evidenceNames(evidence));
  return switch (kind) {
    LinkKind.duplicate => words(
      context,
      'Same or nearly the same text',
      '내용이 같거나 거의 같음',
      'Pareho o halos parehong teksto',
    ),
    LinkKind.versionOf => words(
      context,
      'Looks like another version',
      '다른 버전으로 보임',
      'Mukhang ibang bersyon',
    ),
    LinkKind.similarContent => words(
      context,
      'Similar content',
      '비슷한 내용',
      'Magkatulad na nilalaman',
    ),
    LinkKind.sameThread => words(
      context,
      'Same email thread',
      '같은 이메일 대화',
      'Iisang email thread',
    ),
    LinkKind.sharesEntity =>
      names.isEmpty
          ? words(
              context,
              'Mention the same things',
              '같은 내용을 언급함',
              'Pareho ang binabanggit',
            )
          : words(
              context,
              'Both mention $names',
              '둘 다 $names을(를) 언급함',
              'Parehong binabanggit ang $names',
            ),
    LinkKind.references =>
      names.isEmpty
          ? words(
              context,
              'One refers to the other',
              '한 문서가 다른 문서를 언급함',
              'Binabanggit ng isa ang isa pa',
            )
          : words(
              context,
              'One refers to $names, which the other is',
              '한 문서가 다른 문서인 $names을(를) 언급함',
              'Binabanggit ng isa ang $names, na siyang isa pa',
            ),
    LinkKind.sameEvent =>
      names.isEmpty
          ? words(
              context,
              'Describe the same event',
              '같은 사건을 다룸',
              'Iisang pangyayari ang inilalarawan',
            )
          : words(
              context,
              'Both describe $names',
              '둘 다 $names을(를) 다룸',
              'Parehong inilalarawan ang $names',
            ),
  };
}

/// A short name for the kind of link, for its chip.
String linkKindLabel(BuildContext context, LinkKind kind) => switch (kind) {
  LinkKind.duplicate => words(context, 'Duplicate', '중복', 'Doble'),
  LinkKind.versionOf => words(
    context,
    'Another version',
    '다른 버전',
    'Ibang bersyon',
  ),
  LinkKind.similarContent => words(context, 'Similar', '비슷함', 'Magkatulad'),
  LinkKind.sameThread => words(
    context,
    'Email thread',
    '이메일 대화',
    'Email thread',
  ),
  LinkKind.sharesEntity => words(
    context,
    'Shared names',
    '공통 이름',
    'Parehong pangalan',
  ),
  LinkKind.references => words(context, 'Reference', '참조', 'Pagbanggit'),
  LinkKind.sameEvent => words(
    context,
    'Same event',
    '같은 사건',
    'Iisang pangyayari',
  ),
};

/// Kinds the names behind them explain ("£1,200, Maria Santos"); the others say it all in the chip.
const namedLinkKinds = {
  LinkKind.sharesEntity,
  LinkKind.references,
  LinkKind.sameEvent,
};

/// What sort of file it is, from its mime type or, failing that, its name.
enum DocumentType {
  pdf,
  image,
  audio,
  video,
  email,
  word,
  spreadsheet,
  text,
  file,
}

DocumentType documentType(String? mimeType, String name) {
  final mime = mimeType ?? '';
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (mime == 'application/pdf' || ext == 'pdf') return DocumentType.pdf;
  if (mime.startsWith('image/') ||
      const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'].contains(ext)) {
    return DocumentType.image;
  }
  if (mime.startsWith('audio/') || const ['mp3', 'm4a', 'wav'].contains(ext)) {
    return DocumentType.audio;
  }
  if (mime.startsWith('video/') || ext == 'mp4') return DocumentType.video;
  if (mime == 'message/rfc822' || const ['eml', 'msg'].contains(ext)) {
    return DocumentType.email;
  }
  if (mime.contains('wordprocessingml') ||
      mime == 'application/msword' ||
      const ['doc', 'docx'].contains(ext)) {
    return DocumentType.word;
  }
  if (mime.contains('spreadsheetml') ||
      mime == 'application/vnd.ms-excel' ||
      const ['xls', 'xlsx', 'xlsm', 'csv'].contains(ext)) {
    return DocumentType.spreadsheet;
  }
  if (mime.startsWith('text/') || ext == 'txt') return DocumentType.text;
  return DocumentType.file;
}

String documentTypeLabel(BuildContext context, DocumentType type) =>
    switch (type) {
      DocumentType.pdf => 'PDF',
      DocumentType.image => words(context, 'Image', '이미지', 'Larawan'),
      DocumentType.audio => words(context, 'Audio', '오디오', 'Audio'),
      DocumentType.video => words(context, 'Video', '동영상', 'Video'),
      DocumentType.email => words(context, 'Email', '이메일', 'Email'),
      DocumentType.word => words(
        context,
        'Word document',
        'Word 문서',
        'Word na dokumento',
      ),
      DocumentType.spreadsheet => words(
        context,
        'Spreadsheet',
        '스프레드시트',
        'Spreadsheet',
      ),
      DocumentType.text => words(context, 'Text', '텍스트', 'Teksto'),
      DocumentType.file => words(context, 'File', '파일', 'File'),
    };

/// The group's name from graphify, or a numbered stand-in while it hasn't one.
String groupLabel(BuildContext context, String? name, int index) =>
    name ??
    words(
      context,
      'Group ${index + 1}',
      '그룹 ${index + 1}',
      'Pangkat ${index + 1}',
    );
