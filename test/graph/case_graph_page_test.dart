import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

void main() {
  testWidgets('opens on the orb, then shows the graph and its count', (
    tester,
  ) async {
    final fake = FakeCase();
    await tester.pumpWidget(app(fake));
    expect(find.text('Reading your case'), findsOneWidget);
    await settle(tester);
    expect(find.text('Reading your case'), findsNothing);
    expect(find.byType(GraphCanvas), findsOneWidget);
    expect(find.text('2 documents, 1 link'), findsOneWidget);
    final state = tester.state<CaseGraphPageState>(find.byType(CaseGraphPage));
    expect(state.polling, isFalse);
  });

  testWidgets('search lights the matches and picks the first', (tester) async {
    await tester.pumpWidget(app(FakeCase()));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('graph-search')), 'maria');
    await tester.pump();
    var canvas = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
    expect(canvas.matches, {'d2'});
    expect(canvas.selected, 'd2');

    await tester.enterText(find.byKey(const Key('graph-search')), 'nothing');
    await tester.pump();
    canvas = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
    expect(canvas.matches, isEmpty);

    await tester.enterText(find.byKey(const Key('graph-search')), '');
    await tester.pump();
    canvas = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
    expect(canvas.matches, isNull);
    expect(canvas.selected, isNull);
  });

  testWidgets('asks again every 4 seconds while building, then stops', (
    tester,
  ) async {
    final fake = FakeCase()
      ..documents = [FakeCase.doc('d1', 'READY'), FakeCase.doc('d2', 'PENDING')]
      ..graph = graphJson([node('d1', 'Tenancy agreement.pdf')], built: false);
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(find.text('Reading documents (1 of 2)'), findsOneWidget);
    final state = tester.state<CaseGraphPageState>(find.byType(CaseGraphPage));
    expect(state.polling, isTrue);
    expect(fake.graphCalls, 1);

    fake
      ..documents = [FakeCase.doc('d1', 'READY'), FakeCase.doc('d2', 'READY')]
      ..graph = graphJson(
        [
          node('d1', 'Tenancy agreement.pdf'),
          node('d2', 'Deposit receipt.jpg'),
        ],
        edges: [edge('l1', 'd1', 'd2')],
      );
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(fake.graphCalls, 2);
    expect(find.textContaining('Reading documents'), findsNothing);
    expect(find.text('2 documents, 1 link'), findsOneWidget);
    expect(state.polling, isFalse);
  });

  testWidgets('stops asking when the screen closes', (tester) async {
    final fake = FakeCase()
      ..documents = [FakeCase.doc('d1', 'PENDING')]
      ..graph = graphJson(const [], built: false);
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(fake.graphCalls, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
    expect(fake.graphCalls, 1);
  });

  testWidgets('a case with no documents offers Add proof', (tester) async {
    final fake = FakeCase()
      ..documents = []
      ..graph = graphJson(const []);
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(find.text('No documents yet'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Add proof'), findsOneWidget);
  });

  testWidgets('a failed load offers Try again', (tester) async {
    final fake = FakeCase()
      ..graph = const ApiException(500, 'Something went wrong');
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(find.text('We couldn’t load the graph'), findsOneWidget);

    fake.graph = graphJson(
      [node('d1', 'Tenancy agreement.pdf'), node('d2', 'Deposit receipt.jpg')],
      edges: [edge('l1', 'd1', 'd2')],
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    await settle(tester);
    expect(find.text('2 documents, 1 link'), findsOneWidget);
  });

  testWidgets('says so when the graph is switched off, and hides the tab', (
    tester,
  ) async {
    final fake = FakeCase()
      ..graph = const ApiException(
        404,
        'Graph is off',
        code: 'GRAPHIFY_DISABLED',
      );
    final tabs = GraphAvailability(GraphRepository(fake.request));
    await tester.pumpWidget(app(fake, availability: tabs));
    await settle(tester);
    expect(find.text('The graph is off'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(tabs.shows('c1'), isFalse);
  });

  test('hides the Graph tab only where the graph is switched off', () async {
    final fake = FakeCase();
    final tabs = GraphAvailability(GraphRepository(fake.request));
    var changes = 0;
    tabs.addListener(() => changes++);
    expect(tabs.shows('c1'), isFalse);
    expect(tabs.shows('c1'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(tabs.shows('c1'), isTrue);
    expect(changes, 1);
    expect(fake.graphCalls, 1);

    final off = FakeCase()
      ..graph = const ApiException(
        404,
        'Graph is off',
        code: 'GRAPHIFY_DISABLED',
      );
    final offTabs = GraphAvailability(GraphRepository(off.request));
    expect(offTabs.shows('c1'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(offTabs.shows('c1'), isFalse);
    expect(off.graphCalls, 1);

    // A graph that fails for any other reason keeps the tab, as on the web.
    final down = FakeCase()..graph = Exception('graph down');
    final downTabs = GraphAvailability(GraphRepository(down.request));
    expect(downTabs.shows('c1'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(downTabs.shows('c1'), isTrue);
  });
}
