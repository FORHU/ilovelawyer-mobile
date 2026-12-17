import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/card_cluster.dart';

// Ported from the web's card-cluster tests; y grows downwards here, so "lowered" means a larger y.

const card = Size(1, 1.2);
const cardGap = 0.1, groupGap = 0.25;

Rect box(List<String> ids, Map<String, Offset> at) {
  final xs = ids.map((id) => at[id]!.dx), ys = ids.map((id) => at[id]!.dy);
  return Rect.fromLTRB(
    xs.reduce((a, b) => a < b ? a : b) - card.width / 2,
    ys.reduce((a, b) => a < b ? a : b) - card.height / 2,
    xs.reduce((a, b) => a > b ? a : b) + card.width / 2,
    ys.reduce((a, b) => a > b ? a : b) + card.height / 2,
  );
}

Map<String, Offset> cluster(List<CardGroup> groups) =>
    clusterCards(groups, card, cardGap: cardGap, groupGap: groupGap);

void main() {
  test(
    'columns: the smallest odd count at or above the square root, at most 5',
    () {
      expect([1, 2, 3, 4, 9, 10, 25, 26, 200].map(clusterColumns), [
        1,
        3,
        3,
        3,
        3,
        5,
        5,
        5,
        5,
      ]);
    },
  );

  test("a lone card sits on the group's centre", () {
    final at = cluster([
      const CardGroup('g', ['a'], Offset(3, -2)),
    ]);
    expect(at['a'], const Offset(3, -2));
  });

  test(
    'the first card takes the middle column, then left before right, side columns lowered',
    () {
      final at = cluster([
        const CardGroup('g', ['hero', 'b', 'c'], Offset.zero),
      ]);
      final hero = at['hero']!, b = at['b']!, c = at['c']!;
      expect(b.dx, closeTo(hero.dx - 1.1, 1e-9));
      expect(c.dx, closeTo(hero.dx + 1.1, 1e-9));
      expect(b.dy, closeTo(hero.dy + 0.6, 1e-9));
      expect(c.dy, closeTo(hero.dy + 0.6, 1e-9));
    },
  );

  test("the cluster's box is centred on the group's centre", () {
    const ids = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
    final at = cluster([const CardGroup('g', ids, Offset(10, 5))]);
    final b = box(ids, at);
    expect(b.center.dx, closeTo(10, 1e-9));
    expect(b.center.dy, closeTo(5, 1e-9));
  });

  test('no two cards of a big group sit on top of each other', () {
    final ids = [for (var i = 0; i < 40; i++) 'd$i'];
    final at = cluster([CardGroup('g', ids, Offset.zero)]);
    final points = [for (final id in ids) at[id]!];
    for (var i = 0; i < points.length; i++) {
      for (var j = i + 1; j < points.length; j++) {
        final apart =
            (points[i].dx - points[j].dx).abs() >= card.width ||
            (points[i].dy - points[j].dy).abs() >= card.height;
        expect(apart, isTrue);
      }
    }
    expect({for (final p in points) p.dx.toStringAsFixed(3)}, hasLength(5));
  });

  test('overlapping groups are pushed apart by at least the group gap', () {
    final one = [for (var i = 0; i < 6; i++) 'a$i'];
    final two = [for (var i = 0; i < 6; i++) 'b$i'];
    final at = cluster([
      CardGroup('one', one, Offset.zero),
      CardGroup('two', two, const Offset(0.5, 0)),
    ]);
    final p = box(one, at), q = box(two, at);
    final apart = [
      q.left - p.right,
      p.left - q.right,
      q.top - p.bottom,
      p.top - q.bottom,
    ].reduce((a, b) => a > b ? a : b);
    expect(apart, greaterThanOrEqualTo(groupGap - 1e-6));
  });

  test('cards on the same spot are pushed sideways, the later one right', () {
    final at = cluster([
      const CardGroup('x', ['x'], Offset.zero),
      const CardGroup('y', ['y'], Offset.zero),
    ]);
    expect(at['y']!.dx, greaterThan(at['x']!.dx));
    expect(at['y']!.dx - at['x']!.dx, closeTo(card.width + groupGap, 1e-9));
  });

  test('empty groups are skipped', () {
    expect(cluster([const CardGroup('g', [], Offset.zero)]), isEmpty);
  });

  test(
    "each group's cards are framed as one box, groups with none placed skipped",
    () {
      final boxes = clusterBoxes(
        const [
          CardGroup('g', ['a', 'b'], Offset.zero),
          CardGroup('empty', ['zz'], Offset.zero),
        ],
        {'a': Offset.zero, 'b': const Offset(1.1, 0.6)},
        card,
      );
      expect(boxes.keys, ['g']);
      final g = boxes['g']!;
      expect(g.center.dx, closeTo(0.55, 1e-9));
      expect(g.center.dy, closeTo(0.3, 1e-9));
      expect(g.width, closeTo(2.1, 1e-9));
      expect(g.height, closeTo(1.8, 1e-9));
    },
  );
}
