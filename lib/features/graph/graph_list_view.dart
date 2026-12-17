import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'connection_list.dart';
import 'document_graph.dart';
import 'graph_labels.dart';
import 'document_sheet.dart';
import 'graph_repository.dart';

// The graph as a list, as the web client's graph-fallback.tsx: every document, most important
// first, each opening to what it is linked to and why. A screen reader reads it more easily than
// the canvas, and it stands in for the canvas when the layout fails.

/// One heading's worth of rows: a group when grouped, or the whole case.
class ListSection {
  const ListSection(this.key, this.label, this.ids);
  final String key;
  final String? label;
  final List<String> ids;
}

/// How the list orders its rows inside each section.
enum ListOrder { important, newest, oldest, links, name }

/// The documents in [order] (most important first by default: highest page rank, then by name),
/// in one section, or in each of [groups] when grouped; a group left with no document is dropped.
/// Newest and oldest go by the day a file was added; an item with no such day goes last.
List<ListSection> listSections(
  DocumentGraph graph, [
  List<ListSection>? groups,
  ListOrder order = ListOrder.important,
]) {
  final nodes = {for (final n in graph.nodes) n.key: n};
  int byName(GraphNode x, GraphNode y) =>
      x.name.toLowerCase().compareTo(y.name.toLowerCase());
  int byAdded(GraphNode x, GraphNode y, {required bool newest}) {
    if (x.uploadedAt.isEmpty || y.uploadedAt.isEmpty) {
      return (x.uploadedAt.isEmpty ? 1 : 0) - (y.uploadedAt.isEmpty ? 1 : 0);
    }
    final added = x.uploadedAt.compareTo(y.uploadedAt);
    return newest ? -added : added;
  }

  int compare(GraphNode x, GraphNode y) => switch (order) {
    ListOrder.important => y.pageRank.compareTo(x.pageRank),
    ListOrder.newest => byAdded(x, y, newest: true),
    ListOrder.oldest => byAdded(x, y, newest: false),
    ListOrder.links => y.degree.compareTo(x.degree),
    ListOrder.name => 0,
  };

  List<String> ranked(Iterable<String> ids) {
    final list = ids.where(nodes.containsKey).toList();
    list.sort((a, b) {
      final x = nodes[a]!, y = nodes[b]!;
      final first = compare(x, y);
      return first != 0 ? first : byName(x, y);
    });
    return list;
  }

  if (groups == null) {
    return [ListSection('all', null, ranked(nodes.keys))];
  }
  return [
    for (final g in groups)
      if (ranked(g.ids) case final ids when ids.isNotEmpty)
        ListSection(g.key, g.label, ids),
  ];
}

class GraphListView extends StatelessWidget {
  const GraphListView({
    super.key,
    required this.caseId,
    required this.graph,
    required this.graphs,
    required this.onOpenDocument,
    this.groups,
    this.only,
    this.note,
    this.onHidden,
    this.order = ListOrder.important,
    this.onOrder,
  });
  final String caseId;

  /// How the rows are ordered; with [onOrder], a menu above the list changes it.
  final ListOrder order;
  final ValueChanged<ListOrder>? onOrder;
  final DocumentGraph graph;
  final GraphRepository graphs;
  final List<ListSection>? groups;

  /// The documents a search matched; every document when null.
  final Set<String>? only;

  /// A line above the list, as when the graph couldn't be drawn.
  final String? note;
  final void Function(String documentId, String name) onOpenDocument;
  final VoidCallback? onHidden;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final sections = [
      for (final s in listSections(graph, groups, order))
        if (only == null ? s.ids : s.ids.where(only!.contains).toList()
            case final ids when ids.isNotEmpty)
          ListSection(s.key, s.label, ids),
    ];
    final names = {for (final n in graph.nodes) n.key: n.name};
    return ListView(
      key: const Key('graph-list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (onOrder != null)
          Align(
            alignment: Alignment.centerRight,
            child: _OrderMenu(order: order, onOrder: onOrder!),
          ),
        if (sections.isEmpty)
          Text(
            words(
              context,
              'No documents match.',
              '일치하는 문서가 없습니다.',
              'Walang tugmang dokumento.',
            ),
            style: TextStyle(fontSize: 14, color: b.muted),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                note!,
                style: TextStyle(fontSize: 14, color: b.muted),
              ),
            ),
          ),
        for (final section in sections) ...[
          if (section.label != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Semantics(
                header: true,
                child: Text(
                  section.label!,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                ),
              ),
            ),
          for (final id in section.ids)
            GraphListItem(
              key: ValueKey(id),
              caseId: caseId,
              documentId: id,
              name: names[id] ?? '',
              color: documentColor(graph, id),
              graphs: graphs,
              onOpenDocument: onOpenDocument,
              onHidden: onHidden,
            ),
        ],
      ],
    );
  }
}

String listOrderLabel(BuildContext context, ListOrder order) => switch (order) {
  ListOrder.important => words(
    context,
    'Most important',
    '중요한 순',
    'Pinakamahalaga',
  ),
  ListOrder.newest => words(context, 'Newest', '최신순', 'Pinakabago'),
  ListOrder.oldest => words(context, 'Oldest', '오래된 순', 'Pinakaluma'),
  ListOrder.links => words(
    context,
    'Most links',
    '연결 많은 순',
    'Pinakamaraming link',
  ),
  ListOrder.name => words(context, 'A to Z', '이름순', 'A hanggang Z'),
};

/// "Order: …", a menu of the list's orders.
class _OrderMenu extends StatelessWidget {
  const _OrderMenu({required this.order, required this.onOrder});
  final ListOrder order;
  final ValueChanged<ListOrder> onOrder;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return PopupMenuButton<ListOrder>(
      key: const Key('graph-list-order'),
      initialValue: order,
      onSelected: onOrder,
      tooltip: words(context, 'Order', '정렬', 'Ayos'),
      itemBuilder: (context) => [
        for (final o in ListOrder.values)
          PopupMenuItem(
            key: Key('graph-list-order-${o.name}'),
            value: o,
            child: Text(listOrderLabel(context, o)),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort, size: 18, color: b.muted),
            const SizedBox(width: 6),
            Text(
              '${words(context, 'Order', '정렬', 'Ayos')}: ${listOrderLabel(context, order)}',
              style: TextStyle(fontSize: 13, color: b.text),
            ),
            Icon(Icons.arrow_drop_down, color: b.muted),
          ],
        ),
      ),
    );
  }
}

class GraphListItem extends StatefulWidget {
  const GraphListItem({
    super.key,
    required this.caseId,
    required this.documentId,
    required this.name,
    required this.graphs,
    required this.onOpenDocument,
    this.color,
    this.onHidden,
  });
  final String caseId, documentId, name;
  final GraphRepository graphs;
  final Color? color;
  final void Function(String documentId, String name) onOpenDocument;
  final VoidCallback? onHidden;

  @override
  State<GraphListItem> createState() => _GraphListItemState();
}

class _GraphListItemState extends State<GraphListItem> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: b.panel,
        border: Border.all(color: b.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    expanded: _open,
                    button: true,
                    hint: words(
                      context,
                      'Shows what it is linked to',
                      '연결된 문서를 보여 줍니다',
                      'Ipinapakita kung ano ang kaugnay nito',
                    ),
                    child: InkWell(
                      onTap: () => setState(() => _open = !_open),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Icon(
                              _open ? Icons.expand_less : Icons.expand_more,
                              color: b.muted,
                            ),
                            const SizedBox(width: 6),
                            ExcludeSemantics(
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: widget.color ?? b.muted,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: b.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                OutlinedButton(
                  onPressed: () =>
                      widget.onOpenDocument(widget.documentId, widget.name),
                  child: Text(words(context, 'Open', '열기', 'Buksan')),
                ),
              ],
            ),
          ),
          // Mounted only when open, so a long case doesn't load every document's links at once.
          if (_open)
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: b.line)),
              ),
              padding: const EdgeInsets.all(12),
              child: ConnectionList(
                caseId: widget.caseId,
                documentId: widget.documentId,
                documentName: widget.name,
                graphs: widget.graphs,
                onOpenDocument: widget.onOpenDocument,
                onHidden: widget.onHidden,
              ),
            ),
        ],
      ),
    );
  }
}
