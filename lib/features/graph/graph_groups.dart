import 'dart:math' as math;

import 'document_date.dart';
import 'document_graph.dart';

// "Group by" for the case graph, as the web client's lib/documents/graph-groups.ts: the documents
// sorted into groups (all together, or by file type, date, person, status, source or topic), each
// group a circle of documents, the circles side by side in rows with their names above. "links" is
// the free, force-directed layout (force_layout.dart).

enum GroupMode { all, type, date, person, status, source, links, topic }

/// The menu's first choices, as the design lists them. Status and source need the case map.
const mainGroupModes = [
  GroupMode.all,
  GroupMode.type,
  GroupMode.date,
  GroupMode.person,
  GroupMode.status,
  GroupMode.source,
];

/// Groupings that read the case map's item details: not offered on a local graph.
const mapGroupModes = [GroupMode.status, GroupMode.source];

/// Under "More" in the menu.
const moreGroupModes = [GroupMode.links, GroupMode.topic];

enum FileKind { pdf, word, sheet, image, email, audio, video, text, other }

FileKind fileKind(String? mimeType, String name) {
  final mime = mimeType ?? '';
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (mime == 'application/pdf' || ext == 'pdf') return FileKind.pdf;
  if (mime.startsWith('image/') ||
      const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'].contains(ext)) {
    return FileKind.image;
  }
  if (mime.startsWith('audio/') || const ['mp3', 'm4a', 'wav'].contains(ext)) {
    return FileKind.audio;
  }
  if (mime.startsWith('video/') || ext == 'mp4') return FileKind.video;
  if (mime == 'message/rfc822' || const ['eml', 'msg'].contains(ext)) {
    return FileKind.email;
  }
  if (mime.contains('wordprocessingml') ||
      mime == 'application/msword' ||
      const ['doc', 'docx'].contains(ext)) {
    return FileKind.word;
  }
  if (mime.contains('spreadsheetml') ||
      mime == 'application/vnd.ms-excel' ||
      const ['xls', 'xlsx', 'xlsm', 'csv'].contains(ext)) {
    return FileKind.sheet;
  }
  if (mime.startsWith('text/') || ext == 'txt') return FileKind.text;
  return FileKind.other;
}

/// What a group is, for its label; the words are the client's (graph_labels.dart, Task 8).
sealed class GroupName {
  const GroupName();
}

class AllName extends GroupName {
  const AllName();
  @override
  bool operator ==(Object other) => other is AllName;
  @override
  int get hashCode => 0;
}

class TopicName extends GroupName {
  const TopicName(this.label, this.index);
  final String? label;
  final int index;
}

class NoTopicName extends GroupName {
  const NoTopicName();
}

class FileName extends GroupName {
  const FileName(this.file);
  final FileKind file;
}

class MonthName extends GroupName {
  const MonthName(this.start);

  /// The month's first day, YYYY-MM-01.
  final String start;
  @override
  bool operator ==(Object other) => other is MonthName && other.start == start;
  @override
  int get hashCode => start.hashCode;
}

class ThisWeekName extends GroupName {
  const ThisWeekName();
}

/// Dated after this week (a hearing, a deadline).
class UpcomingName extends GroupName {
  const UpcomingName();
}

/// The oldest months together: everything before [start] (a month's first day).
class BeforeName extends GroupName {
  const BeforeName(this.start);
  final String start;
  @override
  bool operator ==(Object other) => other is BeforeName && other.start == start;
  @override
  int get hashCode => start.hashCode;
}

class StatusName extends GroupName {
  const StatusName(this.status);
  final String status;
}

class SourceName extends GroupName {
  const SourceName(this.source);
  final String source;
}

class PersonName extends GroupName {
  const PersonName(this.name);
  final String name;
  @override
  bool operator ==(Object other) => other is PersonName && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class NoPersonName extends GroupName {
  const NoPersonName();
}

class OtherPeopleName extends GroupName {
  const OtherPeopleName();
}

class DocumentGroup {
  const DocumentGroup({
    required this.key,
    required this.name,
    required this.color,
    required this.documentIds,
  });
  final String key;
  final GroupName name;

  /// Its colour's place in the palette; -1 for the grey of "no group".
  final int color;

  /// In the order they're laid out: the most important first, or the earliest by date.
  final List<String> documentIds;
}

int _byImportance(GraphNode a, GraphNode b) {
  final rank = b.pageRank.compareTo(a.pageRank);
  return rank != 0 ? rank : a.name.compareTo(b.name);
}

int _byUpload(GraphNode a, GraphNode b) {
  final up = a.uploadedAt.compareTo(b.uploadedAt);
  return up != 0 ? up : a.name.compareTo(b.name);
}

List<String> _keys(
  Iterable<GraphNode> nodes,
  int Function(GraphNode, GraphNode) order,
) => [for (final n in nodes.toList()..sort(order)) n.key];

/// No more date groups than this: the oldest months share one "Before" group.
const maxDateGroups = 12;

/// People with a group of their own; the rest share "Other people".
const maxPersonGroups = 8;

/// The calendar day an instant falls on for the viewer, as YYYY-MM-DD. The phone's own day by
/// default; tests pass a fixed offset.
typedef DayOf = String Function(DateTime instant);

String localDay(DateTime instant) => isoDay(instant.toLocal());

/// A [DayOf] for a fixed offset from UTC.
DayOf dayAtOffset(Duration offset) =>
    (instant) => isoDay(instant.toUtc().add(offset));

/// The Monday of the week [now] falls in, for the viewer, as YYYY-MM-DD.
String weekStart(DateTime now, [DayOf dayOf = localDay]) {
  final today = DateTime.parse('${dayOf(now)}T00:00:00Z');
  final back = (today.weekday + 6) % 7; // Monday 0 … Sunday 6
  return isoDay(today.subtract(Duration(days: back)));
}

String _monthOf(String day) => '${day.substring(0, 7)}-01';

List<DocumentGroup> _byTopic(DocumentGraph graph) {
  final groups = [
    for (final (index, c) in graph.communities.indexed)
      DocumentGroup(
        key: 'topic:${c.id}',
        name: TopicName(c.label, index),
        color: index,
        documentIds: _keys(
          graph.nodes.where((n) => n.community == c.id),
          _byImportance,
        ),
      ),
  ];
  final known = {for (final c in graph.communities) c.id};
  groups.add(
    DocumentGroup(
      key: 'topic:none',
      name: const NoTopicName(),
      color: -1,
      documentIds: _keys(
        graph.nodes.where(
          (n) => n.community == null || !known.contains(n.community),
        ),
        _byImportance,
      ),
    ),
  );
  return groups;
}

List<DocumentGroup> _byType(List<GraphNode> nodes) => [
  for (final (i, file) in FileKind.values.indexed)
    DocumentGroup(
      key: 'file:${file.name}',
      name: FileName(file),
      color: file == FileKind.other ? -1 : i,
      documentIds: _keys(
        nodes.where((n) => fileKind(n.mimeType, n.name) == file),
        _byImportance,
      ),
    ),
];

/// The day a document goes under By date: the day it's about, else the day it was uploaded.
String? _dayOfNode(GraphNode n, DayOf dayOf) {
  final uploaded = DateTime.tryParse(n.uploadedAt);
  final uploadedDay = uploaded == null ? null : dayOf(uploaded);
  final own = documentDay(
    name: n.name,
    uploadedDay: uploadedDay,
    documentDate: n.documentDate,
    entities: [for (final e in n.entities) (type: e.type, name: e.name)],
  );
  return own ?? uploadedDay;
}

/// By month, oldest first, then this week, then anything dated later. Past 12 groups the oldest
/// months share a "Before" group. A document with no date at all goes in the oldest group.
List<DocumentGroup> _byDate(List<GraphNode> nodes, DateTime now, DayOf dayOf) {
  final monday = weekStart(now, dayOf);
  final days = {for (final n in nodes) n.key: _dayOfNode(n, dayOf)};
  final undated = [
    for (final n in nodes)
      if (days[n.key] == null) n,
  ];
  final dated = [
    for (final n in nodes)
      if (days[n.key] != null) n,
  ];
  String dayOfN(GraphNode n) => days[n.key]!;
  final sunday = isoDay(
    DateTime.parse('${monday}T00:00:00Z').add(const Duration(days: 6)),
  );
  final upcoming = [
    for (final n in dated)
      if (dayOfN(n).compareTo(sunday) > 0) n,
  ];
  final thisWeek = [
    for (final n in dated)
      if (dayOfN(n).compareTo(monday) >= 0 && dayOfN(n).compareTo(sunday) <= 0)
        n,
  ];
  final earlier = [
    for (final n in dated)
      if (dayOfN(n).compareTo(monday) < 0) n,
  ];
  final months = {for (final n in earlier) _monthOf(dayOfN(n))}.toList()
    ..sort();
  final room =
      maxDateGroups - (thisWeek.isEmpty ? 0 : 1) - (upcoming.isEmpty ? 0 : 1);
  final kept = months.length > room
      ? months.sublist(months.length - (room - 1))
      : months;
  final groups = <(String, GroupName, List<GraphNode>)>[];
  if (kept.length < months.length) {
    groups.add((
      'date:before',
      BeforeName(kept.first),
      [
        for (final n in earlier)
          if (_monthOf(dayOfN(n)).compareTo(kept.first) < 0) n,
      ],
    ));
  }
  for (final start in kept) {
    groups.add((
      'date:$start',
      MonthName(start),
      [
        for (final n in earlier)
          if (_monthOf(dayOfN(n)) == start) n,
      ],
    ));
  }
  if (thisWeek.isNotEmpty) {
    groups.add(('date:thisWeek', const ThisWeekName(), thisWeek));
  }
  if (upcoming.isNotEmpty) {
    groups.add(('date:upcoming', const UpcomingName(), upcoming));
  }
  if (undated.isNotEmpty) {
    if (groups.isNotEmpty) {
      groups.first.$3.addAll(undated);
    } else {
      groups.add(('date:none', const AllName(), undated));
    }
  }
  return [
    for (final (i, g) in groups.indexed)
      DocumentGroup(
        key: g.$1,
        name: g.$2,
        color: i,
        documentIds: _keys(g.$3, _byUpload),
      ),
  ];
}

/// Each document goes with the person it names who appears across the case the most, leaving out
/// someone named in nearly every document (most often the client). Organisations stand in for a
/// document that names no person.
List<DocumentGroup> _byPerson(List<GraphNode> nodes) {
  final reach = <String, ({String name, int documents})>{};
  for (final n in nodes) {
    final named = {
      for (final e in n.entities)
        if (e.type == 'PERSON' || e.type == 'ORGANIZATION') e.id: e,
    };
    for (final e in named.values) {
      final entry = reach[e.id];
      reach[e.id] = (name: e.name, documents: (entry?.documents ?? 0) + 1);
    }
  }
  bool everywhere(String id) =>
      nodes.length >= 4 && (reach[id]?.documents ?? 0) >= nodes.length * 0.8;
  String? pick(GraphNode n) {
    for (final type in const ['PERSON', 'ORGANIZATION']) {
      final named = [
        for (final e in n.entities)
          if (e.type == type) e,
      ];
      final telling = [
        for (final e in named)
          if (!everywhere(e.id)) e,
      ];
      final choices = telling.isNotEmpty ? telling : named;
      if (choices.isEmpty) continue;
      return choices.reduce((best, e) {
        final a = reach[e.id]!.documents, b = reach[best.id]!.documents;
        return a > b || (a == b && e.name.compareTo(best.name) < 0) ? e : best;
      }).id;
    }
    return null;
  }

  final members = <String, List<GraphNode>>{};
  final nobody = <GraphNode>[];
  for (final n in nodes) {
    final id = pick(n);
    if (id == null) {
      nobody.add(n);
    } else {
      members.putIfAbsent(id, () => []).add(n);
    }
  }
  final ranked = members.entries.toList()
    ..sort((a, b) {
      final size = b.value.length.compareTo(a.value.length);
      return size != 0
          ? size
          : reach[a.key]!.name.compareTo(reach[b.key]!.name);
    });
  final own = ranked.take(maxPersonGroups).toList();
  final rest = [for (final e in ranked.skip(maxPersonGroups)) ...e.value];
  return [
    for (final (i, e) in own.indexed)
      DocumentGroup(
        key: 'person:${e.key}',
        name: PersonName(reach[e.key]!.name),
        color: i,
        documentIds: _keys(e.value, _byImportance),
      ),
    DocumentGroup(
      key: 'person:others',
      name: const OtherPeopleName(),
      color: -1,
      documentIds: _keys(rest, _byImportance),
    ),
    DocumentGroup(
      key: 'person:none',
      name: const NoPersonName(),
      color: -1,
      documentIds: _keys(nobody, _byImportance),
    ),
  ];
}

const _statuses = ['need', 'new', 'seen', 'missing', 'none'];
const _sources = ['upload', 'email', 'intake', 'lawyer'];

/// By the case map's status: what needs the client first. A node with no map details has none.
List<DocumentGroup> _byStatus(List<GraphNode> nodes) => [
  for (final (i, status) in _statuses.indexed)
    DocumentGroup(
      key: 'status:$status',
      name: StatusName(status),
      color: status == 'none' ? -1 : i,
      documentIds: _keys(
        nodes.where((n) => (n.item?.status ?? 'none') == status),
        _byImportance,
      ),
    ),
];

/// By where an item came from; a node with no map details counts as an upload.
List<DocumentGroup> _bySource(List<GraphNode> nodes) => [
  for (final (i, source) in _sources.indexed)
    DocumentGroup(
      key: 'source:$source',
      name: SourceName(source),
      color: i,
      documentIds: _keys(
        nodes.where((n) => (n.item?.source ?? 'upload') == source),
        _byImportance,
      ),
    ),
];

/// The graph's documents in groups, empty groups left out. [mode] is any but [GroupMode.links].
List<DocumentGroup> groupDocuments(
  DocumentGraph graph,
  GroupMode mode, {
  DateTime? now,
  DayOf dayOf = localDay,
}) {
  final nodes = graph.nodes;
  final groups = switch (mode) {
    GroupMode.all || GroupMode.links => [
      DocumentGroup(
        key: 'all',
        name: const AllName(),
        color: 0,
        documentIds: _keys(nodes, _byImportance),
      ),
    ],
    GroupMode.topic => _byTopic(graph),
    GroupMode.type => _byType(nodes),
    GroupMode.date => _byDate(nodes, now ?? DateTime.now(), dayOf),
    GroupMode.status => _byStatus(nodes),
    GroupMode.source => _bySource(nodes),
    GroupMode.person => _byPerson(nodes),
  };
  return [
    for (final g in groups)
      if (g.documentIds.isNotEmpty) g,
  ];
}

// ---- Layout --------------------------------------------------------------------------------

/// The distance between two neighbouring documents in a group, in graph units.
const spacing = 1.0;

class GraphPoint {
  const GraphPoint(this.x, this.y);
  final double x, y;
}

class GroupBox {
  const GroupBox(this.key, this.x, this.y, this.width, this.height);
  final String key;

  /// Its centre and size (a circle's bounding square), in graph units; y grows downwards, as
  /// Flutter draws.
  final double x, y, width, height;
}

class GraphFrame {
  const GraphFrame(this.width, this.height);
  final double width, height;
}

class Arrangement {
  const Arrangement(this.positions, this.boxes, {this.frame, this.pitch});
  final Map<String, GraphPoint> positions;
  final List<GroupBox> boxes;

  /// Spaced for a screen: everything drawn, the names over the groups included, in graph units,
  /// centred on the origin.
  final GraphFrame? frame;

  /// How far apart neighbouring documents in a group are, in graph units.
  final double? pitch;
}

/// The screen room the groups are spaced for, in logical pixels: the part of the stage the controls
/// leave clear, each group's name pill width, and the pill's height, gap and how far a dot draws past
/// its centre.
class RowRoom {
  const RowRoom({
    required this.width,
    required this.height,
    required this.labelWidths,
    required this.labelHeight,
    required this.gap,
    required this.dotReach,
    this.rows,
  });
  final double width, height, labelHeight, gap, dotReach;
  final Map<String, double> labelWidths;

  /// How many rows the groups go in; null picks the number that draws them biggest. By date's
  /// timeline keeps them in one.
  final int? rows;
}

/// Neighbouring dots in a group sit at least this far apart on screen: a dot across, both ways,
/// and a gap.
double dotPitch(RowRoom room) => room.dotReach * 2 + room.gap;

class _Disc {
  _Disc(this.key, this.documentIds, this.points, this.radius);
  final String key;
  final List<String> documentIds;
  final List<GraphPoint> points;
  final double radius;
}

/// n points packed in a circle on a hexagonal grid, nearest the middle first, and the circle's
/// radius.
({List<GraphPoint> points, double radius}) discPoints(int n) {
  if (n <= 0) return (points: const <GraphPoint>[], radius: 0.0);
  final rowHeight = spacing * math.sqrt(3) / 2;
  final reach = math.sqrt(n).ceil() + 1;
  final candidates = <(double, double, double, double)>[];
  for (var row = -reach; row <= reach; row++) {
    for (var col = -reach; col <= reach; col++) {
      final x = (col + (row.isOdd ? 0.5 : 0)) * spacing;
      final y = row * rowHeight;
      candidates.add((x, y, math.sqrt(x * x + y * y), math.atan2(y, x)));
    }
  }
  // Nearest first; on the same ring, clockwise from the top, so the circle fills evenly.
  double turn(double a) => (a - math.pi / 2 + 4 * math.pi) % (2 * math.pi);
  candidates.sort((p, q) {
    final d = p.$3 - q.$3;
    if (d.abs() > 1e-9) return d < 0 ? -1 : 1;
    return turn(p.$4).compareTo(turn(q.$4));
  });
  final points = [
    for (final c in candidates.take(n)) GraphPoint(c.$1 + 0.0, c.$2 + 0.0),
  ];
  final far = points
      .map((p) => math.sqrt(p.x * p.x + p.y * p.y))
      .reduce(math.max);
  return (points: points, radius: far + spacing / 2);
}

/// The discs in [rowCount] rows, in order, filled evenly: the first rows take any extra.
List<List<T>> _splitRows<T>(List<T> discs, int rowCount) {
  final rows = <List<T>>[];
  var at = 0;
  for (var r = 0; r < rowCount; r++) {
    final size = ((discs.length - at) / (rowCount - r)).ceil();
    rows.add(discs.sublist(at, at + size));
    at += size;
  }
  return rows;
}

/// Room between two groups side by side, and between two rows, in graph units.
const _columnGap = spacing * 3;
const _rowGap = spacing * 4;

/// The shape the groups aim for, width over height, when no screen room is given.
const _rowAspect = 3.0;

/// Each group as a circle of documents, the first (most important) in the middle, the circles side
/// by side in the groups' order, left to right, with room above each for its name. Many groups wrap
/// onto more rows, top to bottom. With [room], spaced so every name fits over its group on that
/// screen.
Arrangement arrangeGroups(
  List<({String key, List<String> documentIds})> groups, [
  RowRoom? room,
]) {
  final discs = [
    for (final g in groups)
      () {
        final disc = discPoints(g.documentIds.length);
        return _Disc(g.key, g.documentIds, disc.points, disc.radius);
      }(),
  ];
  final positions = <String, GraphPoint>{};
  if (discs.isEmpty) return Arrangement(positions, const []);
  if (room != null && room.width > 0 && room.height > 0) {
    return _arrangeForRoom(discs, room);
  }

  double rowWidth(List<_Disc> row) =>
      row.fold(0.0, (sum, d) => sum + d.radius * 2) +
      _columnGap * (row.length - 1);
  double rowHeight(List<_Disc> row) =>
      row.map((d) => d.radius * 2).reduce(math.max);
  double width(List<List<_Disc>> rows) => rows.map(rowWidth).reduce(math.max);
  double height(List<List<_Disc>> rows) =>
      rows.fold(0.0, (sum, row) => sum + rowHeight(row) + _rowGap);

  var rows = _splitRows(discs, 1);
  var best = double.infinity;
  for (var count = 1; count <= discs.length; count++) {
    final candidate = _splitRows(discs, count);
    final score = math.max(width(candidate) / _rowAspect, height(candidate));
    if (score < best - 1e-9) {
      best = score;
      rows = candidate;
    }
  }

  // The first row at the top (y grows downwards). Each row centred across, the whole centred on
  // the origin.
  final boxes = <GroupBox>[];
  var top = -height(rows) / 2;
  for (final row in rows) {
    final h = rowHeight(row);
    final cy = top + _rowGap / 2 + h / 2;
    var x = -rowWidth(row) / 2;
    for (final disc in row) {
      final cx = x + disc.radius;
      for (final (n, id) in disc.documentIds.indexed) {
        positions[id] = GraphPoint(
          cx + disc.points[n].x,
          cy + disc.points[n].y,
        );
      }
      boxes.add(GroupBox(disc.key, cx, cy, disc.radius * 2, disc.radius * 2));
      x += disc.radius * 2 + _columnGap;
    }
    top += h + _rowGap;
  }
  return Arrangement(positions, boxes);
}

/// Rows spaced for a screen. Zoomed out, the dots keep their size on screen while the groups shrink,
/// so a group spreads its documents out to keep a gap between neighbours: the full gap where the
/// room allows it, less where it doesn't, and none only when even that can't fit every name.
Arrangement _arrangeForRoom(List<_Disc> discs, RowRoom room) {
  final full = dotPitch(room);
  for (final share in const [1.0, 0.75, 0.5, 0.35]) {
    final spaced = _arrangeWithPitch(discs, room, full * share);
    if (spaced.fitted) return spaced.arrangement;
  }
  return _arrangeWithPitch(discs, room, 0).arrangement;
}

({Arrangement arrangement, bool fitted}) _arrangeWithPitch(
  List<_Disc> discs,
  RowRoom room,
  double pitch,
) {
  final gap = room.gap, dotReach = room.dotReach;
  final columnGap = gap * 3, rowGap = gap * 3;
  // A row's band for its names, over its circles.
  final band = room.labelHeight + gap;
  double spreadAt(double scale) => math.max(1, pitch / (scale * spacing));
  double circle(_Disc d, double scale) =>
      d.radius * 2 * scale * spreadAt(scale);
  double label(_Disc d) => room.labelWidths[d.key] ?? 0;
  double slot(_Disc d, double scale) =>
      math.max(circle(d, scale) + dotReach * 2, label(d));
  double rowHeight(List<_Disc> row, double scale) =>
      band + row.map((d) => circle(d, scale)).reduce(math.max) + dotReach * 2;
  double rowWidth(List<_Disc> row, double scale) =>
      row.fold(0.0, (sum, d) => sum + slot(d, scale)) +
      columnGap * (row.length - 1);
  double widthAt(List<List<_Disc>> rows, double scale) =>
      rows.map((row) => rowWidth(row, scale)).reduce(math.max);
  double heightAt(List<List<_Disc>> rows, double scale) =>
      rows.fold(0.0, (sum, row) => sum + rowHeight(row, scale)) +
      rowGap * (rows.length - 1);
  bool fits(List<List<_Disc>> rows, double scale) =>
      widthAt(rows, scale) <= room.width &&
      heightAt(rows, scale) <= room.height;

  var rows = _splitRows(discs, 1);
  var scale = double.negativeInfinity;
  // When no number of rows fits every name, the one that overflows the room least.
  var overflow = double.infinity;
  const tiny = 1e-6;
  final counts = room.rows != null
      ? [room.rows!.clamp(1, discs.length)]
      : [for (var count = 1; count <= discs.length; count++) count];
  for (final count in counts) {
    final candidate = _splitRows(discs, count);
    if (!fits(candidate, tiny)) {
      final over = math.max(
        widthAt(candidate, tiny) / room.width,
        heightAt(candidate, tiny) / room.height,
      );
      if (scale == double.negativeInfinity && over < overflow) {
        overflow = over;
        rows = candidate;
      }
      continue;
    }
    var low = tiny;
    var high = 1.0;
    while (fits(candidate, high) && high < 1e6) {
      high *= 2;
    }
    for (var i = 0; i < 50; i++) {
      final mid = (low + high) / 2;
      if (fits(candidate, mid)) {
        low = mid;
      } else {
        high = mid;
      }
    }
    // Fewer rows unless more let the groups draw clearly bigger.
    if (low > scale * 1.02) {
      scale = low;
      rows = candidate;
    }
  }
  final fitted = scale != double.negativeInfinity;
  // Nothing fits: space the circles as if the names were as small as they can be, and let the fit
  // shrink it.
  if (!fitted) scale = 1;

  final positions = <String, GraphPoint>{};
  final boxes = <GroupBox>[];
  final spread = spreadAt(scale);
  final width = widthAt(rows, scale) / scale;
  final height = heightAt(rows, scale) / scale;
  var top = -height / 2;
  for (final row in rows) {
    final rowUnits = rowHeight(row, scale) / scale;
    final circles = rowUnits - band / scale;
    final cy = top + band / scale + circles / 2;
    var x = -rowWidth(row, scale) / scale / 2;
    for (final disc in row) {
      final cx = x + slot(disc, scale) / scale / 2;
      for (final (n, id) in disc.documentIds.indexed) {
        positions[id] = GraphPoint(
          cx + disc.points[n].x * spread,
          cy + disc.points[n].y * spread,
        );
      }
      boxes.add(
        GroupBox(
          disc.key,
          cx,
          cy,
          disc.radius * 2 * spread,
          disc.radius * 2 * spread,
        ),
      );
      x += (slot(disc, scale) + columnGap) / scale;
    }
    top += rowUnits + rowGap / scale;
  }
  return (
    arrangement: Arrangement(
      positions,
      boxes,
      frame: GraphFrame(width, height),
      pitch: spacing * spread,
    ),
    fitted: fitted,
  );
}
