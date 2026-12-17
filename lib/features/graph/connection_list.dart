import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'document_graph.dart';
import 'graph_labels.dart';
import 'graph_repository.dart';

// The documents linked to one document, strongest first, each with why and the quotes behind it,
// as the web client's components/case/graph/connection-list.tsx. "These aren't related" hides every
// link between the two for good, after the client confirms.

class ConnectionList extends StatefulWidget {
  const ConnectionList({
    super.key,
    required this.caseId,
    required this.documentId,
    required this.documentName,
    required this.graphs,
    this.colorOf,
    this.onOpenDocument,
    this.onHidden,
  });
  final String caseId, documentId, documentName;
  final GraphRepository graphs;

  /// A linked document's dot colour, so its row matches the graph.
  final Color? Function(String documentId)? colorOf;

  /// A linked document's row was picked: its id and name.
  final void Function(String documentId, String name)? onOpenDocument;

  /// After a link is hidden, so the graph can be asked for again.
  final VoidCallback? onHidden;

  @override
  State<ConnectionList> createState() => _ConnectionListState();
}

class _ConnectionListState extends State<ConnectionList> {
  late Future<List<DocumentConnection>> _connections = _load();

  Future<List<DocumentConnection>> _load() =>
      widget.graphs.connections(widget.caseId, widget.documentId);

  @override
  void didUpdateWidget(ConnectionList old) {
    super.didUpdateWidget(old);
    if (old.documentId != widget.documentId || old.caseId != widget.caseId) {
      _connections = _load();
    }
  }

  void _reload() => setState(() {
    _connections = _load();
  });

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return FutureBuilder<List<DocumentConnection>>(
      future: _connections,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Semantics(
            label: words(
              context,
              'Loading connections',
              '연결을 불러오는 중',
              'Nilo-load ang mga ugnayan',
            ),
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    height: 72,
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: b.raised,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
              ],
            ),
          );
        }
        final error = snapshot.error;
        if (error != null && isGraphDisabled(error)) {
          return const SizedBox.shrink();
        }
        if (error != null) {
          return Row(
            children: [
              Expanded(
                child: Text(
                  words(
                    context,
                    'Could not load connections.',
                    '연결을 불러오지 못했습니다.',
                    'Hindi ma-load ang mga ugnayan.',
                  ),
                  style: TextStyle(color: b.danger, fontSize: 14),
                ),
              ),
              TextButton(
                onPressed: _reload,
                child: Text(
                  words(context, 'Try again', '다시 시도', 'Subukan ulit'),
                ),
              ),
            ],
          );
        }
        final list = snapshot.data ?? const [];
        if (list.isEmpty) {
          return Text(
            words(
              context,
              'No connected documents found yet.',
              '아직 연결된 문서가 없습니다.',
              'Wala pang nahanap na kaugnay na dokumento.',
            ),
            style: TextStyle(color: b.muted, fontSize: 14),
          );
        }
        return Column(
          children: [
            for (final c in list)
              ConnectionTile(
                key: ValueKey(c.documentId),
                caseId: widget.caseId,
                documentName: widget.documentName,
                connection: c,
                graphs: widget.graphs,
                dotColor: widget.colorOf?.call(c.documentId),
                onOpenDocument: widget.onOpenDocument,
                onHidden: () {
                  _reload();
                  widget.onHidden?.call();
                },
              ),
          ],
        );
      },
    );
  }
}

class ConnectionTile extends StatefulWidget {
  const ConnectionTile({
    super.key,
    required this.caseId,
    required this.documentName,
    required this.connection,
    required this.graphs,
    this.dotColor,
    this.onOpenDocument,
    this.onHidden,
  });
  final String caseId, documentName;
  final DocumentConnection connection;
  final GraphRepository graphs;
  final Color? dotColor;

  /// A linked document's row was picked: its id and name.
  final void Function(String documentId, String name)? onOpenDocument;
  final VoidCallback? onHidden;

  @override
  State<ConnectionTile> createState() => _ConnectionTileState();
}

class _ConnectionTileState extends State<ConnectionTile> {
  bool _hiding = false;
  bool _failed = false;
  bool _quotes = false;

  Future<void> _hide() async {
    final c = widget.connection;
    final filipino = GraphLanguage.filipinoOf(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => GraphLanguage(
        filipino: filipino,
        child: Builder(
          builder: (context) => AlertDialog(
            title: Text(
              words(
                context,
                'These aren’t related?',
                '관련 없는 문서인가요?',
                'Hindi ba magkaugnay ang mga ito?',
              ),
            ),
            content: Text(
              words(
                context,
                'The link between ${widget.documentName} and ${c.name} will be hidden, '
                    'and won’t come back.',
                '${widget.documentName}와(과) ${c.name} 사이의 연결을 숨깁니다. '
                    '다시 표시되지 않습니다.',
                'Itatago ang ugnayan ng ${widget.documentName} at ${c.name}, at hindi na ito babalik.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(words(context, 'Cancel', '취소', 'Kanselahin')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  words(context, 'Hide link', '연결 숨기기', 'Itago ang ugnayan'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _hiding = true;
      _failed = false;
    });
    var hidden = false;
    try {
      for (final link in c.links) {
        await widget.graphs.hideLink(widget.caseId, link.key);
      }
      hidden = true;
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _hiding = false);
    }
    if (hidden && mounted) widget.onHidden?.call();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final c = widget.connection;
    final kinds = {for (final l in c.links) l.kind};
    final named = [
      for (final l in c.links)
        if (namedLinkKinds.contains(l.kind) &&
            evidenceNames(l.evidence).isNotEmpty)
          linkReason(context, l.kind, l.evidence),
    ];
    final quotes = [for (final l in c.links) ...?l.evidence];
    final percent = (c.strength.clamp(0.0, 1.0) * 100).round();
    final title = Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: widget.dotColor ?? b.muted,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            c.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
          ),
        ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: b.panel,
        border: Border.all(color: b.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: widget.onOpenDocument == null
                    ? title
                    : InkWell(
                        onTap: () =>
                            widget.onOpenDocument!(c.documentId, c.name),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 40),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: title,
                          ),
                        ),
                      ),
              ),
              IconButton(
                tooltip: words(
                  context,
                  'These aren’t related',
                  '서로 관련 없음',
                  'Hindi magkaugnay ang mga ito',
                ),
                onPressed: _hiding ? null : _hide,
                icon: _hiding
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.visibility_off_outlined, color: b.muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final kind in kinds)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: b.line),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          linkKindLabel(context, kind),
                          style: TextStyle(fontSize: 12, color: b.muted),
                        ),
                      ),
                  ],
                ),
              ),
              Semantics(
                container: true,
                label: words(
                  context,
                  'Link strength $percent%',
                  '연결 강도 $percent%',
                  'Lakas ng ugnayan $percent%',
                ),
                child: ExcludeSemantics(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: b.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: (percent < 8 ? 8 : percent) / 100,
                      child: Container(
                        decoration: BoxDecoration(
                          color: b.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          for (final reason in named)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(reason, style: TextStyle(color: b.text)),
            ),
          if (quotes.isNotEmpty) ...[
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: b.muted,
              ),
              onPressed: () => setState(() => _quotes = !_quotes),
              icon: Icon(
                _quotes ? Icons.expand_less : Icons.expand_more,
                size: 18,
              ),
              label: Text(
                _quotes
                    ? words(context, 'Hide where', '근거 숨기기', 'Itago kung saan')
                    : words(
                        context,
                        'Show where (${quotes.length})',
                        '근거 보기 (${quotes.length})',
                        'Ipakita kung saan (${quotes.length})',
                      ),
              ),
            ),
            if (_quotes)
              for (final q in quotes)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: b.raised,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('“${q.quote}”', style: TextStyle(color: b.text)),
                      const SizedBox(height: 4),
                      Text(
                        quoteSource(context, q, widget.documentName, c),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: b.muted),
                      ),
                    ],
                  ),
                ),
          ],
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                words(
                  context,
                  'Could not hide this link. Try again.',
                  '이 연결을 숨기지 못했습니다. 다시 시도하세요.',
                  'Hindi maitago ang ugnayang ito. Subukan ulit.',
                ),
                style: TextStyle(color: b.danger, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// Where a quote comes from: this document or the other one, and its page when known.
String quoteSource(
  BuildContext context,
  LinkEvidence quote,
  String here,
  DocumentConnection other,
) {
  final name = quote.documentId == other.documentId ? other.name : here;
  final page = quote.page;
  if (page == null) return name;
  return words(
    context,
    '$name, page $page',
    '$name, $page쪽',
    '$name, pahina $page',
  );
}
