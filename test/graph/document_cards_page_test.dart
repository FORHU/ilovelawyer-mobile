import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_card.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

// The Graph tab's document cards (Task 13): from 150% zoom each file shows as a card with a
// preview, the picked one at any zoom, and only cards on screen fetch their previews.

FakeCase notes() => FakeCase()
  ..graph = graphJson(
    [
      node('d1', 'Notes.txt', mimeType: 'text/plain', pageRank: 0.9),
      node('d2', 'Lease.pdf', mimeType: 'application/pdf', pageCount: 3),
    ],
    edges: [edge('l1', 'd1', 'd2')],
  )
  ..files = {
    'd1': Uint8List.fromList(utf8.encode('Boiler broke on 3 November.')),
  };

GraphCanvas canvas(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

List<String> previewCalls(FakeCase fake) =>
    fake.calls.where((c) => c.endsWith('/url')).toList();

/// Zooms the graph in to [zoom] about the canvas's middle.
Future<void> zoomTo(WidgetTester tester, double zoom) async {
  final viewport = canvas(tester).viewport;
  viewport.zoomBy(zoom / viewport.zoom, viewport.room.center(Offset.zero));
  await tester.pump();
}

/// Where a document's card is on the screen while cards show.
Offset cardCentre(WidgetTester tester, String key) {
  final c = canvas(tester);
  final layout = layoutCards(
    positions: c.positions,
    files: c.cards!.keys.toSet(),
    fitScale: c.viewport.fitScale,
    groups: c.cardGroups,
    sizeOf: (id) => c.graph.nodes.firstWhere((n) => n.key == id).size,
  );
  final at = layout.at[key]!;
  return tester.getTopLeft(find.byType(GraphCanvas)) +
      c.viewport.toScreen(at.dx, at.dy);
}

void main() {
  testWidgets("each file's card says its type, pages, day and links", (
    tester,
  ) async {
    await tester.pumpWidget(app(notes()));
    await settle(tester);
    final cards = canvas(tester).cards!;
    expect(cards.keys, unorderedEquals(['d1', 'd2']));
    expect(cards['d2']!.name, 'Lease.pdf');
    expect(cards['d2']!.facts, 'PDF · 3 pages · Dec 1, 2026');
    expect(cards['d2']!.links, '1 link');
  });

  testWidgets('zoomed out, no preview is fetched', (tester) async {
    final fake = notes();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    expect(cardsShown(canvas(tester).viewport.zoom), isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(previewCalls(fake), isEmpty);
  });

  testWidgets('from 150% zoom, cards show and fetch their previews once', (
    tester,
  ) async {
    final fake = notes();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await zoomTo(tester, 1.6);
    await tester.pump(const Duration(milliseconds: 50));
    // The PDF shows its icon, so only the text file is fetched.
    expect(previewCalls(fake), ['GET /client/cases/c1/documents/d1/url']);
    await zoomTo(tester, 2.5);
    await tester.pump(const Duration(milliseconds: 50));
    expect(previewCalls(fake), hasLength(1));
  });

  testWidgets('a tap on a card picks its document', (tester) async {
    await tester.pumpWidget(app(notes()));
    await settle(tester);
    await zoomTo(tester, 1.6);
    await tester.tapAt(cardCentre(tester, 'd2'));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(canvas(tester).selected, 'd2');
  });

  testWidgets('the picked document shows its card at any zoom', (tester) async {
    final fake = notes();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    canvas(tester).onTapDot!('d1');
    await tester.pumpAndSettle();
    expect(previewCalls(fake), ['GET /client/cases/c1/documents/d1/url']);
  });

  testWidgets('a file that fails to load leaves the rest working', (
    tester,
  ) async {
    final fake = notes()..files = {};
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await zoomTo(tester, 1.6);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.byType(GraphCanvas), findsOneWidget);
  });
}
