import 'dart:math' as math;

import 'package:flutter/foundation.dart';

// The free layout ("Connections" under Group by, and a local graph), a ForceAtlas2 port with the web
// client's defaults (graphology-layout-forceatlas2 with inferSettings and graph-settings.ts's
// layoutForces): strong gravity 0.95, scaling ratio 20.5, link weight influence 1. Start points come
// from a hash of each document id, so a case opens in the same shape each time. It runs off the UI
// thread through compute (a background isolate on phones; inline on the web build).

/// The three force sliders, 0 to 1, as the web's graph settings keep them.
class LayoutForces {
  const LayoutForces({
    this.centerForce = 0.3,
    this.repelForce = 0.5,
    this.linkForce = 0.5,
  });
  final double centerForce, repelForce, linkForce;

  double get gravity => 0.05 + centerForce * 3;
  double get scalingRatio => 1 + repelForce * 39;
  double get edgeWeightInfluence => linkForce * 2;
}

/// Everything the layout needs, as plain lists so it can go to another isolate.
class LayoutInput {
  const LayoutInput({
    required this.ids,
    required this.sources,
    required this.targets,
    required this.weights,
    this.forces = const LayoutForces(),
    this.maxSteps = 600,
  });

  /// Node ids, for the seeded start points; a node is its place in this list.
  final List<String> ids;

  /// Links as places in [ids], with their weights.
  final List<int> sources, targets;
  final List<double> weights;
  final LayoutForces forces;
  final int maxSteps;
}

/// Barnes-Hut is used above this many nodes; below it every pair is worked out exactly.
const barnesHutAbove = 300;

/// Lays the graph out off the UI thread: x and y for each node, in order, in graph units.
Future<Float32List> layoutGraph(LayoutInput input) =>
    compute(runLayout, input, debugLabel: 'graph layout');

/// A 32-bit FNV-1a hash of [text], for seeded start points.
int stableHash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// The layout itself, on whichever isolate calls it.
Float32List runLayout(LayoutInput input) {
  final n = input.ids.length;
  final out = Float32List(n * 2);
  if (n == 0) return out;
  final x = Float64List(n), y = Float64List(n);
  final dx = Float64List(n), dy = Float64List(n);
  final oldDx = Float64List(n), oldDy = Float64List(n);
  final mass = Float64List(n)..fillRange(0, n, 1);
  final edges = input.sources.length;
  for (var e = 0; e < edges; e++) {
    mass[input.sources[e]] += 1;
    mass[input.targets[e]] += 1;
  }
  // Seeded start points on a disc that grows with the graph.
  final spread = math.sqrt(n) * 10;
  for (var i = 0; i < n; i++) {
    final h = stableHash(input.ids[i]);
    final angle = (h & 0xffff) / 0xffff * 2 * math.pi;
    final radius = math.sqrt(((h >> 16) & 0xffff) / 0xffff) * spread;
    x[i] = math.cos(angle) * radius;
    y[i] = math.sin(angle) * radius;
  }
  if (n == 1) return out;

  final forces = input.forces;
  final ratio = forces.scalingRatio;
  final gravity = forces.gravity;
  final influence = forces.edgeWeightInfluence;
  final slowDown = 1 + math.log(n);
  final barnesHut = n > barnesHutAbove;

  for (var step = 0; step < input.maxSteps; step++) {
    for (var i = 0; i < n; i++) {
      oldDx[i] = dx[i];
      oldDy[i] = dy[i];
      dx[i] = 0;
      dy[i] = 0;
    }

    // Repulsion: every pair pushes apart, by their masses over their distance.
    if (barnesHut) {
      final tree = _QuadTree.build(x, y, mass);
      for (var i = 0; i < n; i++) {
        tree.repel(i, x, y, mass, ratio, dx, dy);
      }
    } else {
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final xd = x[i] - x[j], yd = y[i] - y[j];
          final d2 = xd * xd + yd * yd;
          if (d2 <= 0) continue;
          final f = ratio * mass[i] * mass[j] / d2;
          dx[i] += xd * f;
          dy[i] += yd * f;
          dx[j] -= xd * f;
          dy[j] -= yd * f;
        }
      }
    }

    // Strong gravity: a pull toward the middle that grows with the distance.
    for (var i = 0; i < n; i++) {
      final f = gravity * mass[i];
      dx[i] -= x[i] * f;
      dy[i] -= y[i] * f;
    }

    // Attraction along links, by their weight.
    for (var e = 0; e < edges; e++) {
      final a = input.sources[e], b = input.targets[e];
      final w = input.weights[e];
      final f = -(influence == 0
          ? 1.0
          : (influence == 1 ? w : math.pow(w, influence).toDouble()));
      final xd = x[a] - x[b], yd = y[a] - y[b];
      dx[a] += xd * f;
      dy[a] += yd * f;
      dx[b] -= xd * f;
      dy[b] -= yd * f;
    }

    // Move, slower where a node swings back and forth.
    var moved = 0.0;
    for (var i = 0; i < n; i++) {
      final sx = oldDx[i] - dx[i], sy = oldDy[i] - dy[i];
      final swinging = mass[i] * math.sqrt(sx * sx + sy * sy);
      final factor = 1 / (1 + math.sqrt(swinging)) / slowDown;
      final mx = dx[i] * factor, my = dy[i] * factor;
      x[i] += mx;
      y[i] += my;
      moved += math.sqrt(mx * mx + my * my);
    }
    if (step > 30 && moved / n < 0.01) break;
  }

  for (var i = 0; i < n; i++) {
    final px = x[i], py = y[i];
    out[i * 2] = px.isFinite ? px : 0;
    out[i * 2 + 1] = py.isFinite ? py : 0;
  }
  return out;
}

/// A quadtree of node masses for Barnes-Hut repulsion: a far-off cell pushes as one body.
class _QuadTree {
  _QuadTree(this.cx, this.cy, this.half);
  final double cx, cy, half;
  double mass = 0, mx = 0, my = 0;
  int body = -1;
  List<_QuadTree>? children;

  static const _theta = 0.5;

  static _QuadTree build(Float64List x, Float64List y, Float64List mass) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (var i = 0; i < x.length; i++) {
      minX = math.min(minX, x[i]);
      maxX = math.max(maxX, x[i]);
      minY = math.min(minY, y[i]);
      maxY = math.max(maxY, y[i]);
    }
    final half = math.max(maxX - minX, maxY - minY) / 2 + 1;
    final root = _QuadTree((minX + maxX) / 2, (minY + maxY) / 2, half);
    for (var i = 0; i < x.length; i++) {
      root._insert(i, x, y, mass, 0);
    }
    return root;
  }

  void _insert(int i, Float64List x, Float64List y, Float64List m, int depth) {
    final total = mass + m[i];
    mx = (mx * mass + x[i] * m[i]) / total;
    my = (my * mass + y[i] * m[i]) / total;
    mass = total;
    if (children == null) {
      if (body < 0 && mass == m[i]) {
        body = i;
        return;
      }
      // Two bodies at the same point, deep down: keep them together.
      if (depth > 40) return;
      final q = half / 2;
      children = [
        _QuadTree(cx - q, cy - q, q),
        _QuadTree(cx + q, cy - q, q),
        _QuadTree(cx - q, cy + q, q),
        _QuadTree(cx + q, cy + q, q),
      ];
      if (body >= 0) {
        final old = body;
        body = -1;
        _child(x[old], y[old])._insert(old, x, y, m, depth + 1);
      }
    }
    _child(x[i], y[i])._insert(i, x, y, m, depth + 1);
  }

  _QuadTree _child(double px, double py) =>
      children![(px < cx ? 0 : 1) + (py < cy ? 0 : 2)];

  void repel(
    int i,
    Float64List x,
    Float64List y,
    Float64List m,
    double ratio,
    Float64List dx,
    Float64List dy,
  ) {
    if (mass == 0 || body == i) return;
    final xd = x[i] - mx, yd = y[i] - my;
    final d2 = xd * xd + yd * yd;
    final far =
        children == null || (half * 2) * (half * 2) < _theta * _theta * d2;
    if (far) {
      if (d2 <= 0) return;
      final f = ratio * m[i] * mass / d2;
      dx[i] += xd * f;
      dy[i] += yd * f;
      return;
    }
    for (final child in children!) {
      child.repel(i, x, y, m, ratio, dx, dy);
    }
  }
}
