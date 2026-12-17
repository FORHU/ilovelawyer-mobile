import 'dart:math' as math;
import 'dart:ui';

// Zoomed in, each group's documents show as cards in a few columns: the most important in the
// middle column, the rest filling outwards, the side columns set half a card lower so the cluster
// reads as one shape (the web's card-cluster.ts). All in graph units, y growing downwards.

const _maxColumns = 5;

/// Rounds of pushing clusters apart before giving up (they rarely need more than a few).
const _pushRounds = 50;

/// How many columns a group of [n] cards gets: the smallest odd number at or above √n, at most 5.
int clusterColumns(int n) {
  final root = math.max(1, math.sqrt(n).ceil());
  return math.min(_maxColumns, root.isOdd ? root : root + 1);
}

/// A group of cards: its documents, the most important first, and where its middle is.
class CardGroup {
  const CardGroup(this.key, this.ids, this.centre);
  final String key;
  final List<String> ids;
  final Offset centre;
}

Rect _boxOf(Iterable<Offset> points, Size card) {
  var left = double.infinity, top = double.infinity;
  var right = double.negativeInfinity, bottom = double.negativeInfinity;
  for (final p in points) {
    left = math.min(left, p.dx);
    right = math.max(right, p.dx);
    top = math.min(top, p.dy);
    bottom = math.max(bottom, p.dy);
  }
  return Rect.fromLTRB(
    left - card.width / 2,
    top - card.height / 2,
    right + card.width / 2,
    bottom + card.height / 2,
  );
}

/// Each card's offset from its cluster's middle, in the order given (the first is the hero).
List<Offset> _layoutCluster(int n, Size card, double gap) {
  final columns = clusterColumns(n);
  final mid = (columns - 1) ~/ 2;
  // Ties go middle-out, then left first.
  final preference = [
    mid,
    for (var i = 0; i < mid; i++) ...[mid - i - 1, mid + i + 1],
  ];
  final counts = List.filled(columns, 0);
  final offsets = <Offset>[];
  for (var i = 0; i < n; i++) {
    final column = i == 0
        ? mid
        : preference.reduce((best, c) => counts[c] < counts[best] ? c : best);
    final row = counts[column]++;
    final lowered = (column - mid).abs().isOdd ? card.height / 2 : 0.0;
    offsets.add(
      Offset(
        (column - mid) * (card.width + gap),
        row * (card.height + gap) + lowered,
      ),
    );
  }
  // Centre the cluster's own box on (0, 0).
  final centre = _boxOf(offsets, card).center;
  return [for (final p in offsets) p - centre];
}

class _Cluster {
  _Cluster(this.ids, this.offsets, this.at, this.halfW, this.halfH);
  final List<String> ids;
  final List<Offset> offsets;
  Offset at;
  final double halfW, halfH;
}

/// Where each card goes: every group as a cluster centred on its centre, then clusters that would
/// come closer than [groupGap] pushed apart. Empty groups are skipped.
Map<String, Offset> clusterCards(
  List<CardGroup> groups,
  Size card, {
  double cardGap = 0,
  double groupGap = 0,
}) {
  final clusters = [
    for (final g in groups)
      if (g.ids.isNotEmpty)
        () {
          final offsets = _layoutCluster(g.ids.length, card, cardGap);
          final box = _boxOf(offsets, card);
          return _Cluster(
            g.ids,
            offsets,
            g.centre,
            box.width / 2,
            box.height / 2,
          );
        }(),
  ];

  for (var round = 0; round < _pushRounds; round++) {
    var moved = false;
    for (var i = 0; i < clusters.length; i++) {
      for (var j = i + 1; j < clusters.length; j++) {
        final a = clusters[i], b = clusters[j];
        final dx = b.at.dx - a.at.dx, dy = b.at.dy - a.at.dy;
        // How much more room each axis needs for the two boxes to sit a group gap apart.
        final needX = a.halfW + b.halfW + groupGap - dx.abs();
        final needY = a.halfH + b.halfH + groupGap - dy.abs();
        if (needX <= 1e-9 || needY <= 1e-9) continue;
        moved = true;
        // Push along the axis that needs less; on a dead tie (same centre), sideways, the later
        // one right.
        if (needX <= needY) {
          final sign = dx >= 0 ? 1 : -1;
          a.at -= Offset(sign * needX / 2, 0);
          b.at += Offset(sign * needX / 2, 0);
        } else {
          final sign = dy > 0 ? 1 : -1;
          a.at -= Offset(0, sign * needY / 2);
          b.at += Offset(0, sign * needY / 2);
        }
      }
    }
    if (!moved) break;
  }

  return {
    for (final c in clusters)
      for (final (n, id) in c.ids.indexed) id: c.at + c.offsets[n],
  };
}

/// Each group's cards framed as one box (graph units), for the group's name over them; groups
/// with no card placed are skipped.
Map<String, Rect> clusterBoxes(
  List<CardGroup> groups,
  Map<String, Offset> positions,
  Size card,
) => {
  for (final g in groups)
    if (g.ids.any(positions.containsKey))
      g.key: _boxOf([
        for (final id in g.ids)
          if (positions[id] != null) positions[id]!,
      ], card),
};
