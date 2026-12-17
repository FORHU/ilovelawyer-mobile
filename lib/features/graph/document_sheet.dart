import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'connection_list.dart';
import 'document_graph.dart';
import 'graph_labels.dart';
import 'graph_palette.dart';
import 'graph_repository.dart';

// What a tapped dot opens, as the web client's node-card.tsx on a phone: a bottom sheet with what
// the document is, Open document, Show linked documents, and what it is connected to.

/// The picked document's place among the graph's groups; -1 when it has none.
int groupIndexOf(DocumentGraph graph, String documentId) {
  final community = graph.nodes
      .where((n) => n.key == documentId)
      .firstOrNull
      ?.community;
  if (community == null) return -1;
  return graph.communities.indexWhere((c) => c.id == community);
}

/// A document's dot colour by its group, or null outside any group.
Color? documentColor(DocumentGraph graph, String documentId) =>
    groupColor(groupIndexOf(graph, documentId));

IconData documentIcon(DocumentType type) => switch (type) {
  DocumentType.image => Icons.image_outlined,
  DocumentType.audio => Icons.audio_file_outlined,
  DocumentType.video => Icons.video_file_outlined,
  DocumentType.email => Icons.mail_outline,
  DocumentType.spreadsheet => Icons.table_chart_outlined,
  DocumentType.pdf ||
  DocumentType.word ||
  DocumentType.text => Icons.description_outlined,
  DocumentType.file => Icons.insert_drive_file_outlined,
};

Future<void> showDocumentSheet(
  BuildContext context, {
  required DocumentGraph graph,
  required String documentId,
  required String caseId,
  required GraphRepository graphs,
  required Future<void> Function(String documentId, String name) openOriginal,
  required ValueChanged<String> onSelect,
  required ValueChanged<String> onShowLocal,
  VoidCallback? onHidden,
  bool? filipino,
  ValueChanged<String>? onAsk,
  bool inPack = false,
  VoidCallback? onTogglePack,
}) {
  // The sheet is a new route, so it carries the page's language down itself.
  final speaksFilipino = filipino ?? GraphLanguage.filipinoOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Brand.of(context).canvas,
    builder: (sheet) => GraphLanguage(
      filipino: speaksFilipino,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (context, scroll) => DocumentSheet(
          graph: graph,
          documentId: documentId,
          caseId: caseId,
          graphs: graphs,
          scroll: scroll,
          openOriginal: openOriginal,
          onSelect: (id) {
            Navigator.pop(sheet);
            onSelect(id);
          },
          onShowLocal: (id) {
            Navigator.pop(sheet);
            onShowLocal(id);
          },
          onHidden: onHidden,
          onAsk: onAsk == null
              ? null
              : (id) {
                  Navigator.pop(sheet);
                  onAsk(id);
                },
          inPack: inPack,
          onTogglePack: onTogglePack,
        ),
      ),
    ),
  );
}

class DocumentSheet extends StatefulWidget {
  const DocumentSheet({
    super.key,
    required this.graph,
    required this.documentId,
    required this.caseId,
    required this.graphs,
    required this.openOriginal,
    required this.onSelect,
    required this.onShowLocal,
    this.scroll,
    this.onHidden,
    this.onAsk,
    this.inPack = false,
    this.onTogglePack,
  });
  final DocumentGraph graph;
  final String documentId, caseId;
  final GraphRepository graphs;
  final ScrollController? scroll;
  final Future<void> Function(String documentId, String name) openOriginal;
  final ValueChanged<String> onSelect, onShowLocal;
  final VoidCallback? onHidden;

  /// Puts the document in the chat box, for a question about it; no button when null.
  final ValueChanged<String>? onAsk;

  /// Whether the document is in the client's reply pack when the sheet opens.
  final bool inPack;

  /// Adds the document to the reply pack, or takes it out; no button when null.
  final VoidCallback? onTogglePack;

  @override
  State<DocumentSheet> createState() => _DocumentSheetState();
}

class _DocumentSheetState extends State<DocumentSheet> {
  String? _opening;
  bool _openFailed = false;
  late bool _inPack = widget.inPack;

  Future<void> _open(String id, String name) async {
    setState(() {
      _opening = id;
      _openFailed = false;
    });
    try {
      await widget.openOriginal(id, name);
    } catch (_) {
      if (mounted) setState(() => _openFailed = true);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final graph = widget.graph;
    final node = graph.nodes
        .where((n) => n.key == widget.documentId)
        .firstOrNull;
    if (node == null) return const SizedBox.shrink();
    final type = documentType(node.mimeType, node.name);
    final groupIndex = groupIndexOf(graph, node.key);
    final group = groupIndex >= 0 ? graph.communities[groupIndex] : null;
    final color = groupColor(groupIndex);
    final uploaded = DateTime.tryParse(node.uploadedAt);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final pages = node.pageCount;
    final facts = [
      documentTypeLabel(context, type),
      if (pages != null)
        pages == 1
            ? words(context, '1 page', '1쪽', '1 pahina')
            : words(context, '$pages pages', '$pages쪽', '$pages pahina'),
      if (uploaded != null)
        words(
          context,
          'Uploaded ${DateFormat.yMMMd(locale).format(uploaded.toLocal())}',
          '${DateFormat.yMMMd(locale).format(uploaded.toLocal())} 업로드',
          'In-upload noong ${DateFormat.yMMMd(locale).format(uploaded.toLocal())}',
        ),
    ];
    final inGraph = {for (final n in graph.nodes) n.key};
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color ?? b.muted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(documentIcon(type), color: b.onAccent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    node.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: b.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    facts.join(' · '),
                    style: TextStyle(fontSize: 12, color: b.muted),
                  ),
                  if (group != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: b.line),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              words(
                                context,
                                'Group: ${groupLabel(context, group.label, groupIndex)}',
                                '그룹: ${groupLabel(context, group.label, groupIndex)}',
                                'Pangkat: ${groupLabel(context, group.label, groupIndex)}',
                              ),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: b.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _opening != null
                    ? null
                    : () => _open(node.key, node.name),
                icon: _opening == node.key
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.visibility_outlined, size: 18),
                label: Text(
                  words(
                    context,
                    'Open document',
                    '문서 열기',
                    'Buksan ang dokumento',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => widget.onShowLocal(node.key),
                icon: const Icon(Icons.hub_outlined, size: 18),
                label: Text(
                  words(
                    context,
                    'Show linked documents',
                    '연결된 문서 보기',
                    'Ipakita ang mga kaugnay',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        if (widget.onAsk case final ask?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('graph-ask-about'),
                onPressed: () => ask(node.key),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(
                  words(
                    context,
                    'Ask about this',
                    '이 항목에 대해 묻기',
                    'Magtanong tungkol dito',
                  ),
                ),
              ),
            ),
          ),
        if (widget.onTogglePack case final toggle?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              width: double.infinity,
              child: _inPack
                  ? OutlinedButton.icon(
                      key: const Key('graph-pack-toggle'),
                      onPressed: () {
                        toggle();
                        setState(() => _inPack = false);
                      },
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      label: Text(
                        words(
                          context,
                          'Remove from reply pack',
                          '답장 묶음에서 빼기',
                          'Alisin sa reply pack',
                        ),
                      ),
                    )
                  : FilledButton.icon(
                      key: const Key('graph-pack-toggle'),
                      style: FilledButton.styleFrom(
                        backgroundColor: packColor,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        toggle();
                        setState(() => _inPack = true);
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                        words(
                          context,
                          'Add to reply pack',
                          '답장 묶음에 담기',
                          'Idagdag sa reply pack',
                        ),
                      ),
                    ),
            ),
          ),
        if (_openFailed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              words(
                context,
                'Could not open this document. Try again.',
                '문서를 열지 못했습니다. 다시 시도해 주세요.',
                'Hindi mabuksan ang dokumentong ito. Subukan ulit.',
              ),
              style: TextStyle(color: b.danger, fontSize: 13),
            ),
          ),
        const SizedBox(height: 20),
        Text(
          words(context, 'CONNECTED TO', '연결된 항목', 'KAUGNAY NG'),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: b.muted,
          ),
        ),
        const SizedBox(height: 8),
        ConnectionList(
          caseId: widget.caseId,
          documentId: node.key,
          documentName: node.name,
          graphs: widget.graphs,
          colorOf: (id) => documentColor(graph, id),
          onOpenDocument: (id, name) =>
              inGraph.contains(id) ? widget.onSelect(id) : _open(id, name),
          onHidden: widget.onHidden,
        ),
      ],
    );
  }
}
