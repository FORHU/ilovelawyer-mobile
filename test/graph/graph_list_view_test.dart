import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_list_view.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

FakeCase listCase() => FakeCase()
  ..graph = graphJson(
    [
      node('d1', 'Witness note.pdf', pageRank: 0.2),
      node('d2', 'Tenancy agreement.pdf', pageRank: 0.9),
      node('d3', 'Deposit receipt.jpg', pageRank: 0.2),
    ],
    edges: [edge('l1', 'd2', 'd3', kind: 'SHARES_ENTITY')],
  )
  ..documents = [
    FakeCase.doc('d1', 'READY'),
    FakeCase.doc('d2', 'READY'),
    FakeCase.doc('d3', 'READY'),
  ]
  ..connections = {
    'd2': [
      {
        'document': {'id': 'd3', 'name': 'Deposit receipt.jpg'},
        'strength': 0.6,
        'links': [
          {
            'id': 'l1',
            'kind': 'SHARES_ENTITY',
            'evidence': [
              {'documentId': 'd3', 'quote': 'Paid', 'entity': 'Maria Santos'},
            ],
          },
        ],
      },
    ],
  };

List<String> rowNames(WidgetTester tester) => [
  for (final item in tester.widgetList<GraphListItem>(
    find.byType(GraphListItem),
  ))
    item.name,
];

void main() {
  test('lists the most important documents first, then by name', () {
    final graph = graphOf([
      node('a', 'B note', pageRank: 0.2),
      node('b', 'A note', pageRank: 0.2),
      node('c', 'Lease', pageRank: 0.8),
    ]);
    final all = listSections(graph);
    expect(all.single.label, isNull);
    expect(all.single.ids, ['c', 'b', 'a']);

    final grouped = listSections(graph, const [
      ListSection('g1', 'Notes', ['a', 'b']),
      ListSection('g2', 'Empty', ['missing']),
      ListSection('g3', 'Lease', ['c']),
    ]);
    expect(
      [for (final s in grouped) '${s.label} ${s.ids}'],
      ['Notes [b, a]', 'Lease [c]'],
    );
  });

  testWidgets('List shows the documents, each opening to its links', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      app(listCase(), openOriginal: (_, id, name) async => opened.add(id)),
    );
    await settle(tester);
    expect(find.byType(GraphCanvas), findsOneWidget);

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.byType(GraphCanvas), findsNothing);
    expect(rowNames(tester), [
      'Tenancy agreement.pdf',
      'Deposit receipt.jpg',
      'Witness note.pdf',
    ]);

    await tester.tap(find.text('Tenancy agreement.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('Both mention Maria Santos'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Open').first);
    await tester.pumpAndSettle();
    expect(opened, ['d2']);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('graph-view-mode')),
        matching: find.text('Graph'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GraphCanvas), findsOneWidget);
  });

  test('orders the list by newest, oldest, links or name', () {
    final graph = graphOf([
      node('a', 'b lease', uploadedAt: '2026-12-03T09:00:00.000Z', degree: 1),
      node('b', 'C receipt', uploadedAt: '2026-12-01T09:00:00.000Z', degree: 5),
      node('c', 'A note', uploadedAt: '2026-12-02T09:00:00.000Z', degree: 3),
      node('d', 'Hearing date', uploadedAt: '', degree: 0),
    ]);
    List<String> ids(ListOrder order) =>
        listSections(graph, null, order).single.ids;
    expect(ids(ListOrder.newest), ['a', 'c', 'b', 'd']);
    expect(ids(ListOrder.oldest), ['b', 'c', 'a', 'd']);
    expect(ids(ListOrder.links), ['b', 'c', 'a', 'd']);
    expect(ids(ListOrder.name), ['c', 'a', 'b', 'd']);
  });

  testWidgets('the Order menu reorders the list', (tester) async {
    await tester.pumpWidget(app(listCase(), groupMode: GroupMode.all));
    await settle(tester);
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.text('Order: Most important'), findsOneWidget);
    await tester.tap(find.byKey(const Key('graph-list-order')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('graph-list-order-name')));
    await tester.pumpAndSettle();
    expect(find.text('Order: A to Z'), findsOneWidget);
    expect(rowNames(tester), [
      'Deposit receipt.jpg',
      'Tenancy agreement.pdf',
      'Witness note.pdf',
    ]);
  });

  testWidgets('search narrows the list', (tester) async {
    await tester.pumpWidget(app(listCase()));
    await settle(tester);
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('graph-search')), 'receipt');
    await tester.pumpAndSettle();
    expect(rowNames(tester), ['Deposit receipt.jpg']);
    await tester.enterText(find.byKey(const Key('graph-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No documents match.'), findsOneWidget);
  });

  testWidgets('the list stands in when the graph can\'t be laid out', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        listCase(),
        groupMode: GroupMode.links,
        layout: (_) async => throw StateError('no layout'),
      ),
    );
    await settle(tester);
    expect(find.textContaining('The graph couldn’t be drawn'), findsOneWidget);
    expect(find.byKey(const Key('graph-view-mode')), findsNothing);
    expect(rowNames(tester), hasLength(3));
  });

  testWidgets('the canvas tells a screen reader its counts and the list', (
    tester,
  ) async {
    await tester.pumpWidget(app(listCase()));
    await settle(tester);
    expect(
      tester.widget<GraphCanvas>(find.byType(GraphCanvas)).semanticLabel,
      'Graph of 3 documents, 1 link. Switch to List to read them one by one.',
    );
  });
}
