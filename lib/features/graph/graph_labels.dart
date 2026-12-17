import 'package:flutter/widgets.dart';

import '../cases/client_shell.dart';
import 'document_graph.dart';

// The words the graph shows, as the web client's components/case/graph/labels.ts. Graphify sends
// an English reason with each link; the app composes its own from the link's kind and the names in
// its evidence instead, so the reason translates.

/// "A", "A, B", "A, B and 2 more": the first names a link is about.
String listNames(BuildContext context, List<String> names, [int max = 3]) {
  if (names.length <= max) return names.join(', ');
  final shown = names.take(max).join(', ');
  final more = names.length - max;
  return label(context, '$shown and $more more', '$shown 외 $more개');
}

/// Why two documents are linked, in the client's words.
String linkReason(
  BuildContext context,
  LinkKind kind,
  List<LinkEvidence>? evidence,
) {
  final names = listNames(context, evidenceNames(evidence));
  return switch (kind) {
    LinkKind.duplicate => label(
      context,
      'Same or nearly the same text',
      '같거나 거의 같은 내용',
    ),
    LinkKind.versionOf => label(
      context,
      'Looks like another version',
      '다른 버전으로 보임',
    ),
    LinkKind.similarContent => label(context, 'Similar content', '비슷한 내용'),
    LinkKind.sameThread => label(context, 'Same email thread', '같은 이메일 대화'),
    LinkKind.sharesEntity =>
      names.isEmpty
          ? label(context, 'Mention the same things', '같은 내용을 언급함')
          : label(context, 'Both mention $names', '둘 다 $names 언급'),
    LinkKind.references =>
      names.isEmpty
          ? label(context, 'One refers to the other', '한쪽이 다른 쪽을 언급함')
          : label(
              context,
              'One refers to $names, which the other is',
              '한쪽이 다른 쪽인 $names을(를) 언급함',
            ),
    LinkKind.sameEvent =>
      names.isEmpty
          ? label(context, 'Describe the same event', '같은 사건을 설명함')
          : label(context, 'Both describe $names', '둘 다 $names을(를) 설명함'),
  };
}

/// A short name for the kind of link, for its chip.
String linkKindLabel(BuildContext context, LinkKind kind) => switch (kind) {
  LinkKind.duplicate => label(context, 'Duplicate', '중복'),
  LinkKind.versionOf => label(context, 'Another version', '다른 버전'),
  LinkKind.similarContent => label(context, 'Similar', '비슷함'),
  LinkKind.sameThread => label(context, 'Email thread', '이메일 대화'),
  LinkKind.sharesEntity => label(context, 'Shared names', '공통 이름'),
  LinkKind.references => label(context, 'Reference', '참조'),
  LinkKind.sameEvent => label(context, 'Same event', '같은 사건'),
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
      DocumentType.image => label(context, 'Image', '이미지'),
      DocumentType.audio => label(context, 'Audio', '오디오'),
      DocumentType.video => label(context, 'Video', '동영상'),
      DocumentType.email => label(context, 'Email', '이메일'),
      DocumentType.word => label(context, 'Word document', 'Word 문서'),
      DocumentType.spreadsheet => label(context, 'Spreadsheet', '스프레드시트'),
      DocumentType.text => label(context, 'Text', '텍스트'),
      DocumentType.file => label(context, 'File', '파일'),
    };

/// The group's name from graphify, or a numbered stand-in while it hasn't one.
String groupLabel(BuildContext context, String? name, int index) =>
    name ?? label(context, 'Group ${index + 1}', '그룹 ${index + 1}');
