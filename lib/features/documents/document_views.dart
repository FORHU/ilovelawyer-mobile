import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/brand_sheet.dart';
import '../../design_system/theme.dart';
import '../cases/client_shell.dart';
import '../cases/intake_overview.dart' show YouSaidTag;
import '../cases/timeline_events.dart';
import '../graph/thumb_cache.dart';
import 'documents_repository.dart';
import 'folder_tree.dart';
import 'staged_proof.dart';

// The Documents tab's views (design screens 40–44): Feed, List, Boxes and Timeline, what to show,
// the folder chips, and the pieces a Feed post is drawn from.

/// How the Documents tab lays out the case's files.
enum DocView { feed, list, boxes, timeline }

/// Which files the Documents tab shows.
enum DocShow { all, attention, overview, media, audio, emails, files }

/// The view chosen for each case, kept on this phone.
abstract final class DocViewMemory {
  static String _key(String caseId) => 'documentsView:$caseId';

  static Future<DocView> read(String caseId) async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(
        _key(caseId),
      );
      return DocView.values.firstWhere(
        (v) => v.name == name,
        orElse: () => DocView.feed,
      );
    } catch (_) {
      return DocView.feed;
    }
  }

  static Future<void> write(String caseId, DocView view) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key(caseId),
        view.name,
      );
    } catch (_) {
      // Not remembered: the tab opens on the Feed next time.
    }
  }
}

/// What kind of proof a file is, from its name and where it came from.
ProofKind kindOfFile(EvidenceFile f) =>
    proofKindOf(f.name, source: f.evidenceSource);

/// The client has explained it in their own words (an AI draft doesn't count).
bool explained(EvidenceFile f) =>
    (f.note ?? '').trim().isNotEmpty && f.noteBy != 'AI';

/// Whether [f] belongs under [show]. [inOverview] holds the files the overview cites.
bool showsFile(EvidenceFile f, DocShow show, Set<String> inOverview) =>
    switch (show) {
      DocShow.all => true,
      DocShow.attention => f.status == 'FAILED' || !explained(f),
      DocShow.overview => inOverview.contains(f.id),
      DocShow.media =>
        kindOfFile(f) == ProofKind.photo || kindOfFile(f) == ProofKind.video,
      DocShow.audio => kindOfFile(f) == ProofKind.audio,
      DocShow.emails => kindOfFile(f) == ProofKind.email,
      DocShow.files => kindOfFile(f) == ProofKind.document,
    };

/// Every document id an intake overview cites, wherever it sits in the answer.
Set<String> citedDocuments(Object? json) {
  final found = <String>{};
  void walk(Object? value) {
    if (value is Map) {
      if (value['documentId'] case final String id) found.add(id);
      value.values.forEach(walk);
    } else if (value is List) {
      value.forEach(walk);
    }
  }

  walk(json);
  return found;
}

IconData kindIcon(ProofKind kind) => switch (kind) {
  ProofKind.photo => Icons.image_outlined,
  ProofKind.video => Icons.videocam_outlined,
  ProofKind.audio => Icons.graphic_eq,
  ProofKind.email => Icons.email_outlined,
  ProofKind.document => Icons.description_outlined,
};

String viewName(BuildContext context, DocView v) => switch (v) {
  DocView.feed => label(context, 'Feed', '피드'),
  DocView.list => label(context, 'List', '목록'),
  DocView.boxes => label(context, 'Boxes', '상자'),
  DocView.timeline => label(context, 'Timeline', '타임라인'),
};

String showName(BuildContext context, DocShow s) => switch (s) {
  DocShow.all => label(context, 'All', '전체'),
  DocShow.attention => label(context, 'Needs attention', '확인 필요'),
  DocShow.overview => label(context, 'Used in overview', '개요에 사용됨'),
  DocShow.media => label(context, 'Photos & videos', '사진 및 동영상'),
  DocShow.audio => label(context, 'Audio', '오디오'),
  DocShow.emails => label(context, 'Emails', '이메일'),
  DocShow.files => label(context, 'Files', '파일'),
};

/// The Filter and view sheet: how to lay the files out, and which to show.
Future<(DocView, DocShow)?> showDocumentFilters(
  BuildContext context, {
  required DocView view,
  required DocShow show,
}) => showBrandSheet<(DocView, DocShow)>(
  context,
  page: SheetPage(
    title: label(context, 'Filter and view', '필터 및 보기'),
    body: (sheet) {
      var v = view, s = show;
      return StatefulBuilder(
        builder: (context, setSheet) {
          Widget heading(String text) => Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(text, style: eyebrowStyle(context)),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(label(context, 'View', '보기')),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in DocView.values)
                    ChoiceChip(
                      key: ValueKey('doc-view-${option.name}'),
                      label: Text(viewName(context, option)),
                      selected: v == option,
                      onSelected: (_) => setSheet(() => v = option),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              heading(label(context, 'Show', '표시')),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in DocShow.values)
                    ChoiceChip(
                      key: ValueKey('doc-show-${option.name}'),
                      label: Text(showName(context, option)),
                      selected: s == option,
                      onSelected: (_) => setSheet(() => s = option),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton(
                key: const ValueKey('doc-filter-apply'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => Navigator.pop(sheet, (v, s)),
                child: Text(label(context, 'Show files', '파일 보기')),
              ),
            ],
          );
        },
      );
    },
  ),
);

/// The folder chips: All, each folder (tap to open, ⋯ for its actions), then a dashed "+".
class FolderChips extends StatelessWidget {
  const FolderChips({
    super.key,
    required this.folders,
    required this.openId,
    required this.onOpen,
    required this.onAction,
    required this.onCreate,
  });
  final List<CaseFolder> folders;
  final String? openId;
  final void Function(CaseFolder? folder) onOpen;
  final void Function(CaseFolder folder, FolderAction action) onAction;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    Widget chip({
      Key? key,
      required String text,
      required bool on,
      required VoidCallback onTap,
      Widget? trailing,
      bool ai = false,
    }) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: on ? b.inverse : b.panel,
        shape: StadiumBorder(side: BorderSide(color: on ? b.inverse : b.line)),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              key: key,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  14,
                  9,
                  trailing == null ? 14 : 4,
                  9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (text != label(context, 'All', '전체')) ...[
                      Icon(
                        Icons.folder_outlined,
                        size: 16,
                        color: on ? b.onInverse : b.accent,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: on ? b.onInverse : b.text,
                      ),
                    ),
                    if (ai)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 4),
                        child: Text(
                          'AI',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: on ? b.onInverse : b.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );

    return SingleChildScrollView(
      key: const ValueKey('folder-chips'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(
            key: const ValueKey('folder-all'),
            text: label(context, 'All', '전체'),
            on: openId == null,
            onTap: () => onOpen(null),
          ),
          for (final f in folders)
            chip(
              key: ValueKey('folder-${f.id}'),
              text: f.name,
              on: openId == f.id,
              ai: f.origin == 'AI',
              onTap: () => onOpen(f),
              trailing: PopupMenuButton<FolderAction>(
                key: ValueKey('folder-menu-${f.id}'),
                tooltip: label(
                  context,
                  'Folder actions for ${f.name}',
                  '${f.name} 폴더 작업',
                ),
                iconSize: 18,
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.more_vert,
                  color: openId == f.id ? b.onInverse : b.muted,
                ),
                onSelected: (action) => onAction(f, action),
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: FolderAction.rename,
                    child: Text(label(ctx, 'Rename', '이름 바꾸기')),
                  ),
                  PopupMenuItem(
                    value: FolderAction.move,
                    child: Text(label(ctx, 'Move to…', '이동…')),
                  ),
                  PopupMenuItem(
                    value: FolderAction.archive,
                    child: Text(label(ctx, 'Archive folder', '폴더 보관')),
                  ),
                ],
              ),
            ),
          // The dashed "+": a new folder here.
          Semantics(
            button: true,
            label: label(context, 'New folder', '새 폴더'),
            child: InkWell(
              key: const ValueKey('folder-create'),
              customBorder: const StadiumBorder(),
              onTap: onCreate,
              child: CustomPaint(
                painter: _DashedStadium(b.muted),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Icon(Icons.add, size: 18, color: b.muted),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedStadium extends CustomPainter {
  const _DashedStadium(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    for (final m in outline.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 8) {
        canvas.drawPath(m.extractPath(at, math.min(at + 4, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedStadium old) => old.color != color;
}

/// A Feed post's picture of the file: the photo, a paper page with its opening lines, a mail
/// snippet, or a recording's wave; otherwise the kind's icon.
class FeedMedia extends StatelessWidget {
  const FeedMedia({super.key, required this.file, required this.thumb});
  final EvidenceFile file;
  final CardThumb? thumb;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final kind = kindOfFile(file);
    final shown = thumb;
    if (shown is PictureThumb) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: thumbSize.width / thumbSize.height,
          child: RawImage(image: shown.image, fit: BoxFit.cover),
        ),
      );
    }
    if (kind == ProofKind.audio) return const AudioWave();
    if (shown is TextThumb || kind == ProofKind.document) {
      return Container(
        height: 120,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        decoration: BoxDecoration(
          color: b.paper,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: b.line),
        ),
        child: shown is TextThumb && shown.text.trim().isNotEmpty
            ? Text(
                shown.text.trim(),
                maxLines: 6,
                overflow: TextOverflow.fade,
                style: TextStyle(fontSize: 11.5, height: 1.45, color: b.muted),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final w in const [.9, .75, .85, .6, .8])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: FractionallySizedBox(
                        widthFactor: w,
                        child: Container(height: 5, color: b.line),
                      ),
                    ),
                ],
              ),
      );
    }
    return Container(
      height: 96,
      decoration: BoxDecoration(
        color: b.accent.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Icon(kindIcon(kind), size: 32, color: b.accent),
    );
  }
}

/// A recording's wave, drawn (the file isn't decoded here).
class AudioWave extends StatelessWidget {
  const AudioWave({super.key});
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: b.accent.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.play_arrow_rounded, color: b.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < 32; i++)
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 3,
                        height: 8 + 22 * (0.5 + 0.5 * math.sin(i * 1.7)).abs(),
                        decoration: BoxDecoration(
                          color: b.accent.withValues(alpha: .7),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The client's note on a Feed post: theirs first with "You said", or the AI's draft.
class FeedNote extends StatelessWidget {
  const FeedNote({super.key, required this.file});
  final EvidenceFile file;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final note = (file.note ?? '').trim();
    if (note.isEmpty) {
      return Text(
        label(
          context,
          'No note yet. Tap to explain it.',
          '아직 설명이 없어요. 눌러서 설명하세요.',
        ),
        style: TextStyle(fontSize: 13, color: b.muted),
      );
    }
    final ai = file.noteBy == 'AI';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ai)
          Text(
            label(context, '✦ AI note', '✦ AI 메모'),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: b.accent,
            ),
          )
        else
          const YouSaidTag(),
        const SizedBox(height: 4),
        Text(note, style: TextStyle(fontSize: 14, height: 1.45, color: b.text)),
      ],
    );
  }
}

/// "5 Dec 2026" (or the Korean form) for a file's day.
String fileDay(BuildContext context, DateTime at) {
  final locale = Localizations.localeOf(context).languageCode;
  return (locale == 'ko' ? DateFormat.yMMMd(locale) : DateFormat('d MMM y'))
      .format(at.toLocal());
}

/// One group of the Timeline view: the day the files are about, and the files.
typedef DayGroup = ({
  String heading,
  DateTime? sortAt,
  List<EvidenceFile> files,
});

/// The files grouped by the date each is about: the date of the timeline event that links it,
/// else the day it was added (said so), newest first; undated ones last.
List<DayGroup> groupByDay(
  BuildContext context,
  List<EvidenceFile> files,
  List<TimelineEvent> events,
) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final about = <String, TimelineEvent>{};
  for (final e in events) {
    if (e.date == null || e.precision == DatePrecision.unknown) continue;
    for (final l in e.links) {
      if (l.kind == 'DOCUMENT') about.putIfAbsent(l.itemId, () => e);
    }
  }
  final groups = <String, DayGroup>{};
  for (final f in files) {
    final event = about[f.id];
    final String heading;
    final DateTime? at;
    if (event != null) {
      heading = formatEventDate(
        event.precision.cut(event.date) ?? event.date!,
        event.precision,
        locale,
      );
      at = DateTime.tryParse(event.date!.padRight(10, '-01').substring(0, 10));
    } else if (f.added != null) {
      final day = fileDay(context, f.added!);
      heading = label(context, 'Added $day', '$day 추가');
      at = f.added;
    } else {
      heading = label(context, 'No date', '날짜 없음');
      at = null;
    }
    final group = groups[heading];
    groups[heading] = (
      heading: heading,
      sortAt: group?.sortAt ?? at,
      files: [...?group?.files, f],
    );
  }
  return groups.values.toList()..sort((a, b) {
    if (a.sortAt == null) return 1;
    if (b.sortAt == null) return -1;
    return b.sortAt!.compareTo(a.sortAt!);
  });
}
