import '../cases/case_repository.dart';
import 'document_graph.dart';

// The four graph routes the web client's Graph tab uses (ilovelawyer-api, client.route.ts). They sit
// behind the same sign-in as the rest of /client, so the app's Bearer token and X-Client-Tenant work as
// they are. GRAPHIFY_DISABLED (404) means the feature is switched off; see isGraphDisabled.

class GraphRepository {
  const GraphRepository(this.request);
  final CaseRequest request;

  static String _case(String caseId) =>
      '/client/cases/${Uri.encodeComponent(caseId)}';
  static String _document(String caseId, String documentId) =>
      '${_case(caseId)}/documents/${Uri.encodeComponent(documentId)}';

  Json _json(Object? data) =>
      data is Map ? data.cast<String, dynamic>() : const <String, dynamic>{};

  /// The case's whole graph.
  Future<DocumentGraph> caseGraph(String caseId) async => DocumentGraph.from(
    _json(await request('GET', '${_case(caseId)}/documents/graph')),
  );

  /// The documents up to [depth] steps (1 to 3) from one document.
  Future<DocumentGraph> localGraph(
    String caseId,
    String documentId, {
    int depth = 1,
  }) async => DocumentGraph.from(
    _json(
      await request(
        'GET',
        '${_document(caseId, documentId)}/local-graph?depth=${depth.clamp(1, 3)}',
      ),
    ),
  );

  /// One document's links as a list, strongest first as the API sends them.
  Future<List<DocumentConnection>> connections(
    String caseId,
    String documentId,
  ) async {
    final data = _json(
      await request('GET', '${_document(caseId, documentId)}/connections'),
    );
    final list = data['connections'];
    return [
      if (list is List)
        for (final c in list.whereType<Map>())
          ?DocumentConnection.from(c.cast<String, dynamic>(), documentId),
    ];
  }

  /// "Not related": hides the link for good; graphify never brings it back.
  Future<void> hideLink(String caseId, String linkId) => request(
    'PATCH',
    '${_case(caseId)}/document-links/${Uri.encodeComponent(linkId)}',
    body: {'hidden': true},
  );
}
