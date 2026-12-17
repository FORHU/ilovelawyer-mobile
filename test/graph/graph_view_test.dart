import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';
import 'package:ilovelawyer_mobile/features/graph/document_date.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_palette.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_view.dart';

import 'graph_fixtures.dart';

void main() {
  final graph = graphOf(
    [
      node(
        'a',
        'Tenancy agreement.pdf',
        community: 'g1',
        pageRank: 1,
        degree: 20,
        entities: [entity('p1', 'Mr Hughes')],
      ),
      node(
        'b',
        'Deposit receipt.pdf',
        entities: [
          entity('p1', 'Mr Hughes'),
          entity('o1', 'Kestrel Lettings', 'ORGANIZATION'),
        ],
      ),
      node('c', 'Photo of the damp.jpg'),
    ],
    edges: [
      edge('e1', 'a', 'b'),
      edge('e2', 'b', 'a', kind: 'DUPLICATE', weight: 0.9),
    ],
    communities: [
      {'id': 'g1', 'label': 'Rent', 'size': 1},
    ],
  );

  test('draws every document, one line per pair, coloured by topic', () {
    final canvas = toCanvasGraph(graph, GraphViewOptions.defaults(graph));
    expect(canvas.nodes.map((n) => n.key), ['a', 'b', 'c']);
    expect(canvas.edges.single.weight, 0.9);
    expect(canvas.nodes.first.group, 0);
    expect(canvas.nodes[1].group, -1);
    expect(canvas.nodes.first.size, nodeSize(1, 20));
    expect(nodeSize(1, 20), 5 + 9 + 3.5);
  });

  test(
    'only the kinds of link asked for, and documents with no link hidden on request',
    () {
      final canvas = toCanvasGraph(
        graph,
        const GraphViewOptions(kinds: {LinkKind.sameEvent}, hideOrphans: true),
      );
      expect(canvas.edges, isEmpty);
      expect(canvas.nodes, isEmpty);
      expect(kindsIn(graph), [LinkKind.duplicate, LinkKind.similarContent]);
    },
  );

  test(
    'adds a name as a dot of its own when two or more documents mention it',
    () {
      final canvas = toCanvasGraph(
        graph,
        GraphViewOptions(
          kinds: const {},
          entityTypes: {'PERSON', 'ORGANIZATION'},
        ),
      );
      final names = canvas.nodes
          .where((n) => n.kind == CanvasNodeKind.entity)
          .toList();
      expect(names.map((n) => n.label), ['Mr Hughes']);
      expect(isEntityKey(names.single.key), isTrue);
      expect(canvas.edges.map((e) => e.target), ['a', 'b']);
      expect(entityTypesIn(graph), ['PERSON', 'ORGANIZATION']);
    },
  );

  test(
    'searches names and the people a document names, without minding accents',
    () {
      final canvas = toCanvasGraph(graph, GraphViewOptions.defaults(graph));
      expect(searchMatches(canvas.nodes, '  '), isNull);
      expect(searchMatches(canvas.nodes, 'DEPÓSIT'), {'b'});
      expect(searchMatches(canvas.nodes, 'kestrel', namesByDocument(graph)), {
        'b',
      });
      expect(
        searchMatches(canvas.nodes, 'hughes receipt', namesByDocument(graph)),
        {'b'},
      );
      expect(foldForSearch('Ñandú Café'), 'nandu cafe');
    },
  );

  test(
    'gives groups the web colours, the eleventh starting again, none for no group',
    () {
      expect(groupColor(-1), isNull);
      expect(groupColor(0), graphPalette.first);
      expect(groupColor(10), graphPalette.first);
    },
  );

  test('finds the day a document is about', () {
    expect(
      documentDay(
        name: 'x.pdf',
        uploadedDay: '2026-12-15',
        documentDate: '2025-03-01',
        entities: const [],
      ),
      '2025-03-01',
    );
    expect(
      documentDay(
        name: 'rent-receipt-03-may-2025.pdf',
        uploadedDay: '2026-12-15',
        entities: const [],
      ),
      '2025-05-03',
    );
    expect(
      documentDay(
        name: 'IMG_0042.jpg',
        uploadedDay: '2026-12-15',
        entities: const [],
      ),
      isNull,
    );
  });
}
