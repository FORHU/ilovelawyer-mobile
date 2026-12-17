import 'package:flutter/material.dart';
import '../documents/documents_repository.dart';
import '../documents/original_preview.dart';
import '../graph/case_graph_page.dart' show GraphLayout;
import '../graph/graph_labels.dart' show GraphLanguage;
import '../graph/intake_map_graph.dart';
import 'case_pages.dart';
import 'case_repository.dart';
import 'client_shell.dart';
import 'conversation_repository.dart';

class ConversationMapPage extends StatelessWidget {
  const ConversationMapPage({
    super.key,
    required this.repo,
    required this.documents,
    required this.caseId,
    this.conversation,
    this.filipino = false,
    this.layout = layoutIntakeMap,
  });
  final ConversationRepository repo;
  final DocumentsRepository documents;
  final String caseId;
  final Conversation? conversation;
  final bool filipino;

  /// Lays the map out; off the UI thread in the app, a plain call in tests.
  final GraphLayout layout;
  String t(BuildContext context, String en, String ko, String tl) =>
      filipino ? tl : label(context, en, ko);

  Future<void> openSource(BuildContext context, Json source) async {
    try {
      final documentId = source['documentId'] as String?;
      final messageId = source['messageId'] as String?;
      final name =
          conversation?.documents[documentId]?.name ??
          source['name'] as String? ??
          documentId;
      final quote = source['quote'] as String?;
      if (documentId != null && (quote == null || quote.isEmpty)) {
        await showCaseOriginal(context, documents, caseId, documentId, name!);
        return;
      }
      final filed = messageId == null
          ? null
          : await repo.filedSource(caseId, messageId);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            documentId == null
                ? t(ctx, 'Filed message', '사건에 저장한 메시지', 'Naka-file na mensahe')
                : name!,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (source['page'] case final int page)
                  Text(t(ctx, 'Page $page', '$page쪽', 'Pahina $page')),
                SelectableText((filed?['text'] as String?) ?? quote ?? ''),
                for (final id
                    in (filed?['documentIds'] as List? ?? []).cast<String>())
                  TextButton(
                    onPressed: () => showCaseOriginal(
                      ctx,
                      documents,
                      caseId,
                      id,
                      conversation?.documents[id]?.name ?? id,
                    ),
                    child: Text(
                      conversation?.documents[id]?.name ??
                          t(
                            ctx,
                            'Open document',
                            '문서 열기',
                            'Buksan ang dokumento',
                          ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (documentId != null)
              TextButton(
                onPressed: () =>
                    showCaseOriginal(ctx, documents, caseId, documentId, name!),
                child: Text(
                  t(ctx, 'Open original', '원본 열기', 'Buksan ang orihinal'),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t(ctx, 'Close', '닫기', 'Isara')),
            ),
          ],
        ),
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                context,
                'Could not open this source.',
                '출처를 열 수 없습니다.',
                'Hindi mabuksan ang pinagmulan.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t(context, 'Case map', '사건 관계도', 'Mapa ng kaso')),
    ),
    body: SafeArea(
      child: CaseLoad<IntakeMap>(
        load: () => repo.map(caseId),
        render: (map) {
          if (map.nodes.isEmpty) {
            return Center(
              child: Text(
                t(
                  context,
                  'Case facts and their sources will appear here.',
                  '사건의 사실관계와 출처가 여기에 표시됩니다.',
                  'Lilitaw dito ang mga detalye ng kaso at ang mga pinagmulan nito.',
                ),
              ),
            );
          }
          return GraphLanguage(
            filipino: filipino,
            child: IntakeMapView(
              map: map,
              layout: layout,
              kindWords: (value) => _kind(context, value),
              onOpen: (context, id) => _openNode(context, map, id),
              list: (context) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final node in map.nodes.entries)
                    Card(
                      child: ExpansionTile(
                        key: ValueKey(node.key),
                        leading: const Icon(Icons.account_tree_outlined),
                        title: Text(node.value['label'] as String),
                        subtitle: Text(
                          _kind(context, node.value['kind'] as String),
                        ),
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          8,
                        ),
                        children: _details(context, map, node.key),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  /// A tapped dot's sheet: what it is, what it links to and where it came from.
  Future<void> _openNode(BuildContext context, IntakeMap map, String id) {
    final node = intakeNode(map, id);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (sheet, scroll) => ListView(
          key: const Key('intake-map-sheet'),
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(node.label, style: Theme.of(sheet).textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              _kind(sheet, node.kind),
              style: Theme.of(sheet).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ..._details(sheet, map, id),
          ],
        ),
      ),
    );
  }

  /// A node's links, each with the node at its other end and what joins them, then its sources,
  /// each opening with [openSource].
  List<Widget> _details(BuildContext context, IntakeMap map, String id) => [
    for (final edge in map.edges.where((e) => e['from'] == id || e['to'] == id))
      ListTile(
        leading: Icon(
          edge['from'] == id ? Icons.arrow_forward : Icons.arrow_back,
        ),
        title: Text(
          (map.nodes[edge['from'] == id
                      ? edge['to']
                      : edge['from']]?['label'] ??
                  '')
              as String,
        ),
        subtitle: Text(_kind(context, edge['label'] as String)),
      ),
    for (final source in map.sources.where((s) => s['nodeId'] == id))
      ListTile(
        leading: Icon(
          source['documentId'] == null
              ? Icons.chat_bubble_outline
              : Icons.description_outlined,
        ),
        title: Text(
          [
            if (source['documentId'] == null)
              t(context, 'Original message', '원래 메시지', 'Orihinal na mensahe')
            else
              conversation?.documents[source['documentId']]?.name ??
                  source['name'] ??
                  map.nodes[source['documentId']]?['label'] ??
                  t(context, 'Source file', '원본 파일', 'Pinagmulang file'),
            if (source['page'] != null)
              label(context, 'p. ${source['page']}', '${source['page']}쪽'),
          ].join(' · '),
        ),
        subtitle: source['quote'] == null
            ? null
            : SelectableText(source['quote'] as String),
        trailing: source['documentId'] == null && source['messageId'] == null
            ? null
            : const Icon(Icons.open_in_new, size: 18),
        onTap: source['documentId'] == null && source['messageId'] == null
            ? null
            : () => openSource(context, source),
      ),
  ];

  String _kind(BuildContext context, String value) {
    final words = value.replaceAll('_', ' ').toLowerCase();
    if (filipino) {
      final translated = const {
        'person': 'Tao',
        'event': 'Pangyayari',
        'case': 'Kaso',
        'document': 'Dokumento',
        'source': 'Pinagmulan',
        'fact': 'Detalye',
        'conflict': 'Magkasalungat na detalye',
        'mention': 'Pagbanggit',
        'mentions': 'Binabanggit',
        'message': 'Mensahe',
        'related': 'May kaugnayan',
      }[words];
      if (translated != null) return translated;
    }
    if (korean(context)) {
      final translated = const {
        'person': '사람',
        'case': '사건',
        'conflict': '엇갈리는 진술',
        'mention': '언급',
        'mentions': '언급함',
        'message': '메시지',
        'related': '관련',
        'event': '사건',
        'date': '날짜',
        'place': '장소',
        'document': '문서',
        'issue': '쟁점',
        'goal': '목표',
        'amount': '금액',
        'fact': '사실',
        'party': '당사자',
        'relationship': '관계',
        'source': '출처',
        'deadline': '기한',
        'question': '질문',
      }[words];
      if (translated != null) return translated;
    }
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }
}
