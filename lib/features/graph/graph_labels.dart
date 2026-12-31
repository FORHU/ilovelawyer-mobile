import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../cases/client_shell.dart';
import 'document_graph.dart';
import 'graph_groups.dart';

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
  // Names, amounts, dates or IDs both files mention (#929: a payment's amount read "Shared names").
  LinkKind.sharesEntity => words(
    context,
    'Shared details',
    '공통 정보',
    'Parehong detalye',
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

/// What the Group by menu calls each grouping.
String groupModeLabel(BuildContext context, GroupMode mode) => switch (mode) {
  GroupMode.all => words(
    context,
    'All together',
    '모두 함께',
    'Lahat nang magkasama',
  ),
  GroupMode.type => words(context, 'By type', '유형별', 'Ayon sa uri'),
  GroupMode.date => words(context, 'By date', '날짜별', 'Ayon sa petsa'),
  GroupMode.person => words(context, 'By people', '인물별', 'Ayon sa tao'),
  GroupMode.status => words(context, 'By status', '상태별', 'Ayon sa katayuan'),
  GroupMode.source => words(context, 'By source', '출처별', 'Ayon sa pinagmulan'),
  GroupMode.links => words(context, 'Connections', '연결', 'Mga ugnayan'),
  GroupMode.topic => words(context, 'Topic', '주제', 'Paksa'),
};

String fileKindLabel(BuildContext context, FileKind file) => switch (file) {
  FileKind.pdf => 'PDF',
  FileKind.word => words(
    context,
    'Word document',
    'Word 문서',
    'Word na dokumento',
  ),
  FileKind.sheet => words(context, 'Spreadsheet', '스프레드시트', 'Spreadsheet'),
  FileKind.image => words(context, 'Image', '이미지', 'Larawan'),
  FileKind.email => words(context, 'Email', '이메일', 'Email'),
  FileKind.audio => words(context, 'Audio', '오디오', 'Audio'),
  FileKind.video => words(context, 'Video', '동영상', 'Video'),
  FileKind.text => words(context, 'Text', '텍스트', 'Teksto'),
  FileKind.other => words(context, 'File', '파일', 'File'),
};

const _filipinoMonths = [
  'Enero',
  'Pebrero',
  'Marso',
  'Abril',
  'Mayo',
  'Hunyo',
  'Hulyo',
  'Agosto',
  'Setyembre',
  'Oktubre',
  'Nobyembre',
  'Disyembre',
];

/// "December 2026", from the month's first day (YYYY-MM-01).
String monthLabel(BuildContext context, String start) {
  final day = DateTime.parse('${start}T00:00:00Z');
  if (GraphLanguage.filipinoOf(context)) {
    return '${_filipinoMonths[day.month - 1]} ${day.year}';
  }
  if (korean(context)) return '${day.year}년 ${day.month}월';
  return DateFormat('MMMM y', 'en').format(day);
}

/// A group's name over its circle and in the list.
String groupNameLabel(BuildContext context, GroupName name) => switch (name) {
  AllName() => words(
    context,
    'Everything in your case',
    '사건의 모든 자료',
    'Lahat ng nasa iyong kaso',
  ),
  TopicName(:final label, :final index) => groupLabel(context, label, index),
  NoTopicName() => words(context, 'Not in a group', '그룹 없음', 'Walang pangkat'),
  FileName(:final file) => fileKindLabel(context, file),
  MonthName(:final start) => monthLabel(context, start),
  ThisWeekName() => words(context, 'This week', '이번 주', 'Ngayong linggo'),
  UpcomingName() => words(context, 'Coming up', '예정', 'Paparating'),
  BeforeName(:final start) => words(
    context,
    'Before ${monthLabel(context, start)}',
    '${monthLabel(context, start)} 이전',
    'Bago ang ${monthLabel(context, start)}',
  ),
  StatusName(:final status) => statusLabel(context, status),
  SourceName(:final source) => sourceLabel(context, source),
  PersonName(:final name) => name,
  OtherPeopleName() => words(
    context,
    'Other people',
    '그 밖의 사람',
    'Ibang mga tao',
  ),
  NoPersonName() => words(
    context,
    'No person named',
    '언급된 사람 없음',
    'Walang nabanggit na tao',
  ),
};

/// A case map item's status, as Group by By status names it.
String statusLabel(BuildContext context, String status) => switch (status) {
  'need' => words(context, 'Needs you', '확인 필요', 'Kailangan ka'),
  'new' => words(
    context,
    'New since your last visit',
    '지난 방문 이후 새로 추가됨',
    'Bago mula sa huli mong pagbisita',
  ),
  'seen' => words(
    context,
    'Seen by your lawyer',
    '변호사가 확인함',
    'Nakita na ng iyong abogado',
  ),
  'missing' => words(context, 'Missing', '누락됨', 'Kulang'),
  _ => words(context, 'Nothing to do', '할 일 없음', 'Walang gagawin'),
};

/// Where a case map item came from, as Group by By source names it.
String sourceLabel(BuildContext context, String source) => switch (source) {
  'email' => words(
    context,
    'From your email',
    '이메일에서 가져온 자료',
    'Mula sa iyong email',
  ),
  'intake' => words(
    context,
    'From your intake chat',
    '상담 채팅에서 나온 자료',
    'Mula sa iyong intake chat',
  ),
  'lawyer' => words(
    context,
    'From your lawyer',
    '변호사가 추가한 자료',
    'Mula sa iyong abogado',
  ),
  _ => words(context, 'Your uploads', '직접 올린 자료', 'Iyong mga in-upload'),
};

/// What the settings call each kind of name a document mentions.
String entityTypeLabel(BuildContext context, String type) => switch (type) {
  'PERSON' => words(context, 'Person', '인물', 'Tao'),
  'ORGANIZATION' => words(context, 'Organisation', '단체', 'Organisasyon'),
  'DATE' => words(context, 'Date', '날짜', 'Petsa'),
  'EVENT' => words(context, 'Event', '사건', 'Pangyayari'),
  'AMOUNT' => words(context, 'Amount', '금액', 'Halaga'),
  'ADDRESS' => words(context, 'Address', '주소', 'Address'),
  'ACCOUNT_OR_ID' => words(
    context,
    'Account or ID',
    '계좌 또는 식별번호',
    'Account o ID',
  ),
  'DOCUMENT_REF' => words(
    context,
    'Document reference',
    '문서 번호',
    'Pagbanggit sa dokumento',
  ),
  'LAW_OR_CLAUSE' => words(
    context,
    'Law or clause',
    '법령 또는 조항',
    'Batas o probisyon',
  ),
  _ => type,
};
