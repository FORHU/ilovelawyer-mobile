import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_view.dart';

CanvasNode dot(String key) => CanvasNode(
  key: key,
  label: key,
  size: 8,
  group: 0,
  kind: CanvasNodeKind.document,
);

Widget host(Widget child) => MaterialApp(
  theme: ThemeData(extensions: const [Brand.light]),
  home: Scaffold(body: SizedBox(width: 400, height: 400, child: child)),
);

void main() {
  test("fades names in as dots grow, sooner with more text shown", () {
    expect(labelThreshold(0.5), 4);
    expect(labelOpacity(2, 0.5), 0);
    expect(labelOpacity(4, 0.5), 0.25);
    expect(labelOpacity(7, 0.5), 1);
    expect(labelOpacity(3, 1), greaterThan(labelOpacity(3, 0.5)));
  });

  test(
    'grows dots with the square root of the zoom, never so big neighbours touch',
    () {
      expect(dotRadius(8, 1), 4);
      expect(dotRadius(8, 4), 8);
      expect(dotRadius(8, 4, pitchPixels: 10), minDotRadius);
      expect(dotRadius(8, 4, pitchPixels: 16), 5);
      expect(dotRadius(1, 0.2), minDotRadius);
    },
  );

  test('picks the nearest dot within reach of a tap', () {
    final screen = {'a': const Offset(10, 10), 'b': const Offset(40, 10)};
    expect(nearestDot(screen, const Offset(30, 12)), 'b');
    expect(nearestDot(screen, const Offset(200, 200)), isNull);
  });

  test('fits the graph, zooms about a point within its limits, and pans', () {
    final view = GraphViewport();
    view.fit(const Rect.fromLTRB(-10, -10, 10, 10), const Size(248, 248));
    expect(view.scale, 10);
    expect(view.toScreen(0, 0), const Offset(124, 124));
    view.zoomBy(2, const Offset(124, 124));
    expect(view.zoom, 2);
    expect(view.toScreen(0, 0), const Offset(124, 124));
    view.zoomBy(100, Offset.zero);
    expect(view.zoom, maxZoom);
    view.zoomBy(0.0001, Offset.zero);
    expect(view.zoom, closeTo(minZoom, 1e-9));
    view.panBy(const Offset(5, 0));
    expect(
      view.toGraph(view.toScreen(1, 1)),
      offsetMoreOrLessEquals(const Offset(1, 1)),
    );
  });

  testWidgets('fits on first layout, keeps the zoom after, and reports taps', (
    tester,
  ) async {
    final view = GraphViewport();
    final taps = <String?>[];
    final graph = CanvasGraph(
      [dot('a'), dot('b')],
      const [CanvasEdge('a|b', 'a', 'b', 0.5)],
    );
    Widget canvas(String? selected) => host(
      GraphCanvas(
        graph: graph,
        positions: const {'a': Offset(-10, 0), 'b': Offset(10, 0)},
        viewport: view,
        selected: selected,
        groups: const [
          GraphGroupLabel(
            key: 'g',
            label: 'Rent',
            color: Colors.blue,
            x: 0,
            y: 0,
            width: 20,
            height: 4,
          ),
        ],
        onTapDot: taps.add,
      ),
    );
    await tester.pumpWidget(canvas(null));
    await tester.pump();
    expect(view.fitted, isTrue);
    view.zoomBy(2, view.toScreen(-10, 0));
    final scale = view.scale;

    final a = view.toScreen(-10, 0);
    await tester.tapAt(tester.getTopLeft(find.byType(GraphCanvas)) + a);
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps.last, 'a');

    // Opening a sheet rebuilds the canvas with a pick: the zoom stays where it was.
    await tester.pumpWidget(canvas('a'));
    await tester.pump();
    expect(view.scale, scale);

    await tester.tapAt(
      tester.getTopLeft(find.byType(GraphCanvas)) + const Offset(5, 395),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps.last, isNull);
  });

  group('moving dots (Phase 6)', () {
    setUp(() => GraphCanvas.moves = true);
    tearDown(() => GraphCanvas.moves = false);

    final graph = CanvasGraph([
      dot('a'),
      dot('b'),
      dot('c'),
      dot('d'),
    ], const []);
    const spread = {
      'a': Offset(-10, 0),
      'b': Offset(10, 0),
      'c': Offset(0, 10),
      'd': Offset(0, -10),
    };
    GraphPulsePainter? pulse(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<GraphPulsePainter>()
        .firstOrNull;
    GraphPainter painter(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<GraphPainter>()
        .single;

    testWidgets(
      'need and new dots move on a layer of their own; faded and seen dots stay still',
      (tester) async {
        final view = GraphViewport();
        Widget canvas(Map<String, String> status, {bool still = false}) => host(
          MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: GraphCanvas(
              graph: graph,
              positions: spread,
              viewport: view,
              statusOf: status,
              dimmed: const {'d'},
            ),
          ),
        );
        const status = {'a': 'need', 'b': 'new', 'c': 'seen', 'd': 'need'};
        await tester.pumpWidget(canvas(status));
        await tester.pump();
        final layer = pulse(tester)!;
        expect(layer.marks(const Size(400, 400)).map((m) => m.$3), [
          'need',
          'new',
        ]);
        final before = layer.beat.value;
        await tester.pump(const Duration(milliseconds: 600));
        expect(layer.beat.value, isNot(before));

        // Nothing needs the client or is new: no beat, no layer.
        await tester.pumpWidget(canvas(const {'a': 'seen', 'b': 'seen'}));
        expect(pulse(tester), isNull);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Reduce motion holds every dot still.
        await tester.pumpWidget(canvas(status, still: true));
        expect(pulse(tester), isNull);

        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('dots slide to another grouping and its names fade in', (
      tester,
    ) async {
      final view = GraphViewport();
      Widget canvas(Map<String, Offset> positions) =>
          host(GraphCanvas(graph: graph, positions: positions, viewport: view));
      await tester.pumpWidget(canvas(spread));
      await tester.pump();
      final was = view.toScreen(-10, 0);

      const regrouped = {
        'a': Offset(10, 10),
        'b': Offset(-10, -10),
        'c': Offset(0, 10),
        'd': Offset(0, -10),
      };
      await tester.pumpWidget(canvas(regrouped));
      await tester.pump(const Duration(milliseconds: 200));
      final slide = painter(tester).slide!;
      expect(slide.t, inExclusiveRange(0, 1));
      final to = view.toScreen(10, 10);
      final now = slide.at('a', to);
      expect((now - was).distance, greaterThan(0));
      expect((now - to).distance, greaterThan(0));
      expect(
        (now - was).distance + (now - to).distance,
        closeTo((to - was).distance, 0.01),
      );

      await tester.pump(regroupDuration);
      expect(slide.t, 1);
      expect(slide.at('a', to), to);

      // Still: the dots jump.
      GraphCanvas.moves = false;
      await tester.pumpWidget(canvas(spread));
      expect(painter(tester).slide, isNull);
    });
  });
}
