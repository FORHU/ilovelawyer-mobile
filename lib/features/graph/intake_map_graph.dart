import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import '../cases/conversation_repository.dart';
import 'case_graph_page.dart' show GraphLayout;
import 'force_layout.dart';
import 'graph_canvas.dart';
import 'graph_labels.dart';
import 'graph_palette.dart';
import 'graph_view.dart';

// The Case map drawn as a graph: the people, events, facts, documents and conflicts the intake
// chat found, as dots coloured by kind, joined by what links them. Mobile only; the web has no
// Case map screen.

/// The kinds the legend names, in its order; any other kind draws in the last colour.
const intakeKinds = ['person', 'event', 'fact', 'document', 'conflict'];

/// A kind's colour. Conflicts take the danger colour so they stand out; the rest take the graph's
/// palette.
Color intakeKindColor(String kind, Brand brand) => switch (kind.toLowerCase()) {
  'person' || 'party' || 'relationship' => graphPalette[0],
  'event' || 'date' || 'deadline' => graphPalette[1],
  'fact' || 'issue' || 'amount' || 'goal' || 'question' => graphPalette[2],
  'document' || 'source' || 'message' => graphPalette[4],
  'conflict' => brand.danger,
  _ => graphPalette[5],
};

/// The Case map ready for the canvas: its dots and links, each dot's colour, and each link's words.
class IntakeCanvas {
  const IntakeCanvas(this.graph, this.colors, this.linkLabels);
  final CanvasGraph graph;
  final Map<String, Color> colors;
  final Map<String, String> linkLabels;
}

/// Turns the intake map's nodes and edges into the canvas's graph. A dot grows with its links; a
/// link to a node the map doesn't hold is left out. [linkWords] puts an edge's label (for example
/// MENTIONS) into words.
IntakeCanvas intakeCanvas(
  IntakeMap map,
  Brand brand,
  String Function(String label) linkWords,
) {
  final edges = <CanvasEdge>[];
  final labels = <String, String>{};
  final degree = <String, int>{};
  for (final (i, e) in map.edges.indexed) {
    final from = e['from'] as String?, to = e['to'] as String?;
    if (from == null || to == null || from == to) continue;
    if (!map.nodes.containsKey(from) || !map.nodes.containsKey(to)) continue;
    final key = 'e$i';
    edges.add(CanvasEdge(key, from, to, 0.5));
    final label = e['label'] as String?;
    if (label != null && label.isNotEmpty) labels[key] = linkWords(label);
    degree[from] = (degree[from] ?? 0) + 1;
    degree[to] = (degree[to] ?? 0) + 1;
  }
  final nodes = [
    for (final MapEntry(:key, :value) in map.nodes.entries)
      CanvasNode(
        key: key,
        label: value['label'] as String? ?? '',
        size: 10 + 3 * math.sqrt(degree[key] ?? 0),
        group: -1,
        kind: CanvasNodeKind.document,
      ),
  ];
  return IntakeCanvas(CanvasGraph(nodes, edges), {
    for (final MapEntry(:key, :value) in map.nodes.entries)
      key: intakeKindColor(value['kind'] as String? ?? '', brand),
  }, labels);
}

/// Lays a Case map out: a small one (as intake maps nearly always are) straight away, since
/// starting an isolate costs more than the layout; a big one off the UI thread.
Future<Float32List> layoutIntakeMap(LayoutInput input) async =>
    input.ids.length <= 200 ? runLayout(input) : layoutGraph(input);

/// The Case map as a graph first, with the list beside it. A tap on a dot lights its links, with
/// their words, and opens [onOpen] for it; the list is [list], today's Case map list.
class IntakeMapView extends StatefulWidget {
  const IntakeMapView({
    super.key,
    required this.map,
    required this.list,
    required this.onOpen,
    required this.kindWords,
    this.layout = layoutIntakeMap,
  });
  final IntakeMap map;
  final WidgetBuilder list;
  final void Function(BuildContext context, String nodeId) onOpen;

  /// A node kind or link label in words.
  final String Function(String value) kindWords;
  final GraphLayout layout;

  @override
  State<IntakeMapView> createState() => _IntakeMapViewState();
}

class _IntakeMapViewState extends State<IntakeMapView> {
  final _viewport = GraphViewport();
  IntakeCanvas? _canvas;
  Map<String, Offset>? _positions;
  bool _failed = false;
  bool _asList = false;
  String? _selected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_canvas == null) _layOut();
  }

  @override
  void dispose() {
    _viewport.dispose();
    super.dispose();
  }

  Future<void> _layOut() async {
    final canvas = intakeCanvas(
      widget.map,
      Brand.of(context),
      widget.kindWords,
    );
    _canvas = canvas;
    final nodes = canvas.graph.nodes;
    final index = {for (final (i, n) in nodes.indexed) n.key: i};
    try {
      final xy = await widget.layout(
        LayoutInput(
          ids: [for (final n in nodes) n.key],
          sources: [for (final e in canvas.graph.edges) index[e.source]!],
          targets: [for (final e in canvas.graph.edges) index[e.target]!],
          weights: [for (final e in canvas.graph.edges) e.weight],
        ),
      );
      if (!mounted) return;
      setState(() {
        _positions = {
          for (final (i, n) in nodes.indexed)
            n.key: Offset(xy[i * 2], xy[i * 2 + 1]),
        };
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _tap(String? key) {
    setState(() => _selected = key);
    if (key != null) widget.onOpen(context, key);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final canvas = _canvas;
    final positions = _positions;
    final asList = _asList || _failed;
    final facts = canvas?.graph.nodes.length ?? 0;
    final links = canvas?.graph.edges.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    words(
                      context,
                      '$facts items, $links links',
                      '항목 $facts개, 연결 $links개',
                      '$facts bagay, $links ugnayan',
                    ),
                    key: const Key('intake-map-count'),
                    style: TextStyle(fontSize: 12, color: b.muted),
                  ),
                ),
                SegmentedButton<bool>(
                  key: const Key('intake-map-view-mode'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.hub_outlined, size: 16),
                      label: Text(words(context, 'Graph', '관계도', 'Graph')),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.view_list_outlined, size: 16),
                      label: Text(words(context, 'List', '목록', 'Listahan')),
                    ),
                  ],
                  selected: {_asList},
                  onSelectionChanged: (picked) =>
                      setState(() => _asList = picked.first),
                ),
              ],
            ),
          ),
        if (!asList) _legend(context),
        Expanded(
          child: asList
              ? widget.list(context)
              : positions == null
              ? const Center(child: CircularProgressIndicator())
              : GraphCanvas(
                  graph: canvas!.graph,
                  positions: positions,
                  viewport: _viewport,
                  selected: _selected,
                  colors: canvas.colors,
                  linkLabels: canvas.linkLabels,
                  onTapDot: _tap,
                  semanticLabel: words(
                    context,
                    'Case map of $facts items, $links links. Switch to List to read them one by one.',
                    '항목 $facts개, 연결 $links개의 사건 관계도입니다. 하나씩 읽으려면 목록으로 전환하세요.',
                    'Mapa ng kaso na may $facts bagay at $links ugnayan. Lumipat sa Listahan para basahin isa-isa.',
                  ),
                ),
        ),
      ],
    );
  }

  /// The kinds this map holds, each with its colour.
  Widget _legend(BuildContext context) {
    final b = Brand.of(context);
    final present = {
      for (final n in widget.map.nodes.values)
        (n['kind'] as String? ?? '').toLowerCase(),
    };
    final shown = [
      for (final k in intakeKinds)
        if (present.contains(k)) k,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final k in shown)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: intakeKindColor(k, b),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  widget.kindWords(k),
                  style: TextStyle(fontSize: 12, color: b.muted),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A Case map node's label and kind, for the sheet's title.
({String label, String kind}) intakeNode(IntakeMap map, String id) => (
  label: map.nodes[id]?['label'] as String? ?? '',
  kind: map.nodes[id]?['kind'] as String? ?? '',
);
