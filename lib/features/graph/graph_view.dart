import 'dart:math' as math;

import 'document_graph.dart';

// What the canvas draws, worked out from the API's graph and the viewer's choices, as the web client's
// lib/documents/graph-view.ts: which kinds of link to show, whether to hide documents with no link,
// and which kinds of name to add as dots of their own.

const entityKeyPrefix = 'entity:';

/// The kinds of link, in the order the filter lists them.
const linkKindOrder = [
  LinkKind.duplicate,
  LinkKind.versionOf,
  LinkKind.similarContent,
  LinkKind.sameThread,
  LinkKind.sharesEntity,
  LinkKind.references,
  LinkKind.sameEvent,
];

/// A name dot links documents only when at least this many mention it.
const minEntityDocuments = 2;

class GraphViewOptions {
  const GraphViewOptions({
    required this.kinds,
    this.hideOrphans = false,
    this.entityTypes = const {},
  });

  /// Kinds of link to draw; a kind not listed is hidden.
  final Set<LinkKind> kinds;

  /// Leave out documents with no link left to draw.
  final bool hideOrphans;

  /// Kinds of name drawn as dots, joined to the documents that mention them.
  final Set<String> entityTypes;

  factory GraphViewOptions.defaults([DocumentGraph? graph]) => GraphViewOptions(
    kinds: graph == null ? linkKindOrder.toSet() : kindsIn(graph).toSet(),
  );
}

enum CanvasNodeKind { document, entity }

class CanvasNode {
  const CanvasNode({
    required this.key,
    required this.label,
    required this.size,
    required this.group,
    required this.kind,
    this.pages = 0,
  });
  final String key, label;
  final double size;

  /// The document's group, by its place in the palette; -1 for none (and for every name dot).
  final int group;
  final CanvasNodeKind kind;

  /// A document's pages (0 when unknown); each past the first gets a small dot.
  final int pages;
}

class CanvasEdge {
  const CanvasEdge(this.key, this.source, this.target, this.weight);
  final String key, source, target;
  final double weight;
}

class CanvasGraph {
  const CanvasGraph(this.nodes, this.edges);
  final List<CanvasNode> nodes;
  final List<CanvasEdge> edges;
}

/// Bigger for documents that matter more to the case (PageRank) and that link to more others.
double nodeSize(double pageRank, int degree) =>
    5 + 9 * pageRank.clamp(0.0, 1.0) + math.min(degree, 10) * 0.35;

String entityKey(String entityId) => '$entityKeyPrefix$entityId';
bool isEntityKey(String key) => key.startsWith(entityKeyPrefix);

List<LinkKind> kindsIn(DocumentGraph graph) {
  final present = {for (final e in graph.edges) e.kind};
  return [
    for (final k in linkKindOrder)
      if (present.contains(k)) k,
  ];
}

List<String> entityTypesIn(DocumentGraph graph) {
  final present = {
    for (final n in graph.nodes)
      for (final e in n.entities) e.type,
  };
  return [
    for (final t in entityTypes)
      if (present.contains(t)) t,
  ];
}

/// One name and the documents (in this graph) that mention it.
class EntityInGraph {
  EntityInGraph(this.id, this.type, this.name);
  final String id, type, name;
  final List<String> documentIds = [];
}

Map<String, EntityInGraph> entitiesOf(DocumentGraph graph) {
  final byId = <String, EntityInGraph>{};
  for (final node in graph.nodes) {
    for (final e in node.entities) {
      final entry = byId.putIfAbsent(
        e.id,
        () => EntityInGraph(e.id, e.type, e.name),
      );
      if (!entry.documentIds.contains(node.key)) {
        entry.documentIds.add(node.key);
      }
    }
  }
  return byId;
}

CanvasGraph toCanvasGraph(DocumentGraph graph, GraphViewOptions options) {
  final groupIndex = {for (final (i, c) in graph.communities.indexed) c.id: i};
  final edges = <CanvasEdge>[
    for (final e in mergeEdges(
      graph.edges.where((e) => options.kinds.contains(e.kind)),
    ))
      CanvasEdge(
        '${e.source}|${e.target}',
        e.source,
        e.target,
        math.max(0.05, e.weight),
      ),
  ];

  final entityNodes = <CanvasNode>[];
  if (options.entityTypes.isNotEmpty) {
    for (final entity in entitiesOf(graph).values) {
      if (!options.entityTypes.contains(entity.type) ||
          entity.documentIds.length < minEntityDocuments) {
        continue;
      }
      final key = entityKey(entity.id);
      entityNodes.add(
        CanvasNode(
          key: key,
          label: entity.name,
          size: 3 + math.min(entity.documentIds.length, 8) * 0.5,
          group: -1,
          kind: CanvasNodeKind.entity,
        ),
      );
      for (final id in entity.documentIds) {
        edges.add(CanvasEdge('$key|$id', key, id, 0.3));
      }
    }
  }

  final linked = {
    for (final e in edges) ...[e.source, e.target],
  };
  final documentNodes = [
    for (final n in graph.nodes)
      // A local graph's centre always stays, even when every one of its links is filtered out.
      if (!options.hideOrphans ||
          linked.contains(n.key) ||
          n.key == graph.centerId)
        CanvasNode(
          key: n.key,
          label: n.name,
          size: nodeSize(n.pageRank, n.degree),
          group: n.community == null ? -1 : (groupIndex[n.community] ?? -1),
          kind: CanvasNodeKind.document,
          pages: n.pageCount ?? 0,
        ),
  ];
  return CanvasGraph([...documentNodes, ...entityNodes], edges);
}

/// Lower case, with accents taken off the common Latin letters, for the search.
String foldForSearch(String text) {
  const from = 'àáâãäåāăąçćčďèéêëēėęěìíîïīįłñńňòóôõöøōőřśšşťùúûüūůűųýÿźżž';
  const to = 'aaaaaaaaaccdeeeeeeeeiiiiiilnnnoooooooorsssstuuuuuuuuyyzzz';
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final at = from.indexOf(ch);
    out.write(at >= 0 ? to[at] : ch);
  }
  return out.toString();
}

/// Dots where every word of [query] is in the dot's name or in the names [alsoNamed] gives it;
/// null for an empty query.
Set<String>? searchMatches(
  List<CanvasNode> nodes,
  String query, [
  Map<String, List<String>>? alsoNamed,
]) {
  final words = foldForSearch(
    query,
  ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return null;
  return {
    for (final n in nodes)
      if (words.every(
        foldForSearch([n.label, ...?alsoNamed?[n.key]].join(' ')).contains,
      ))
        n.key,
  };
}

/// The people and organisations each document names, for the search.
Map<String, List<String>> namesByDocument(DocumentGraph graph) => {
  for (final n in graph.nodes)
    n.key: [
      ...{
        for (final e in n.entities)
          if (e.type == 'PERSON' || e.type == 'ORGANIZATION') e.name,
      },
    ],
};
