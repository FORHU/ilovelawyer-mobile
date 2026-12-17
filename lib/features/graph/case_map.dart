import 'package:flutter/painting.dart';

import '../cases/case_repository.dart';
import 'document_graph.dart';

// The case map (ilovelawyer-api's GET /client/cases/:id/map), as the web client's lib/cases/case-map.ts:
// every document, photo, missing item and date on the case, each with a status, and the document
// graph's links. Merged into the graph the canvas already draws, so a document keeps its key (its id)
// and its sheet; a missing item or a date is a dot of its own, keyed by its map id ("missing:…",
// "date:…").

String? _text(Object? value) => value is String ? value : null;
List<String> _texts(Object? value) => [
  if (value is List) ...value.whereType<String>(),
];
List<Json> _maps(Object? value) => [
  if (value is List)
    for (final item in value.whereType<Map>()) item.cast<String, dynamic>(),
];

const _kinds = {'doc', 'photo', 'date', 'missing'};
const _statuses = {'need', 'new', 'seen', 'missing', 'none'};
const _sources = {'upload', 'email', 'intake', 'lawyer'};

class CaseMapItem {
  const CaseMapItem({
    required this.id,
    required this.kind,
    required this.title,
    this.date,
    this.addedAt,
    this.status = 'none',
    this.source = 'upload',
    this.people = const [],
    this.parts = 0,
    this.quote,
    this.documentId,
  });

  final String id;

  /// doc, photo, date or missing.
  final String kind;
  final String title;
  final String? date, addedAt;

  /// need, new, seen, missing or none.
  final String status;

  /// upload, email, intake or lawyer.
  final String source;
  final List<String> people;
  final int parts;
  final String? quote, documentId;

  bool get isDocument => kind == 'doc' || kind == 'photo';

  static CaseMapItem? from(Json json) {
    final id = _text(json['id']), kind = _text(json['kind']);
    if (id == null || kind == null || !_kinds.contains(kind)) return null;
    final status = _text(json['status']), source = _text(json['source']);
    final parts = json['parts'];
    return CaseMapItem(
      id: id,
      kind: kind,
      title: _text(json['title']) ?? '',
      date: _text(json['date']),
      addedAt: _text(json['addedAt']),
      status: _statuses.contains(status) ? status! : 'none',
      source: _sources.contains(source) ? source! : 'upload',
      people: _texts(json['people']),
      parts: parts is num ? parts.toInt() : 0,
      quote: _text(json['quote']),
      documentId: _text(json['documentId']),
    );
  }

  CaseMapItem copyWith({String? status}) => CaseMapItem(
    id: id,
    kind: kind,
    title: title,
    date: date,
    addedAt: addedAt,
    status: status ?? this.status,
    source: source,
    people: people,
    parts: parts,
    quote: quote,
    documentId: documentId,
  );
}

class CaseMapLink {
  const CaseMapLink({
    required this.id,
    required this.source,
    required this.target,
    required this.kind,
    this.weight = 0,
  });
  final String id, source, target, kind;
  final double weight;

  static CaseMapLink? from(Json json) {
    final id = _text(json['id']), source = _text(json['source']);
    final target = _text(json['target']), kind = _text(json['kind']);
    if (id == null || source == null || target == null || kind == null) {
      return null;
    }
    final weight = json['weight'];
    return CaseMapLink(
      id: id,
      source: source,
      target: target,
      kind: kind,
      weight: weight is num ? weight.toDouble() : 0,
    );
  }
}

class CaseMap {
  const CaseMap({
    required this.items,
    this.links = const [],
    this.graph = 'ready',
    this.previousVisitAt,
  });
  final List<CaseMapItem> items;
  final List<CaseMapLink> links;

  /// ready, building, disabled or error: how the case's document graph stood when the map was read.
  final String graph;
  final String? previousVisitAt;

  factory CaseMap.from(Json json) => CaseMap(
    items: [for (final i in _maps(json['items'])) ?CaseMapItem.from(i)],
    links: [for (final l in _maps(json['links'])) ?CaseMapLink.from(l)],
    graph: _text(json['graph']) ?? 'ready',
    previousVisitAt: _text(json['previousVisitAt']),
  );
}

/// Only what needs the client, and only what's dated this week; both on, an item stays only if it
/// passes both.
class MapFilters {
  const MapFilters({this.needsYou = false, this.today = false});
  final bool needsYou, today;
  bool get any => needsYou || today;
  MapFilters copyWith({bool? needsYou, bool? today}) => MapFilters(
    needsYou: needsYou ?? this.needsYou,
    today: today ?? this.today,
  );
}

/// The dot an item is on the canvas: a document by its id, anything else by its map id.
String nodeKeyOf(CaseMapItem item) => item.documentId ?? item.id;

MapItemInfo _infoOf(CaseMapItem item) => MapItemInfo(
  kind: item.kind,
  status: item.status,
  source: item.source,
  mapId: item.id,
  quote: item.quote,
  people: item.people,
);

GraphNode _nodeFrom(CaseMapItem item) => GraphNode(
  key: nodeKeyOf(item),
  name: item.title,
  mimeType: item.kind == 'photo' ? 'image/*' : null,
  pageCount: item.parts,
  uploadedAt: item.date ?? '',
  item: _infoOf(item),
);

/// The graph with every map item on it. A document the graph already has keeps its graph details
/// (topic, page rank, names) and gains the map's status; anything else comes from the map alone. With
/// no graph (graphify failing) the map's own links are drawn. Links only join dots on the map.
///
/// [onCase] is the case's documents as the case lists them now: a document the graph has, the map
/// hasn't listed yet and the case still holds is kept, without map details, until the map catches up.
DocumentGraph withMapItems(
  DocumentGraph? graph,
  CaseMap map, {
  Set<String>? onCase,
}) {
  final known = {for (final n in graph?.nodes ?? const <GraphNode>[]) n.key: n};
  final nodes = <GraphNode>[
    for (final item in map.items)
      if (item.isDocument && known[nodeKeyOf(item)] != null)
        known[nodeKeyOf(item)]!.withItem(_infoOf(item))
      else
        _nodeFrom(item),
  ];
  final listed = {for (final n in nodes) n.key};
  for (final n in graph?.nodes ?? const <GraphNode>[]) {
    if (onCase != null && onCase.contains(n.key) && !listed.contains(n.key)) {
      nodes.add(n);
    }
  }
  final onMap = {for (final n in nodes) n.key};
  String bare(String key) => key.startsWith('doc:') ? key.substring(4) : key;
  final edges = graph != null
      ? [
          for (final e in graph.edges)
            if (onMap.contains(e.source) && onMap.contains(e.target)) e,
        ]
      : [
          for (final l in map.links)
            if (LinkKind.fromWire(l.kind) case final kind?)
              if (onMap.contains(bare(l.source)) &&
                  onMap.contains(bare(l.target)))
                GraphEdge(
                  key: l.id,
                  source: bare(l.source),
                  target: bare(l.target),
                  kind: kind,
                  weight: l.weight,
                  confidence: l.weight,
                ),
        ];
  return DocumentGraph(
    nodes: nodes,
    edges: edges,
    communities: graph?.communities ?? const [],
    documentCount: nodes.length,
    linkCount: edges.length,
    built: graph?.built ?? false,
  );
}

/// Which documents the case holds, in any order: when it changes (an upload, a removal) the map is
/// read again.
String documentsSignature(Iterable<String> ids) =>
    (ids.toList()..sort()).join(',');

/// Which dots are new since the last visit, which need the client (and wear a ring), and each
/// dot's status by its key.
class MapMarks {
  const MapMarks({
    required this.fresh,
    required this.ring,
    required this.statusOf,
  });
  final Set<String> fresh, ring;
  final Map<String, String> statusOf;
}

MapMarks mapMarks(DocumentGraph graph) {
  final statusOf = {
    for (final n in graph.nodes)
      if (n.item case final item?) n.key: item.status,
  };
  Set<String> keysWith(String status) => {
    for (final e in statusOf.entries)
      if (e.value == status) e.key,
  };
  return MapMarks(
    fresh: keysWith('new'),
    ring: keysWith('need'),
    statusOf: statusOf,
  );
}

/// The marks with this visit's new items kept new. The visit is stored once the map is drawn, so a
/// later read (after an upload, say) calls them seen or none; they stay new until the page is left.
/// Need and missing outrank new, as on the API.
MapMarks keepFresh(Set<String> sticky, MapMarks marks) {
  final statusOf = Map.of(marks.statusOf);
  final fresh = Set.of(marks.fresh);
  for (final key in sticky) {
    final status = statusOf[key];
    if (status != 'seen' && status != 'none' && status != 'new') continue;
    statusOf[key] = 'new';
    fresh.add(key);
  }
  return MapMarks(fresh: fresh, ring: marks.ring, statusOf: statusOf);
}

/// The calendar day [instant] falls on for the viewer, as midnight UTC of that day. The viewer's
/// zone is [now]'s: the device's own for a local time, UTC for a UTC one (as the tests use).
DateTime viewerDay(DateTime instant, DateTime now) {
  final t = now.isUtc ? instant.toUtc() : instant.toLocal();
  return DateTime.utc(t.year, t.month, t.day);
}

DateTime? _parse(String? iso) => iso == null ? null : DateTime.tryParse(iso);

/// Monday of [now]'s week, as midnight UTC of that day.
DateTime weekStart(DateTime now) {
  final today = viewerDay(now, now);
  return today.subtract(Duration(days: today.weekday - DateTime.monday));
}

/// Days from the viewer's today to a date item's day still to come: 0 is today. Null for a past or
/// missing date, and for anything but a date. A date is a day, stored as midnight UTC.
int? daysLeft(CaseMapItem item, DateTime now) {
  final raw = item.date;
  if (item.kind != 'date' || raw == null || raw.length < 10) return null;
  final day = DateTime.tryParse('${raw.substring(0, 10)}T00:00:00Z');
  if (day == null) return null;
  final left = day.difference(viewerDay(now, now)).inDays;
  return left >= 0 ? left : null;
}

/// The dots the filters dim, by key. Needs you keeps need and missing; Today keeps what's dated
/// from Monday to Sunday of this week.
Set<String> applyMapFilters(
  List<CaseMapItem> items,
  MapFilters filters,
  DateTime now,
) {
  final dimmed = <String>{};
  if (!filters.any) return dimmed;
  final monday = weekStart(now);
  final sunday = monday.add(const Duration(days: 6));
  for (final item in items) {
    final needs = item.status == 'need' || item.status == 'missing';
    final at = _parse(item.date);
    final day = at == null ? null : viewerDay(at, now);
    final thisWeek =
        day != null && !day.isBefore(monday) && !day.isAfter(sunday);
    if ((filters.needsYou && !needs) || (filters.today && !thisWeek)) {
      dimmed.add(nodeKeyOf(item));
    }
  }
  return dimmed;
}

/// The design's status colours. New is the theme's ink, so it turns light in dark mode.
const needColor = Color(0xFFC48A00);
const seenColor = Color(0xFFB5B4AD);

/// Put in the client's reply pack: the design's green.
const packColor = Color(0xFF3F8F5A);

/// A dot's colour by its status: need, new and seen have their own; nothing to do and missing are
/// [neutral] (missing is also drawn as a dashed outline); a dot with no status keeps its group's.
Color statusColor(String? status, Color ink, Color group, [Color? neutral]) =>
    switch (status) {
      'need' => needColor,
      'new' => ink,
      'seen' => seenColor,
      'none' || 'missing' => neutral ?? group,
      _ => group,
    };
