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
}
