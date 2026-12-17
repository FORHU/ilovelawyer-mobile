import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/force_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:integration_test/integration_test.dart';

import '../test/graph/graph_page_fixtures.dart';
import '../test/graph/made_up_cases.dart';

// How smooth the graph is on a real phone, with the 200-document made-up case and no network.
// Run it in profile mode on an Android phone:
//
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/graph_frames_test.dart
//
// The frame times land in build/integration_response_data.json under graph_pinch and graph_pan.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the 200-document graph lays out and moves smoothly', (
    tester,
  ) async {
    final clock = Stopwatch()..start();
    await tester.pumpWidget(app(madeUpCase(200), layout: layoutGraph));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    clock.stop();
    expect(find.byType(GraphCanvas), findsOneWidget);
    binding.reportData = {'layout_millis': clock.elapsedMilliseconds};

    final canvas = find.byType(GraphCanvas);
    await binding.watchPerformance(() async {
      for (var round = 0; round < 3; round++) {
        await _pinch(tester, canvas, spread: 120);
        await _pinch(tester, canvas, spread: -120);
      }
    }, reportKey: 'graph_pinch');
    await binding.watchPerformance(() async {
      for (var round = 0; round < 3; round++) {
        await tester.timedDrag(
          canvas,
          const Offset(-200, 120),
          const Duration(milliseconds: 600),
        );
        await tester.timedDrag(
          canvas,
          const Offset(200, -120),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
      }
    }, reportKey: 'graph_pan');

    // Most frames should fit 60 frames a second while the graph moves.
    for (final key in ['graph_pinch', 'graph_pan']) {
      final frames = binding.reportData![key] as Map<String, dynamic>;
      expect(
        frames['90th_percentile_frame_build_time_millis'],
        lessThan(16.0),
        reason: '$key build',
      );
      expect(
        frames['90th_percentile_frame_rasterizer_time_millis'],
        lessThan(16.0),
        reason: '$key raster',
      );
    }
  });
}

/// Two fingers moving apart (or together, for a negative spread) over the canvas.
Future<void> _pinch(
  WidgetTester tester,
  Finder canvas, {
  required double spread,
}) async {
  final centre = tester.getCenter(canvas);
  final start = spread > 0 ? 30.0 : 30.0 - spread;
  final a = await tester.startGesture(centre - Offset(start, 0));
  final b = await tester.startGesture(centre + Offset(start, 0));
  const steps = 30;
  for (var i = 1; i <= steps; i++) {
    final d = start + spread * i / steps;
    await a.moveTo(centre - Offset(d, 0));
    await b.moveTo(centre + Offset(d, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}
