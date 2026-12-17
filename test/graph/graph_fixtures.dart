import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';

typedef Json = Map<String, dynamic>;

/// A document node in the API's graph format, as the web tests build one.
Json node(
  String key,
  String name, {
  String? mimeType,
  int pageCount = 1,
  String uploadedAt = '2026-12-01T09:00:00.000Z',
  String? documentDate,
  int degree = 1,
  String? community,
  double pageRank = 0.5,
  List<Json> entities = const [],
}) => {
  'key': key,
  'attributes': {
    'name': name,
    'mimeType': mimeType,
    'pageCount': pageCount,
    'uploadedAt': uploadedAt,
    'documentDate': documentDate,
    'degree': degree,
    'community': community,
    'pageRank': pageRank,
    'entities': entities,
  },
};

Json entity(String id, String name, [String type = 'PERSON']) => {
  'id': id,
  'type': type,
  'name': name,
};

Json edge(
  String key,
  String source,
  String target, {
  String kind = 'SIMILAR_CONTENT',
  double weight = 0.5,
}) => {
  'key': key,
  'source': source,
  'target': target,
  'attributes': {
    'kind': kind,
    'weight': weight,
    'confidence': 0.8,
    'reason': 'Both are about the deposit',
    'evidence': <Json>[],
  },
};

Json graphJson(
  List<Json> nodes, {
  List<Json> edges = const [],
  List<Json> communities = const [],
  bool built = true,
  String? centerId,
}) => {
  'options': {'type': 'undirected', 'multi': true, 'allowSelfLoops': false},
  'attributes': {
    'caseId': 'c1',
    'documentCount': nodes.length,
    'linkCount': edges.length,
    'communities': communities,
    'build': built ? {'version': 1, 'finishedAt': null} : null,
    'centerId': ?centerId,
  },
  'nodes': nodes,
  'edges': edges,
};

DocumentGraph graphOf(
  List<Json> nodes, {
  List<Json> edges = const [],
  List<Json> communities = const [],
}) => DocumentGraph.from(
  graphJson(nodes, edges: edges, communities: communities),
);
