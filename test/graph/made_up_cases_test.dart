import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_list_view.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';
import 'made_up_cases.dart';

int linkCount(FakeCase fake) => ((fake.graph as Json)['edges'] as List).length;

/// Two fingers spreading apart over the canvas, as a pinch to zoom in.
Future<void> pinchOut(WidgetTester tester) async {
  final centre = tester.getCenter(find.byType(GraphCanvas));
  final a = await tester.startGesture(centre - const Offset(20, 0));
  final b = await tester.startGesture(centre + const Offset(20, 0));
  for (var i = 1; i <= 10; i++) {
    await a.moveTo(centre - Offset(20.0 + 8 * i, 0));
    await b.moveTo(centre + Offset(20.0 + 8 * i, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pump();
}

void main() {
  testWidgets('the 25-document case shows every kind of link', (tester) async {
    final fake = madeUpCase(25);
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(find.text('25 documents, ${linkCount(fake)} links'), findsOneWidget);

    final kinds = <String>{};
    const labels = [
      'Duplicate',
      'Another version',
      'Similar',
      'Email thread',
      'Shared details',
      'Reference',
      'Same event',
    ];
    // The new contract, an inventory, the first boiler email and a damp photo between them
    // hold one link of every kind.
    for (final id in ['d2', 'd6', 'd10', 'd13']) {
      tester.widget<GraphCanvas>(find.byType(GraphCanvas)).onTapDot!(id);
      await tester.pumpAndSettle();
      for (final label in labels) {
        if (find.text(label).evaluate().isNotEmpty) kinds.add(label);
      }
      Navigator.of(tester.element(find.text('CONNECTED TO'))).pop();
      await tester.pumpAndSettle();
    }
    expect(kinds, labels.toSet());
  });

  testWidgets('the 25-document case lists every document', (tester) async {
    await tester.pumpWidget(app(madeUpCase(25)));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('graph-view-mode')),
        matching: find.text('List'),
      ),
    );
    await tester.pumpAndSettle();
    final names = <String>{};
    final list = find.byType(Scrollable).last;
    for (var i = 0; i < 30 && names.length < 25; i++) {
      names.addAll(
        tester
            .widgetList<GraphListItem>(find.byType(GraphListItem))
            .map((item) => item.name),
      );
      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(names, hasLength(25));
  });

  testWidgets('the 200-document case lays out, zooms and finds a document', (
    tester,
  ) async {
    final fake = madeUpCase(200);
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(
      find.text('200 documents, ${linkCount(fake)} links'),
      findsOneWidget,
    );

    final canvas = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
    expect(canvas.positions, hasLength(200));
    for (final p in canvas.positions.values) {
      expect(p.dx.isFinite && p.dy.isFinite, isTrue);
    }

    final before = canvas.viewport.zoom;
    await pinchOut(tester);
    expect(canvas.viewport.zoom, greaterThan(before));
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField), 'Photo of damage 196');
    await tester.pumpAndSettle();
    expect(
      tester.widget<GraphCanvas>(find.byType(GraphCanvas)).selected,
      'd197',
    );
  });

  testWidgets(
    'with the graph service off, the 200-document case still draws its map in groups',
    (tester) async {
      final fake = madeUpCase(200)
        ..graph = const ApiException(
          404,
          'Graph is off',
          code: 'GRAPHIFY_DISABLED',
        )
        ..map = {
          'items': [
            for (var i = 1; i <= 200; i++)
              {
                'id': 'doc:d$i',
                'kind': 'doc',
                'title': 'Made-up document $i',
                'documentId': 'd$i',
                'addedAt':
                    '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}T09:00:00.000Z',
                'status': i % 10 == 0 ? 'need' : 'seen',
                'source': 'upload',
                'people': <String>[],
                'parts': 1,
              },
            {
              'id': 'missing:m1',
              'kind': 'missing',
              'title': 'Made-up bank statement',
              'status': 'missing',
              'source': 'intake',
              'people': <String>[],
              'parts': 0,
            },
          ],
          'links': <Object>[],
          'graph': 'disabled',
          'previousVisitAt': null,
        };
      await tester.pumpWidget(app(fake, groupMode: GroupMode.status));
      await settle(tester);
      expect(find.text('The graph is off'), findsNothing);
      final canvas = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
      expect(canvas.graph.nodes, hasLength(201));
      // Grouped by status from the map alone: needs you, seen and missing.
      expect(canvas.groups.length, 3);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(find.byType(GraphListItem), findsWidgets);
    },
  );
}
