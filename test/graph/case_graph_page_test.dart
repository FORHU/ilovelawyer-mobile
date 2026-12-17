import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/force_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';

import 'graph_fixtures.dart';

/// A made-up case on a fake API: its graph and its documents, which a test can change.
class FakeCase {
  Object graph = graphJson(
    [
      node('d1', 'Tenancy agreement.pdf'),
      node(
        'd2',
        'Deposit receipt.jpg',
        entities: [entity('p1', 'Maria Santos')],
      ),
    ],
    edges: [edge('l1', 'd1', 'd2')],
  );
  List<Json> documents = [doc('d1', 'READY'), doc('d2', 'READY')];
  int graphCalls = 0;

  static Json doc(String id, String status) => {
    'id': id,
    'name': '$id.pdf',
    'status': status,
    'uploadedAt': '2026-12-01T09:00:00.000Z',
  };

  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/client/cases/c1/documents/graph') {
      graphCalls++;
      final g = graph;
      if (g is Exception) throw g;
      return g;
    }
    if (path == '/client/cases/c1') return {'documents': documents};
    if (path == '/client/cases/c1/documents/folders') {
      return {'folders': <String>[]};
    }
    throw StateError('Unexpected $method $path');
  }
}

Widget app(FakeCase fake, {GraphAvailability? availability}) {
  final router = GoRouter(
    initialLocation: '/cases/c1/graph',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('Home')),
      GoRoute(
        path: '/cases/:id/graph',
        builder: (_, s) => CaseGraphPage(
          caseId: s.pathParameters['id']!,
          graphs: GraphRepository(fake.request),
          documents: DocumentsRepository(
            request: fake.request,
            apiOrigin: Uri.parse('https://api.example.test'),
            clientWebOrigin: () => Uri.parse('https://client.example.test'),
          ),
          tenant: 'UK',
          availability: availability,
          layout: (input) async => runLayout(input),
          clock: () => DateTime.utc(2026, 12, 1, 9, 5),
        ),
      ),
    ],
  );
  return MaterialApp.router(
    theme: ThemeData(extensions: const [Brand.light]),
    routerConfig: router,
  );
}

/// Lets the loads, the layout and the first fit run; the orb's pulse never settles.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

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

  test('shows the Graph tab only once a graph request succeeds', () async {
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
  });
}
