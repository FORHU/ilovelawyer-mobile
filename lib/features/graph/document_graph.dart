import '../../core/network/api_client.dart';
import '../cases/case_repository.dart';

// The case's document graph, as the web client's lib/documents/graph.ts reads it from the API's
// GET /client/cases/:id/documents/graph (graphology's serialised format). Documents are nodes; a link
// says why two documents belong together. Parsed tolerantly: a link of a kind this build doesn't know
// is left out, and a missing number counts as 0.

/// Why two documents are linked. Unknown kinds from a newer graphify are skipped.
enum LinkKind {
  duplicate('DUPLICATE'),
  versionOf('VERSION_OF'),
  similarContent('SIMILAR_CONTENT'),
  sharesEntity('SHARES_ENTITY'),
  references('REFERENCES'),
  sameThread('SAME_THREAD'),
  sameEvent('SAME_EVENT');

  const LinkKind(this.wire);
  final String wire;

  static LinkKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// The kinds of name graphify finds in a document.
const entityTypes = [
  'PERSON',
  'ORGANIZATION',
  'AMOUNT',
  'DATE',
  'EVENT',
  'ADDRESS',
  'ACCOUNT_OR_ID',
  'DOCUMENT_REF',
  'LAW_OR_CLAUSE',
];

double _number(Object? value) => value is num ? value.toDouble() : 0;
int? _count(Object? value) => value is num ? value.toInt() : null;
String? _text(Object? value) => value is String ? value : null;
Json _map(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : const <String, dynamic>{};
List<Json> _maps(Object? value) => [
  if (value is List)
    for (final item in value.whereType<Map>()) item.cast<String, dynamic>(),
];

/// A name graphify found in a document.
class EntityRef {
  const EntityRef(this.id, this.type, this.name);
  final String id, type, name;

  static EntityRef? from(Json json) {
    final id = _text(json['id']), type = _text(json['type']);
    final name = _text(json['name']);
    if (id == null || type == null || name == null) return null;
    return EntityRef(id, type, name);
  }
}

/// One quote behind a link: where a shared name appears in one of the two documents.
class LinkEvidence {
  const LinkEvidence({
    required this.documentId,
    required this.quote,
    required this.entity,
    this.page,
  });
  final String documentId, quote, entity;
  final int? page;

  static LinkEvidence? from(Json json) {
    final documentId = _text(json['documentId']);
    if (documentId == null) return null;
    return LinkEvidence(
      documentId: documentId,
      quote: _text(json['quote']) ?? '',
      entity: _text(json['entity']) ?? '',
      page: _count(json['page']),
    );
  }
}

List<LinkEvidence>? _evidence(Object? value) => value is List
    ? [for (final e in _maps(value)) ?LinkEvidence.from(e)]
    : null;

/// What the case map says about a node (its kind, status and source). Absent on a local graph and
/// until the case map is merged in (Task 12).
class MapItemInfo {
  const MapItemInfo({
    required this.kind,
    required this.status,
    required this.source,
    required this.mapId,
    this.quote,
    this.people = const [],
  });

  /// doc, photo, date or missing.
  final String kind;

  /// need, new, seen, missing or none.
  final String status;

  /// upload, email, intake or lawyer.
  final String source;
  final String mapId;
  final String? quote;
  final List<String> people;
}

class GraphNode {
  const GraphNode({
    required this.key,
    required this.name,
    this.mimeType,
    this.pageCount,
    this.uploadedAt = '',
    this.documentDate,
    this.degree = 0,
    this.community,
    this.pageRank = 0,
    this.entities = const [],
    this.item,
  });

  final String key, name, uploadedAt;
  final String? mimeType, community;

  /// The day the document is about (YYYY-MM-DD), from the dates the case found in it.
  final String? documentDate;
  final int? pageCount;
  final int degree;
  final double pageRank;
  final List<EntityRef> entities;
  final MapItemInfo? item;

  static GraphNode? from(Json json) {
    final key = _text(json['key']);
    if (key == null) return null;
    final a = _map(json['attributes']);
    return GraphNode(
      key: key,
      name: _text(a['name']) ?? '',
      mimeType: _text(a['mimeType']),
      pageCount: _count(a['pageCount']),
      uploadedAt: _text(a['uploadedAt']) ?? '',
      documentDate: _text(a['documentDate']),
      degree: _count(a['degree']) ?? 0,
      community: _text(a['community']),
      pageRank: _number(a['pageRank']),
      entities: [for (final e in _maps(a['entities'])) ?EntityRef.from(e)],
    );
  }

  GraphNode withItem(MapItemInfo? item) => GraphNode(
    key: key,
    name: name,
    mimeType: mimeType,
    pageCount: pageCount,
    uploadedAt: uploadedAt,
    documentDate: documentDate,
    degree: degree,
    community: community,
    pageRank: pageRank,
    entities: entities,
    item: item,
  );
}

class GraphEdge {
  const GraphEdge({
    required this.key,
    required this.source,
    required this.target,
    required this.kind,
    this.weight = 0,
    this.confidence = 0,
    this.reason = '',
    this.evidence,
  });
  final String key, source, target, reason;
  final LinkKind kind;
  final double weight, confidence;
  final List<LinkEvidence>? evidence;

  static GraphEdge? from(Json json) {
    final a = _map(json['attributes']);
    final kind = LinkKind.fromWire(a['kind']);
    final key = _text(json['key']), source = _text(json['source']);
    final target = _text(json['target']);
    if (kind == null || key == null || source == null || target == null) {
      return null;
    }
    return GraphEdge(
      key: key,
      source: source,
      target: target,
      kind: kind,
      weight: _number(a['weight']),
      confidence: _number(a['confidence']),
      reason: _text(a['reason']) ?? '',
      evidence: _evidence(a['evidence']),
    );
  }
}

class GraphCommunity {
  const GraphCommunity(this.id, this.label, this.size);
  final String id;
  final String? label;
  final int size;
}

class DocumentGraph {
  const DocumentGraph({
    required this.nodes,
    required this.edges,
    this.communities = const [],
    this.documentCount = 0,
    this.linkCount = 0,
    this.centerId,
    this.built = false,
  });

  final List<GraphNode> nodes;
  final List<GraphEdge> edges;
  final List<GraphCommunity> communities;
  final int documentCount, linkCount;

  /// The document a local graph is drawn around.
  final String? centerId;

  /// Whether the case's first build has finished (the API's attributes.build is set).
  final bool built;

  factory DocumentGraph.from(Json json) {
    final a = _map(json['attributes']);
    final nodes = [for (final n in _maps(json['nodes'])) ?GraphNode.from(n)];
    final known = {for (final n in nodes) n.key};
    return DocumentGraph(
      nodes: nodes,
      // A link to a document this graph doesn't hold can't be drawn.
      edges: [
        for (final e in _maps(json['edges']))
          if (GraphEdge.from(e) case final edge?)
            if (known.contains(edge.source) && known.contains(edge.target))
              edge,
      ],
      communities: [
        for (final c in _maps(a['communities']))
          if (_text(c['id']) case final id?)
            GraphCommunity(id, _text(c['label']), _count(c['size']) ?? 0),
      ],
      documentCount: _count(a['documentCount']) ?? nodes.length,
      linkCount: _count(a['linkCount']) ?? 0,
      centerId: _text(a['centerId']),
      built: a['build'] is Map,
    );
  }

  DocumentGraph copyWith({List<GraphNode>? nodes, List<GraphEdge>? edges}) =>
      DocumentGraph(
        nodes: nodes ?? this.nodes,
        edges: edges ?? this.edges,
        communities: communities,
        documentCount: documentCount,
        linkCount: linkCount,
        centerId: centerId,
        built: built,
      );
}

/// One document linked to another, with every link between them.
class DocumentConnection {
  const DocumentConnection({
    required this.documentId,
    required this.name,
    required this.strength,
    required this.links,
    this.mimeType,
  });
  final String documentId, name;
  final String? mimeType;
  final double strength;
  final List<GraphEdge> links;

  static DocumentConnection? from(Json json, String from) {
    final document = _map(json['document']);
    final id = _text(document['id']);
    if (id == null) return null;
    return DocumentConnection(
      documentId: id,
      name: _text(document['name']) ?? '',
      mimeType: _text(document['mimeType']),
      strength: _number(json['strength']),
      links: [
        for (final link in _maps(json['links']))
          if (LinkKind.fromWire(link['kind']) case final kind?)
            if (_text(link['id']) case final linkId?)
              GraphEdge(
                key: linkId,
                source: from,
                target: id,
                kind: kind,
                confidence: _number(link['confidence']),
                weight: _number(json['strength']),
                reason: _text(link['reason']) ?? '',
                evidence: _evidence(link['evidence']),
              ),
      ],
    );
  }
}

/// The API answers 404 GRAPHIFY_DISABLED where the service is switched off: the tab then hides.
bool isGraphDisabled(Object error) =>
    error is ApiException && error.code == 'GRAPHIFY_DISABLED';

/// 503 GRAPHIFY_UNAVAILABLE: the service is on but can't be reached just now.
bool isGraphUnavailable(Object error) =>
    error is ApiException && error.code == 'GRAPHIFY_UNAVAILABLE';

/// The names a link's quotes are about, each once, in order.
List<String> evidenceNames(List<LinkEvidence>? evidence) => [
  ...{
    for (final e in evidence ?? const <LinkEvidence>[])
      if (e.entity.isNotEmpty) e.entity,
  },
];

/// Several links between the same two documents, drawn as one line: the strongest weight, every kind.
class MergedEdge {
  MergedEdge(this.source, this.target);
  final String source, target;
  double weight = 0;
  final List<LinkKind> kinds = [];
  final List<String> linkIds = [];
}

List<MergedEdge> mergeEdges(Iterable<GraphEdge> edges) {
  final byPair = <String, MergedEdge>{};
  for (final e in edges) {
    final ordered = e.source.compareTo(e.target) < 0;
    final source = ordered ? e.source : e.target;
    final target = ordered ? e.target : e.source;
    final merged = byPair.putIfAbsent(
      '$source|$target',
      () => MergedEdge(source, target),
    );
    if (e.weight > merged.weight) merged.weight = e.weight;
    if (!merged.kinds.contains(e.kind)) merged.kinds.add(e.kind);
    merged.linkIds.add(e.key);
  }
  return byPair.values.toList();
}
