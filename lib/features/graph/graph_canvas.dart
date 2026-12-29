import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'card_cluster.dart';
import 'case_map.dart';
import 'date_layout.dart';
import 'document_card.dart';
import 'graph_legend.dart';
import 'graph_palette.dart';
import 'graph_view.dart';
import 'thumb_cache.dart';

// The case graph, drawn on one canvas: every document (and name dot) as a dot, links as lines and,
// when grouped, each group's name over its circle. Dots and words keep their size on screen while
// the graph zooms, as the web's sigma map does, and names fade in as the graph is zoomed in.

/// Neighbouring dots in a group keep at least this many logical pixels between them.
const dotGap = 6.0;

/// The smallest a dot is drawn, in logical pixels, however far the graph is zoomed out.
const minDotRadius = 2.0;

/// A tap picks the nearest dot within this many logical pixels.
const tapReach = 24.0;

/// How far the graph zooms in and out, against the scale that fits it on the screen.
const minZoom = 0.2, maxZoom = 6.0;

/// How long the dots take to slide to their places in another grouping, and how they ease there
/// (the prototype's map: 0.85 s on cubic-bezier(.2,.8,.2,1)).
const regroupDuration = Duration(milliseconds: 850);
const regroupCurve = Cubic(0.2, 0.8, 0.2, 1);

/// One beat of the moving dots: a need dot's ring spreads and fades, a new dot's glow breathes.
const pulsePeriod = Duration(milliseconds: 2400);

/// The dots that stay bright: the picked one and its neighbours, or the search matches; null when
/// they all do.
Set<String>? litDots(
  CanvasGraph graph,
  String? selected,
  Set<String>? matches,
) {
  if (selected != null) {
    return {
      selected,
      for (final e in graph.edges)
        if (e.source == selected)
          e.target
        else if (e.target == selected)
          e.source,
    };
  }
  return matches;
}

/// The dots on their way to another grouping: where each was on screen when it set off, and how
/// far along it is (0 to 1, eased).
class GraphSlide {
  GraphSlide(this.from, this.progress);
  final Map<String, Offset> from;
  final Animation<double> progress;

  /// How far along, 1 once arrived.
  double get t => progress.value;

  /// Where [key] is drawn now, on its way to [to] (screen).
  Offset at(String key, Offset to) {
    final start = from[key];
    final done = t;
    return start == null || done >= 1 ? to : Offset.lerp(start, to, done)!;
  }
}

/// The settings that change how the graph is drawn, 0 to 1 except [nodeSize] and [linkThickness]
/// (the web's graph settings).
class GraphLook {
  const GraphLook({
    this.nodeSize = 1,
    this.linkThickness = 1,
    this.textFade = 0.5,
  });
  final double nodeSize, linkThickness, textFade;
}

/// A name drawn over a group's circle; its centre and size in graph units, y down.
class GraphGroupLabel {
  const GraphGroupLabel({
    required this.key,
    required this.label,
    required this.color,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });
  final String key, label;
  final Color color;
  final double x, y, width, height;
}

/// The dot size, past which a document's name starts to show (sigma's label threshold).
double labelThreshold(double textFade) => 1 + (1 - textFade) * 6;

/// How strongly a name shows, 0 to 1, for a dot drawn [radius] pixels across.
double labelOpacity(double radius, double textFade) =>
    ((radius - labelThreshold(textFade)) / 4 + 0.25).clamp(0.0, 1.0);

/// How big a dot is drawn at [zoom] (against the fitted scale): it grows with the square root of
/// the zoom, as sigma's dots do, and never so big that neighbours in a group touch.
double dotRadius(
  double size,
  double zoom, {
  double nodeScale = 1,
  double? pitchPixels,
}) {
  var r = size * nodeScale * 0.5 * math.sqrt(zoom);
  if (pitchPixels != null) r = math.min(r, (pitchPixels - dotGap) / 2);
  return math.max(r, minDotRadius);
}

/// The key of the dot nearest [point] within [reach], or null.
String? nearestDot(
  Map<String, Offset> screen,
  Offset point, {
  double reach = tapReach,
}) {
  String? best;
  var bestDistance = reach;
  screen.forEach((key, at) {
    final d = (at - point).distance;
    if (d <= bestDistance) {
      bestDistance = d;
      best = key;
    }
  });
  return best;
}

/// The scale and shift from graph units to screen pixels: screen = graph * scale + offset. It
/// stays put while the screen around it changes (a sheet opening, the phone turning), and only
/// [fit] moves it back to show the whole graph.
class GraphViewport extends ChangeNotifier {
  double _scale = 1, _fitScale = 1;
  Offset _offset = Offset.zero;
  bool _fitted = false;

  /// The canvas's size when it was last drawn.
  Size room = Size.zero;

  double get scale => _scale;
  Offset get offset => _offset;

  /// The scale against the one that fits the whole graph; 1 right after [fit].
  double get zoom => _scale / _fitScale;

  /// The scale that fits the whole graph on the screen.
  double get fitScale => _fitScale;
  bool get fitted => _fitted;

  /// What the next fit frames in place of the whole graph, and how far in it may zoom for it.
  Rect? _focus;
  double _focusZoom = 1;

  /// What the last fit showed whole, in graph units.
  Rect? _bounds;

  /// Fit again on the next layout, as after the dots have moved. With [focus] (graph units), the
  /// fit still sets the zoom's range from the whole graph but frames [focus], zooming in at most
  /// [maxZoom]: By date opens on this week.
  void refit({Rect? focus, double maxZoom = 1}) {
    _fitted = false;
    _focus = focus;
    _focusZoom = maxZoom;
  }

  Offset toScreen(double x, double y) =>
      Offset(x * _scale + _offset.dx, y * _scale + _offset.dy);
  Offset toGraph(Offset screen) => (screen - _offset) / _scale;

  /// The scale that shows all of [bounds] inside [size], with [margin] pixels round it.
  static double _scaleFor(Rect bounds, Size size, double margin) {
    final w = math.max(bounds.width, 1e-6), h = math.max(bounds.height, 1e-6);
    return math.min(
      (size.width - margin * 2).clamp(1.0, double.infinity) / w,
      (size.height - margin * 2).clamp(1.0, double.infinity) / h,
    );
  }

  /// Shows all of [bounds] (graph units) inside [size], with [margin] pixels round it; or, after
  /// [refit] with a focus, that focus.
  void fit(Rect bounds, Size size, {double margin = 24}) {
    if (size.isEmpty) return;
    final s = _scaleFor(bounds, size, margin);
    _fitScale = s;
    _bounds = bounds;
    _fitted = true;
    final focus = _focus;
    _focus = null;
    if (focus != null) {
      _show(focus, size, margin, _focusZoom);
      return;
    }
    _scale = s;
    _offset = Offset(size.width / 2, size.height / 2) - bounds.center * s;
    notifyListeners();
  }

  /// Frames [focus] in [size], zoomed between the whole graph's fit and [maxZoom] times it.
  void _show(Rect focus, Size size, double margin, double maxZoom) {
    final want = _scaleFor(focus, size, margin);
    _scale = want.clamp(
      _fitScale,
      _fitScale * math.min(maxZoom, GraphViewport.maxZoomLimit),
    );
    _offset = Offset(size.width / 2, size.height / 2) - focus.center * _scale;
    notifyListeners();
  }

  /// The furthest a frame zooms in: the canvas's own limit.
  static const maxZoomLimit = maxZoom;

  /// Frames [focus] (graph units) now, zooming in at most [maxZoom] times the whole graph's fit.
  void frame(Rect focus, {double maxZoom = 2.6, double margin = 24}) {
    if (room.isEmpty || !_fitted) return;
    _show(focus, room, margin, maxZoom);
  }

  /// Shows the whole graph again, as the last fit did.
  void fitWhole() {
    final bounds = _bounds;
    if (bounds == null || room.isEmpty) return;
    _focus = null;
    fit(bounds, room);
  }

  /// Zooms by [factor] about the middle of the canvas: the zoom buttons.
  void zoomStep(double factor) {
    if (room.isEmpty) return;
    zoomBy(factor, Offset(room.width / 2, room.height / 2));
  }

  /// Zooms by [factor] about the screen point [focal], within [minZoom] to [maxZoom].
  void zoomBy(double factor, Offset focal) {
    final next = (_scale * factor).clamp(
      _fitScale * minZoom,
      _fitScale * maxZoom,
    );
    if (next == _scale) return;
    final at = toGraph(focal);
    _scale = next;
    _offset = focal - at * _scale;
    notifyListeners();
  }

  /// Moves the graph point [at] to the middle of the canvas, zooming in to at least [zoom].
  void centerOn(Offset at, {double zoom = 1}) {
    if (room.isEmpty) return;
    _scale = math.max(
      _scale,
      (_fitScale * zoom).clamp(_fitScale * minZoom, _fitScale * maxZoom),
    );
    _offset = Offset(room.width / 2, room.height / 2) - at * _scale;
    notifyListeners();
  }

  void panBy(Offset delta) {
    if (delta == Offset.zero) return;
    _offset += delta;
    notifyListeners();
  }
}

/// The bounds of every dot (and group box) in graph units.
Rect graphBounds(
  Map<String, Offset> positions, [
  List<GraphGroupLabel> groups = const [],
]) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  void take(double x, double y) {
    minX = math.min(minX, x);
    minY = math.min(minY, y);
    maxX = math.max(maxX, x);
    maxY = math.max(maxY, y);
  }

  for (final p in positions.values) {
    take(p.dx, p.dy);
  }
  for (final g in groups) {
    take(g.x - g.width / 2, g.y - g.height / 2);
    take(g.x + g.width / 2, g.y + g.height / 2);
  }
  if (minX.isInfinite) return Rect.zero;
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

/// Where every card goes while cards show, in graph units, and its size there: a card is
/// [cardSize] on screen at [cardZoom] and grows as the graph zooms in.
class CardLayout {
  const CardLayout(this.at, this.boxes, this.card);
  final Map<String, Offset> at;

  /// Each group's cards framed as one box, for the group's name over them.
  final Map<String, Rect> boxes;
  final Size card;
}

/// Lays the cards out: grouped, each group as a cluster on its centre (the most important card in
/// the middle); otherwise each card on its own dot. Either way, clusters that overlap are pushed
/// apart.
CardLayout layoutCards({
  required Map<String, Offset> positions,
  required Set<String> files,
  required double fitScale,
  List<CardGroup>? groups,
  double Function(String id)? sizeOf,
}) {
  final unit = 1 / (fitScale * cardZoom);
  final card = Size(cardSize.width * unit, cardSize.height * unit);
  int bigFirst(String a, String b) =>
      (sizeOf?.call(b) ?? 0).compareTo(sizeOf?.call(a) ?? 0);
  final clusters =
      groups
          ?.map(
            (g) => CardGroup(
              g.key,
              [
                for (final id in g.ids)
                  if (files.contains(id) && positions.containsKey(id)) id,
              ]..sort(bigFirst),
              g.centre,
            ),
          )
          .toList() ??
      [
        for (final id in files.toList()..sort(bigFirst))
          if (positions[id] != null) CardGroup(id, [id], positions[id]!),
      ];
  final at = clusterCards(
    clusters,
    card,
    cardGap: cardGap * unit,
    groupGap: (groups == null ? cardGap : cardGroupGap) * unit,
  );
  return CardLayout(
    at,
    groups == null ? const {} : clusterBoxes(clusters, at, card),
    card,
  );
}

/// The picked document's card when the others show as dots: [cardSize] on screen, just above its
/// dot.
Rect pickedCardRect(Offset dot, double radius) => Rect.fromLTWH(
  dot.dx - cardSize.width / 2,
  dot.dy - radius - 8 - cardSize.height,
  cardSize.width,
  cardSize.height,
);

class GraphCanvas extends StatefulWidget {
  /// Whether dots move: a need dot's ring spreads, a new dot's glow breathes, and dots slide to
  /// another grouping. Off under the system's reduce-motion setting too. Tests turn it off (in
  /// test/flutter_test_config.dart) so screens with a map can settle.
  static bool moves = true;

  const GraphCanvas({
    super.key,
    required this.graph,
    required this.positions,
    required this.viewport,
    this.groups = const [],
    this.pitch,
    this.frame,
    this.selected,
    this.matches,
    this.look = const GraphLook(),
    this.colors,
    this.linkLabels,
    this.statusOf,
    this.dimmed,
    this.packed,
    this.cards,
    this.thumbs,
    this.cardGroups,
    this.timeline,
    this.todayLabel,
    this.onTapDot,
    this.onHoldDot,
    this.onHoldMove,
    this.onHoldEnd,
    this.semanticLabel,
  });

  final CanvasGraph graph;

  /// Each dot's place in graph units.
  final Map<String, Offset> positions;
  final GraphViewport viewport;

  /// The group names to draw over their circles, when grouped.
  final List<GraphGroupLabel> groups;

  /// How far apart neighbouring dots in a group are, in graph units, when grouped.
  final double? pitch;

  /// What a fit should show, in graph units; the dots' own bounds when null.
  final Rect? frame;

  /// The picked dot: it and its neighbours stay bright, the rest fade.
  final String? selected;

  /// Dots that match a search; when set, the rest fade.
  final Set<String>? matches;
  final GraphLook look;

  /// Each dot's colour by its group, when grouped; otherwise by its topic.
  final Map<String, Color>? colors;

  /// Each link's words by its key (for example "mentions"), shown on the picked dot's links.
  final Map<String, String>? linkLabels;

  /// Each dot's case map status by its key (need, new, seen, missing or none), when the map is
  /// drawn: the dot takes the status's colour, need wears a ring and missing a dashed outline.
  final Map<String, String>? statusOf;

  /// Dots the map's filters leave out: they fade.
  final Set<String>? dimmed;

  /// Items in the client's reply pack: they take the pack's green.
  final Set<String>? packed;

  /// The documents that show as cards from [cardZoom], by key, with what their cards say.
  final Map<String, CardInfo>? cards;

  /// The cards' previews.
  final ThumbCache? thumbs;

  /// When grouped, each group's documents and centre (graph units): its cards cluster there.
  final List<CardGroup>? cardGroups;

  /// By date's timeline: a line through the date groups and a gold Today mark, under the dots.
  final Timeline? timeline;

  /// The words under the Today mark.
  final String? todayLabel;

  /// A tap on a dot gives its key; a tap on empty canvas gives null.
  final ValueChanged<String?>? onTapDot;

  /// A long press on a dot or card starts dragging it: its key and where the finger is on screen.
  final void Function(String key, Offset global)? onHoldDot;

  /// Where the finger is on screen while a dot is dragged.
  final ValueChanged<Offset>? onHoldMove;

  /// The drag ends: where the finger was let go on screen, or null when it was called off.
  final ValueChanged<Offset?>? onHoldEnd;

  final String? semanticLabel;

  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas>
    with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: pulsePeriod,
  );
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: regroupDuration,
    value: 1,
  );
  late final Animation<double> _slideT = CurvedAnimation(
    parent: _slide,
    curve: regroupCurve,
  );

  /// The dots under way to their new places, or null when they're where they belong.
  GraphSlide? _sliding;

  bool get _still =>
      !GraphCanvas.moves ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// The beat runs only while some dot needs it, and motion is allowed.
  void _syncPulse() {
    final want =
        !_still &&
        (widget.statusOf?.values.any((s) => s == 'need' || s == 'new') ??
            false);
    if (want && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!want && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(GraphCanvas old) {
    super.didUpdateWidget(old);
    if (!identical(old.positions, widget.positions)) _slideFrom(old);
    _syncPulse();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// The dots moved (another grouping, or the case changed): each one that was drawn slides from
  /// where it was on screen to its new place, as the new fit settles.
  void _slideFrom(GraphCanvas old) {
    if (_still || _size.isEmpty) {
      _sliding = null;
      return;
    }
    final drawn = _drawnAt(old);
    final from = <String, Offset>{};
    var moved = false;
    for (final e in widget.positions.entries) {
      final was = drawn[e.key];
      if (was == null) continue;
      from[e.key] = was;
      final before = old.positions[e.key];
      if (!moved && before != null && (before - e.value).distance > 1e-6) {
        moved = true;
      }
    }
    if (!moved || from.isEmpty) {
      _sliding = null;
      return;
    }
    _sliding = GraphSlide(from, _slideT);
    _slide.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted && _slide.isCompleted) _sliding = null;
    });
  }

  /// Where [old]'s dots and cards were on screen, mid-slide included.
  Map<String, Offset> _drawnAt(GraphCanvas old) {
    final view = widget.viewport;
    final kept = _cardLayout;
    final cardsAt =
        old.cards != null &&
            cardsShown(view.zoom) &&
            kept != null &&
            identical(kept.positions, old.positions)
        ? kept.layout.at
        : const <String, Offset>{};
    final sliding = _sliding;
    return {
      for (final e in old.positions.entries)
        e.key: () {
          final p = cardsAt[e.key] ?? e.value;
          final to = view.toScreen(p.dx, p.dy);
          return sliding == null ? to : sliding.at(e.key, to);
        }(),
    };
  }

  double _startScale = 1;
  Offset _lastFocal = Offset.zero;
  Size _size = Size.zero;

  void _fitIfNeeded(Size size) {
    _size = size;
    widget.viewport.room = size;
    if (widget.viewport.fitted || widget.positions.isEmpty) return;
    final bounds = widget.frame ?? graphBounds(widget.positions, widget.groups);
    // After this frame: fitting notifies listeners, which must not happen during layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.viewport.fitted) return;
      widget.viewport.fit(bounds, _size);
    });
  }

  ({
    Object positions,
    Object? cards,
    Object? groups,
    double fit,
    CardLayout layout,
  })?
  _cardLayout;

  /// The cards' places, worked out again only when the dots, the cards or the fit change.
  CardLayout? _cards() {
    final cards = widget.cards;
    if (cards == null || cards.isEmpty) return null;
    final fit = widget.viewport.fitScale;
    final kept = _cardLayout;
    if (kept != null &&
        identical(kept.positions, widget.positions) &&
        identical(kept.cards, cards) &&
        identical(kept.groups, widget.cardGroups) &&
        kept.fit == fit) {
      return kept.layout;
    }
    final sizes = {for (final n in widget.graph.nodes) n.key: n.size};
    final layout = layoutCards(
      positions: widget.positions,
      files: cards.keys.toSet(),
      fitScale: fit,
      groups: widget.cardGroups,
      sizeOf: (id) => sizes[id] ?? 0,
    );
    _cardLayout = (
      positions: widget.positions,
      cards: cards,
      groups: widget.cardGroups,
      fit: fit,
      layout: layout,
    );
    return layout;
  }

  /// The dot or card under [local], or null for empty canvas.
  String? _hit(Offset local) {
    final viewport = widget.viewport;
    final cards = widget.cards;
    final showCards = cards != null && cardsShown(viewport.zoom);
    final layout = showCards ? _cards() : null;
    if (layout != null) {
      // The top card wins: cards are drawn in order, so look from the last.
      for (final e in layout.at.entries.toList().reversed) {
        final rect = Rect.fromCenter(
          center: viewport.toScreen(e.value.dx, e.value.dy),
          width: layout.card.width * viewport.scale,
          height: layout.card.height * viewport.scale,
        );
        if (rect.contains(local)) return e.key;
      }
    }
    final picked = widget.selected;
    final pickedAt = picked == null ? null : widget.positions[picked];
    if (!showCards &&
        cards != null &&
        cards.containsKey(picked) &&
        pickedAt != null) {
      final node = widget.graph.nodes.where((n) => n.key == picked).firstOrNull;
      final r = dotRadius(
        node?.size ?? 1,
        viewport.zoom,
        nodeScale: widget.look.nodeSize,
      );
      if (pickedCardRect(
        viewport.toScreen(pickedAt.dx, pickedAt.dy),
        r,
      ).contains(local)) {
        return picked;
      }
    }
    final screen = <String, Offset>{
      for (final e in widget.positions.entries)
        if (layout == null || !layout.at.containsKey(e.key))
          e.key: viewport.toScreen(e.value.dx, e.value.dy),
    };
    return nearestDot(screen, local);
  }

  /// The dot being dragged by a long press, if any.
  String? _holding;

  void _holdStart(LongPressStartDetails d) {
    final key = _hit(d.localPosition);
    if (key == null) return;
    _holding = key;
    widget.onHoldDot?.call(key, d.globalPosition);
  }

  void _holdEnd(Offset? global) {
    if (_holding == null) return;
    _holding = null;
    widget.onHoldEnd?.call(global);
  }

  @override
  Widget build(BuildContext context) {
    final brand = Brand.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _fitIfNeeded(size);
        return Semantics(
          label: widget.semanticLabel,
          container: true,
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                widget.viewport.zoomBy(
                  event.scrollDelta.dy > 0 ? 0.9 : 1 / 0.9,
                  event.localPosition,
                );
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => widget.onTapDot?.call(_hit(d.localPosition)),
              onLongPressStart: widget.onHoldDot == null ? null : _holdStart,
              onLongPressMoveUpdate: widget.onHoldDot == null
                  ? null
                  : (d) {
                      if (_holding != null) {
                        widget.onHoldMove?.call(d.globalPosition);
                      }
                    },
              onLongPressEnd: widget.onHoldDot == null
                  ? null
                  : (d) => _holdEnd(d.globalPosition),
              onLongPressCancel: widget.onHoldDot == null
                  ? null
                  : () => _holdEnd(null),
              onDoubleTapDown: (d) => _lastFocal = d.localPosition,
              onDoubleTap: () => widget.viewport.zoomBy(2, _lastFocal),
              onScaleStart: (d) {
                _startScale = widget.viewport.scale;
                _lastFocal = d.localFocalPoint;
              },
              onScaleUpdate: (d) {
                widget.viewport.panBy(d.localFocalPoint - _lastFocal);
                _lastFocal = d.localFocalPoint;
                if (d.pointerCount > 1) {
                  widget.viewport.zoomBy(
                    _startScale * d.scale / widget.viewport.scale,
                    d.localFocalPoint,
                  );
                }
              },
              child: Stack(
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: size,
                      painter: GraphPainter(
                        graph: widget.graph,
                        positions: widget.positions,
                        viewport: widget.viewport,
                        groups: widget.groups,
                        pitch: widget.pitch,
                        selected: widget.selected,
                        matches: widget.matches,
                        look: widget.look,
                        colors: widget.colors,
                        linkLabels: widget.linkLabels,
                        statusOf: widget.statusOf,
                        dimmed: widget.dimmed,
                        packed: widget.packed,
                        cards: widget.cards,
                        thumbs: widget.thumbs,
                        cardLayout: _cards,
                        timeline: widget.timeline,
                        todayLabel: widget.todayLabel,
                        slide: _sliding,
                        slideProgress: _slideT,
                        brand: brand,
                        textDirection: Directionality.of(context),
                      ),
                    ),
                  ),
                  // The moving rings and glows on a layer of their own, so the beat repaints
                  // only them and not the whole map.
                  if (_pulse.isAnimating)
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: size,
                          painter: GraphPulsePainter(
                            graph: widget.graph,
                            positions: widget.positions,
                            viewport: widget.viewport,
                            statusOf: widget.statusOf!,
                            lit: litDots(
                              widget.graph,
                              widget.selected,
                              widget.matches,
                            ),
                            dimmed: widget.dimmed,
                            look: widget.look,
                            pitch: widget.pitch,
                            cards: widget.cards,
                            cardLayout: _cards,
                            slide: _sliding,
                            slideProgress: _slideT,
                            beat: _pulse,
                            glow: brand.highlight,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class GraphPainter extends CustomPainter {
  GraphPainter({
    required this.graph,
    required this.positions,
    required this.viewport,
    required this.groups,
    required this.pitch,
    required this.selected,
    required this.matches,
    required this.look,
    this.colors,
    this.linkLabels,
    this.statusOf,
    this.dimmed,
    this.packed,
    this.cards,
    this.thumbs,
    this.cardLayout,
    this.timeline,
    this.todayLabel,
    this.slide,
    this.slideProgress,
    required this.brand,
    required this.textDirection,
  }) : super(repaint: Listenable.merge([viewport, ?thumbs, ?slideProgress]));

  final CanvasGraph graph;
  final Map<String, Offset> positions;
  final GraphViewport viewport;
  final List<GraphGroupLabel> groups;
  final double? pitch;
  final String? selected;
  final Set<String>? matches;
  final GraphLook look;
  final Map<String, Color>? colors;
  final Map<String, String>? linkLabels;
  final Map<String, String>? statusOf;
  final Set<String>? dimmed;

  /// Items in the client's reply pack: they take the pack's green.
  final Set<String>? packed;
  final Map<String, CardInfo>? cards;
  final ThumbCache? thumbs;
  final CardLayout? Function()? cardLayout;
  final Timeline? timeline;
  final String? todayLabel;

  /// The dots under way to another grouping, if they are.
  final GraphSlide? slide;

  /// Ticks while they slide, to draw each step.
  final Animation<double>? slideProgress;
  final Brand brand;
  final TextDirection textDirection;

  Set<String>? _lit() => litDots(graph, selected, matches);

  Color _dotColor(CanvasNode node) {
    if (node.kind == CanvasNodeKind.entity) return brand.muted;
    if (packed?.contains(node.key) ?? false) return packColor;
    final group = colors?[node.key] ?? groupColor(node.group) ?? brand.muted;
    final marks = statusOf;
    if (marks == null) return group;
    return statusColor(marks[node.key], brand.text, group, brand.faint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final lit = _lit();
    final zoom = viewport.zoom;
    final pitchPixels = pitch == null ? null : pitch! * viewport.scale;
    final layout = cards != null && cardsShown(zoom)
        ? cardLayout?.call()
        : null;
    final screen = <String, Offset>{
      for (final e in positions.entries)
        e.key: viewport.toScreen(e.value.dx, e.value.dy),
      if (layout != null)
        for (final e in layout.at.entries)
          e.key: viewport.toScreen(e.value.dx, e.value.dy),
    };
    // Sliding to another grouping: each dot and card is part way from where it was. The group
    // names and the timeline fade in as they arrive.
    final moving = slide;
    final arriving = moving == null ? 1.0 : moving.t;
    if (moving != null && arriving < 1) {
      for (final key in screen.keys.toList()) {
        screen[key] = moving.at(key, screen[key]!);
      }
    }
    void faded(void Function() draw) {
      if (arriving >= 1) return draw();
      canvas.saveLayer(
        null,
        Paint()..color = Color.fromRGBO(0, 0, 0, arriving.clamp(0.0, 1.0)),
      );
      draw();
      canvas.restore();
    }

    // By date: the timeline and the Today mark, under everything else.
    final track = timeline;
    if (track != null) faded(() => _timeline(canvas, track));

    // Links first, under the dots.
    final line = Paint()..style = PaintingStyle.stroke;
    for (final edge in graph.edges) {
      final a = screen[edge.source], b = screen[edge.target];
      if (a == null || b == null) continue;
      final out = dimmed;
      final on =
          (lit == null ||
              (lit.contains(edge.source) && lit.contains(edge.target))) &&
          (out == null ||
              !out.contains(edge.source) && !out.contains(edge.target));
      final picked =
          selected != null &&
          (edge.source == selected || edge.target == selected);
      line
        ..strokeWidth = look.linkThickness * (0.6 + edge.weight.clamp(0.0, 1.0))
        ..color = (picked ? brand.accent : brand.line).withValues(
          alpha: on ? (picked ? 0.9 : 0.6) : 0.12,
        );
      canvas.drawLine(a, b, line);
    }

    // The picked dot's links say what they are, half way along.
    final words = linkLabels;
    if (words != null && selected != null) {
      for (final edge in graph.edges) {
        if (edge.source != selected && edge.target != selected) continue;
        final a = screen[edge.source], b = screen[edge.target];
        final text = words[edge.key];
        if (a == null || b == null || text == null || text.isEmpty) continue;
        _linkLabel(canvas, text, (a + b) / 2);
      }
    }

    // Group names over their circles.
    faded(() {
      for (final g in groups) {
        final box = layout?.boxes[g.key];
        final top = box != null
            ? viewport.toScreen(box.center.dx, box.top)
            : viewport.toScreen(g.x, g.y - g.height / 2);
        _pill(canvas, g.label, g.color, Offset(top.dx, top.dy - 8));
      }
    });

    // Dots, then the names of those big enough to read.
    final dot = Paint();
    final names = <(String, Offset, double, double)>[];
    final pickedCard = <(CanvasNode, Offset, double)>[];
    for (final node in graph.nodes) {
      final at = screen[node.key];
      if (at == null || (layout?.at.containsKey(node.key) ?? false)) continue;
      final r = dotRadius(
        node.size,
        zoom,
        nodeScale: look.nodeSize,
        pitchPixels: pitchPixels,
      );
      if (at.dx < -r ||
          at.dy < -r ||
          at.dx > size.width + r ||
          at.dy > size.height + r) {
        continue;
      }
      final on =
          (lit == null || lit.contains(node.key)) &&
          !(dimmed?.contains(node.key) ?? false);
      final alpha = on ? 1.0 : 0.18;
      final status = statusOf?[node.key];
      dot.color = _dotColor(node).withValues(alpha: alpha);
      if (node.kind == CanvasNodeKind.entity) {
        canvas.drawRect(Rect.fromCircle(center: at, radius: r * 0.8), dot);
      } else if (status == 'missing') {
        // Suggested and still missing: an outline, not a dot.
        drawDashedCircle(canvas, at, r, brand.muted.withValues(alpha: alpha));
      } else {
        canvas.drawCircle(at, r, dot);
      }
      if (status == 'need') {
        canvas.drawCircle(
          at,
          r + 4,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = needColor.withValues(alpha: 0.6 * alpha),
        );
      } else if (status == 'new') {
        canvas.drawCircle(
          at,
          r + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = brand.text.withValues(alpha: 0.25 * alpha),
        );
      }
      if (node.key == selected) {
        canvas.drawCircle(
          at,
          r + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = brand.text,
        );
      }
      final shown = node.key == selected ? 1.0 : labelOpacity(r, look.textFade);
      if (node.key == selected && (cards?.containsKey(node.key) ?? false)) {
        pickedCard.add((node, at, r));
      } else if (shown > 0 && on) {
        names.add((node.label, at, r, shown));
      }
    }

    // Zoomed in, the documents as cards over the dots that are left.
    if (layout != null) {
      final w = layout.card.width * viewport.scale;
      final h = layout.card.height * viewport.scale;
      final room = Offset.zero & size;
      final byKey = {for (final n in graph.nodes) n.key: n};
      for (final id in layout.at.keys) {
        final rect = Rect.fromCenter(center: screen[id]!, width: w, height: h);
        if (!rect.overlaps(room)) continue;
        final node = byKey[id];
        if (node == null) continue;
        _card(canvas, id, node, rect, lit);
      }
    }
    for (final (label, at, r, alpha) in names) {
      _text(
        canvas,
        label,
        at + Offset(0, r + 2),
        brand.text.withValues(alpha: alpha),
        11,
        140,
      );
    }

    // The picked document shows its card at any zoom.
    for (final (node, at, r) in pickedCard) {
      _card(canvas, node.key, node, pickedCardRect(at, r), lit);
    }
  }

  void _card(
    Canvas canvas,
    String id,
    CanvasNode node,
    Rect rect,
    Set<String>? lit,
  ) {
    final info = cards![id]!;
    thumbs?.want(id, info.mimeType, info.name);
    final look = id == selected
        ? CardLook.focused
        : (dimmed?.contains(id) ?? false) || (lit != null && !lit.contains(id))
        ? CardLook.dimmed
        : selected != null
        ? CardLook.linked
        : CardLook.plain;
    paintDocumentCard(
      canvas,
      rect,
      info: info,
      thumb: thumbs?.thumbOf(id),
      color: _dotColor(node),
      brand: brand,
      textDirection: textDirection,
      look: look,
    );
  }

  /// A dashed line through the date groups, and a gold line where today is with its words under
  /// the row.
  void _timeline(Canvas canvas, Timeline t) {
    final from = viewport.toScreen(t.start, t.y);
    final to = viewport.toScreen(t.end, t.y);
    final dash = Paint()
      ..color = brand.line
      ..strokeWidth = 1;
    const on = 4.0, off = 4.0;
    for (var x = from.dx; x < to.dx; x += on + off) {
      canvas.drawLine(
        Offset(x, from.dy),
        Offset(math.min(x + on, to.dx), from.dy),
        dash,
      );
    }
    final top = viewport.toScreen(t.today, t.top);
    final bottom = viewport.toScreen(t.today, t.bottom);
    canvas.drawLine(
      Offset(top.dx, top.dy - 6),
      Offset(bottom.dx, bottom.dy + 6),
      Paint()
        ..color = brand.highlight
        ..strokeWidth = 2,
    );
    final words = todayLabel;
    if (words != null && words.isNotEmpty) {
      final painter = _layout(words, brand.accent, 11, 120, FontWeight.w700);
      painter.paint(
        canvas,
        Offset(bottom.dx - painter.width / 2, bottom.dy + 10),
      );
    }
  }

  void _linkLabel(Canvas canvas, String text, Offset centre) {
    final painter = _layout(text, brand.muted, 10, 120, FontWeight.w500);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: centre,
        width: painter.width + 8,
        height: painter.height + 4,
      ),
      const Radius.circular(4),
    );
    canvas.drawRRect(rect, Paint()..color = brand.canvas);
    painter.paint(canvas, Offset(rect.left + 4, rect.top + 2));
  }

  void _pill(Canvas canvas, String label, Color color, Offset bottomCentre) {
    final painter = _layout(label, brand.text, 12, 180, FontWeight.w600);
    final w = painter.width + 20, h = painter.height + 8;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(bottomCentre.dx - w / 2, bottomCentre.dy - h, w, h),
      Radius.circular(h / 2),
    );
    canvas.drawRRect(rect, Paint()..color = brand.panel);
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = brand.line,
    );
    canvas.drawCircle(
      Offset(rect.left + 9, rect.center.dy),
      3.5,
      Paint()..color = color,
    );
    painter.paint(canvas, Offset(rect.left + 15, rect.top + 4));
  }

  void _text(
    Canvas canvas,
    String text,
    Offset topCentre,
    Color color,
    double fontSize,
    double maxWidth,
  ) {
    final painter = _layout(text, color, fontSize, maxWidth, FontWeight.w400);
    painter.paint(
      canvas,
      Offset(topCentre.dx - painter.width / 2, topCentre.dy),
    );
  }

  TextPainter _layout(
    String text,
    Color color,
    double fontSize,
    double maxWidth,
    FontWeight weight,
  ) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: fontSize, fontWeight: weight),
    ),
    textDirection: textDirection,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);

  @override
  bool shouldRepaint(GraphPainter old) =>
      old.graph != graph ||
      old.positions != positions ||
      old.groups != groups ||
      old.pitch != pitch ||
      old.selected != selected ||
      old.matches != matches ||
      old.look != look ||
      old.colors != colors ||
      old.linkLabels != linkLabels ||
      old.statusOf != statusOf ||
      old.dimmed != dimmed ||
      old.packed != packed ||
      old.cards != cards ||
      old.thumbs != thumbs ||
      old.timeline != timeline ||
      old.todayLabel != todayLabel ||
      old.slide != slide ||
      old.brand != brand;
}

/// The map's moving marks, over the dots: a need dot sends out a ring that spreads and fades, and a
/// new dot breathes a soft gold glow (the plan's "pulsing need, breathing new"). Faded dots, cards
/// and dots off screen stay still. Drawn on its own layer by [GraphCanvas] while [beat] runs.
class GraphPulsePainter extends CustomPainter {
  GraphPulsePainter({
    required this.graph,
    required this.positions,
    required this.viewport,
    required this.statusOf,
    required this.lit,
    required this.dimmed,
    required this.look,
    required this.pitch,
    required this.cards,
    required this.cardLayout,
    required this.slide,
    required this.slideProgress,
    required this.beat,
    required this.glow,
  }) : super(repaint: Listenable.merge([viewport, beat, slideProgress]));

  final CanvasGraph graph;
  final Map<String, Offset> positions;
  final GraphViewport viewport;
  final Map<String, String> statusOf;
  final Set<String>? lit, dimmed;
  final GraphLook look;
  final double? pitch;
  final Map<String, CardInfo>? cards;
  final CardLayout? Function() cardLayout;
  final GraphSlide? slide;
  final Animation<double> slideProgress, beat;
  final Color glow;

  /// Each moving mark this frame: the dot's centre and radius on screen, and its status.
  List<(Offset, double, String)> marks(Size size) {
    final zoom = viewport.zoom;
    final pitchPixels = pitch == null ? null : pitch! * viewport.scale;
    final layout = cards != null && cardsShown(zoom) ? cardLayout() : null;
    final out = <(Offset, double, String)>[];
    for (final node in graph.nodes) {
      final status = statusOf[node.key];
      if (status != 'need' && status != 'new') continue;
      if (node.kind == CanvasNodeKind.entity) continue;
      if (layout?.at.containsKey(node.key) ?? false) continue;
      if (!(lit?.contains(node.key) ?? true)) continue;
      if (dimmed?.contains(node.key) ?? false) continue;
      final p = positions[node.key];
      if (p == null) continue;
      final to = viewport.toScreen(p.dx, p.dy);
      final at = slide?.at(node.key, to) ?? to;
      final r = dotRadius(
        node.size,
        zoom,
        nodeScale: look.nodeSize,
        pitchPixels: pitchPixels,
      );
      const reach = 14.0;
      if (at.dx < -r - reach ||
          at.dy < -r - reach ||
          at.dx > size.width + r + reach ||
          at.dy > size.height + r + reach) {
        continue;
      }
      out.add((at, r, status!));
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final t = beat.value;
    final spread = Curves.easeOut.transform(t);
    final breath = 0.5 - 0.5 * math.cos(2 * math.pi * t);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = needColor.withValues(alpha: 0.55 * (1 - spread));
    final halo = Paint()
      ..color = glow.withValues(alpha: 0.35 + 0.4 * breath)
      ..maskFilter = MaskFilter.blur(BlurStyle.outer, 2 + 3 * breath);
    for (final (at, r, status) in marks(size)) {
      if (status == 'need') {
        canvas.drawCircle(at, r + 4 + 9 * spread, ring);
      } else {
        canvas.drawCircle(at, r, halo);
      }
    }
  }

  @override
  bool shouldRepaint(GraphPulsePainter old) => true;
}
