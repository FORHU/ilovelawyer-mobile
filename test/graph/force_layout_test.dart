import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/force_layout.dart';

LayoutInput chain(
  int n, {
  List<(int, int)> extra = const [],
  int maxSteps = 600,
}) {
  final links = [for (var i = 0; i + 1 < n; i++) (i, i + 1), ...extra];
  return LayoutInput(
    ids: [for (var i = 0; i < n; i++) 'doc-$i'],
    sources: [for (final l in links) l.$1],
    targets: [for (final l in links) l.$2],
    weights: [for (final _ in links) 1.0],
    maxSteps: maxSteps,
  );
}

double gap(List<double> xy, int a, int b) => math.sqrt(
  math.pow(xy[a * 2] - xy[b * 2], 2) +
      math.pow(xy[a * 2 + 1] - xy[b * 2 + 1], 2),
);

void main() {
  test("uses the web's forces", () {
    const forces = LayoutForces();
    expect(forces.gravity, closeTo(0.95, 1e-9));
    expect(forces.scalingRatio, closeTo(20.5, 1e-9));
    expect(forces.edgeWeightInfluence, closeTo(1, 1e-9));
  });

  test('handles no documents and one document', () {
    expect(runLayout(chain(0)), isEmpty);
    expect(runLayout(chain(1)), hasLength(2));
  });

  test('lays a case out the same way every time', () {
    expect(runLayout(chain(12)), runLayout(chain(12)));
    expect(stableHash('doc-1'), stableHash('doc-1'));
    expect(stableHash('doc-1'), isNot(stableHash('doc-2')));
  });

  test(
    'keeps linked documents closer than unlinked ones, and every point finite',
    () {
      // Two clusters of five, joined by one link.
      final links = [
        for (var i = 0; i < 5; i++)
          for (var j = i + 1; j < 5; j++) ...[(i, j), (i + 5, j + 5)],
      ];
      final input = LayoutInput(
        ids: [for (var i = 0; i < 10; i++) 'd$i'],
        sources: [for (final l in links) l.$1, 0],
        targets: [for (final l in links) l.$2, 5],
        weights: [for (final _ in links) 1.0, 0.1],
      );
      final xy = runLayout(input);
      expect(xy.every((v) => v.isFinite), isTrue);
      var inside = 0.0, across = 0.0;
      for (var i = 1; i < 5; i++) {
        inside += gap(xy, 1, i == 1 ? 2 : i) + gap(xy, 6, i == 1 ? 7 : i + 5);
        across += gap(xy, i, i + 5);
      }
      expect(inside / 8, lessThan(across / 4));
      // No two dots on the same spot.
      for (var i = 0; i < 10; i++) {
        for (var j = i + 1; j < 10; j++) {
          expect(gap(xy, i, j), greaterThan(0.01));
        }
      }
    },
  );

  test('switches to Barnes-Hut for a big case and still settles', () {
    final xy = runLayout(chain(barnesHutAbove + 50, maxSteps: 120));
    expect(xy, hasLength((barnesHutAbove + 50) * 2));
    expect(xy.every((v) => v.isFinite), isTrue);
  });

  test('runs off the screen thread', () async {
    final xy = await layoutGraph(chain(8));
    expect(xy, runLayout(chain(8)));
  });
}
