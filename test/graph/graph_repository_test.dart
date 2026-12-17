import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';

import 'graph_fixtures.dart';

/// A GraphRepository over a scripted API: [answers] by "METHOD path", recording each call.
class Api {
  Api(this.answers);
  final Map<String, Object?> answers;
  final calls = <(String, String, Object?)>[];
  late final repo = GraphRepository((method, path, {body}) async {
    calls.add((method, path, body));
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    return answer;
  });
}

void main() {
  test(
    'reads the case graph, keeping links between known documents of known kinds',
    () async {
      final api = Api({
        'GET /client/cases/c1/documents/graph': graphJson(
          [
            node(
              'a',
              'Tenancy.pdf',
              community: 'g1',
              entities: [entity('p1', 'Mr Hughes')],
            ),
            node('b', 'Deposit.pdf'),
          ],
          edges: [
            edge('e1', 'a', 'b'),
            edge('e2', 'a', 'gone'),
            edge('e3', 'a', 'b', kind: 'SOMETHING_NEW'),
          ],
          communities: [
            {'id': 'g1', 'label': 'Rent', 'size': 1},
          ],
        ),
      });
      final graph = await api.repo.caseGraph('c1');
      expect(graph.nodes.map((n) => n.key), ['a', 'b']);
      expect(graph.edges.map((e) => e.key), ['e1']);
      expect(graph.edges.single.kind, LinkKind.similarContent);
      expect(graph.nodes.first.entities.single.name, 'Mr Hughes');
      expect(graph.communities.single.id, 'g1');
      expect(graph.built, isTrue);
    },
  );

  test(
    "asks for a document's local graph with the depth kept to 1 to 3",
    () async {
      final api = Api({
        'GET /client/cases/c1/documents/d%201/local-graph?depth=3': graphJson([
          node('d 1', 'One'),
        ], centerId: 'd 1'),
      });
      final graph = await api.repo.localGraph('c1', 'd 1', depth: 9);
      expect(graph.centerId, 'd 1');
      expect(
        api.calls.single.$2,
        '/client/cases/c1/documents/d%201/local-graph?depth=3',
      );
    },
  );

  test("reads a document's connections, each with its links", () async {
    final api = Api({
      'GET /client/cases/c1/documents/a/connections': {
        'connections': [
          {
            'document': {
              'id': 'b',
              'name': 'Deposit.pdf',
              'mimeType': 'application/pdf',
            },
            'strength': 0.7,
            'links': [
              {
                'id': 'l1',
                'kind': 'DUPLICATE',
                'confidence': 0.9,
                'reason': 'Same file',
              },
              {'id': 'l2', 'kind': 'UNKNOWN'},
            ],
          },
          {'document': <String, dynamic>{}},
        ],
      },
    });
    final connections = await api.repo.connections('c1', 'a');
    expect(connections, hasLength(1));
    expect(connections.single.documentId, 'b');
    expect(connections.single.links.single.kind, LinkKind.duplicate);
    expect(connections.single.links.single.source, 'a');
  });

  test('hides a link for good', () async {
    final api = Api({'PATCH /client/cases/c1/document-links/l1': null});
    await api.repo.hideLink('c1', 'l1');
    expect(api.calls.single.$3, {'hidden': true});
  });

  test('tells a switched-off graph from one that is only down', () {
    final off = ApiException(404, 'off', code: 'GRAPHIFY_DISABLED');
    final down = ApiException(503, 'down', code: 'GRAPHIFY_UNAVAILABLE');
    expect(isGraphDisabled(off), isTrue);
    expect(isGraphDisabled(down), isFalse);
    expect(isGraphUnavailable(down), isTrue);
  });

  test('merges links between the same two documents into one line', () {
    final graph = graphOf(
      [node('a', 'A'), node('b', 'B')],
      edges: [
        edge('e1', 'a', 'b', weight: 0.2),
        edge('e2', 'b', 'a', kind: 'SHARES_ENTITY', weight: 0.6),
      ],
    );
    final merged = mergeEdges(graph.edges);
    expect(merged, hasLength(1));
    expect(merged.single.weight, 0.6);
    expect(merged.single.kinds, [
      LinkKind.similarContent,
      LinkKind.sharesEntity,
    ]);
    expect(merged.single.linkIds, ['e1', 'e2']);
  });
}
