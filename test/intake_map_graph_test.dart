import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_map.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_repository.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_palette.dart';
import 'package:ilovelawyer_mobile/features/graph/intake_map_graph.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A made-up intake map: a tenant, a landlord, a deposit fact, a lease document and a conflict.
Map<String, dynamic> mapJson() => {
  'nodes': [
    {'id': 'tenant', 'kind': 'person', 'label': 'Maria Santos'},
    {'id': 'landlord', 'kind': 'person', 'label': 'Landlord'},
    {'id': 'deposit', 'kind': 'fact', 'label': 'Deposit of £900'},
    {'id': 'lease', 'kind': 'document', 'label': 'Tenancy agreement'},
    {'id': 'dates', 'kind': 'conflict', 'label': 'Move-out date differs'},
  ],
  'edges': [
    {'from': 'tenant', 'to': 'deposit', 'label': 'paid'},
    {'from': 'lease', 'to': 'deposit', 'label': 'MENTIONS'},
    {'from': 'landlord', 'to': 'deposit', 'label': 'involves'},
    {'from': 'dates', 'to': 'lease', 'label': 'related'},
    {'from': 'tenant', 'to': 'nobody', 'label': 'related'},
  ],
  'sources': [
    {'nodeId': 'deposit', 'messageId': 'm1', 'quote': 'I paid £900.'},
  ],
};

class FakeApi {
  final calls = <String>[];
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    if (path == '/client/cases/c1/intake-map') return mapJson();
    if (path == '/client/cases/c1/intake-sources/m1') {
      return {'text': 'I paid £900 when I moved in.', 'documentIds': []};
    }
    throw StateError('Unexpected $method $path');
  }
}

Widget page(FakeApi api, {bool filipino = false, GraphLayout? layout}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(extensions: const [Brand.light]),
      home: ConversationMapPage(
        repo: ConversationRepository(api.request),
        documents: DocumentsRepository(
          request: api.request,
          apiOrigin: Uri.parse('https://api.example.test'),
          clientWebOrigin: () => Uri.parse('https://client.example.test'),
        ),
        caseId: 'c1',
        filipino: filipino,
        layout: layout ?? layoutIntakeMap,
      ),
    );

GraphCanvas canvasOf(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

/// Taps the dot for [key] where the canvas draws it.
Future<void> tapDot(WidgetTester tester, String key) async {
  final canvas = canvasOf(tester);
  final at = canvas.positions[key]!;
  final topLeft = tester.getTopLeft(find.byType(GraphCanvas));
  await tester.tapAt(topLeft + canvas.viewport.toScreen(at.dx, at.dy));
  // A single tap is known once the double-tap wait has passed.
  await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 10));
  await tester.pumpAndSettle();
}

void main() {
  test('the map becomes dots coloured by kind, joined by worded links', () {
    final shown = intakeCanvas(
      IntakeMap.from(mapJson()),
      Brand.light,
      (label) => label.toLowerCase(),
    );
    expect(shown.graph.nodes.map((n) => n.key), [
      'tenant',
      'landlord',
      'deposit',
      'lease',
      'dates',
    ]);
    // The link to a node the map doesn't hold is left out.
    expect(shown.graph.edges, hasLength(4));
    expect(shown.linkLabels.values, contains('mentions'));
    expect(shown.colors['tenant'], graphPalette[0]);
    expect(shown.colors['tenant'], shown.colors['landlord']);
    expect(shown.colors['dates'], Brand.light.danger);
    // The deposit, with three links, is drawn bigger than the landlord with one.
    final size = {for (final n in shown.graph.nodes) n.key: n.size};
    expect(size['deposit']!, greaterThan(size['landlord']!));
  });

  testWidgets(
    'the Case map opens as a graph, and a dot opens its links and sources',
    (tester) async {
      final api = FakeApi();
      await tester.pumpWidget(page(api));
      await tester.pumpAndSettle();

      expect(find.byType(GraphCanvas), findsOneWidget);
      expect(find.text('5 items, 4 links'), findsOneWidget);
      for (final kind in ['Person', 'Fact', 'Document', 'Conflict']) {
        expect(find.text(kind), findsOneWidget);
      }

      await tapDot(tester, 'deposit');
      expect(canvasOf(tester).selected, 'deposit');
      expect(canvasOf(tester).linkLabels!.values, contains('Mentions'));
      final sheet = find.byKey(const Key('intake-map-sheet'));
      expect(
        find.descendant(of: sheet, matching: find.text('Deposit of £900')),
        findsOneWidget,
      );
      for (final other in ['Maria Santos', 'Tenancy agreement', 'Landlord']) {
        expect(
          find.descendant(of: sheet, matching: find.text(other)),
          findsOneWidget,
        );
      }

      // Pull the sheet up so the source row shows.
      await tester.drag(
        find.descendant(of: sheet, matching: find.text('Deposit of £900')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Original message')),
      );
      await tester.pumpAndSettle();
      expect(api.calls, contains('GET /client/cases/c1/intake-sources/m1'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('I paid £900 when I moved in.'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('List shows today\'s Case map list', (tester) async {
    await tester.pumpWidget(page(FakeApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.byType(GraphCanvas), findsNothing);
    expect(find.byType(ExpansionTile), findsNWidgets(5));
  });

  testWidgets('the list stands in when the map can\'t be laid out', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(FakeApi(), layout: (_) async => throw StateError('no layout')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GraphCanvas), findsNothing);
    expect(find.byType(ExpansionTile), findsNWidgets(5));
    expect(find.byKey(const Key('intake-map-view-mode')), findsNothing);
  });

  testWidgets('the Case map speaks Filipino', (tester) async {
    await tester.pumpWidget(page(FakeApi(), filipino: true));
    await tester.pumpAndSettle();
    expect(find.text('5 bagay, 4 ugnayan'), findsOneWidget);
    expect(find.text('Tao'), findsOneWidget);
    expect(find.text('Listahan'), findsOneWidget);
  });
}
