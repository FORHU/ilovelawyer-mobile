import 'case_repository.dart';

class ConversationSummary {
  ConversationSummary.from(Json json)
    : id = json['id'] as String,
      title = json['title'] as String?,
      caseId = json['caseId'] as String?,
      updatedAt = DateTime.tryParse(json['updatedAt'] as String? ?? '');
  final String id;
  final String? title, caseId;
  final DateTime? updatedAt;
}

class ConversationDocument {
  ConversationDocument.from(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      caseId = json['caseId'] as String?,
      ragStatus = json['ragStatus'] as String?;
  final String id, name;
  final String? ragStatus, caseId;
}

class ConversationMessage {
  ConversationMessage.from(Json json)
    : id = json['id'] as String,
      text = json['text'] as String? ?? '',
      user = json['role'] == 'user',
      documentIds = (json['documentIds'] as List? ?? []).cast<String>(),
      suggestions = (json['suggestions'] as List? ?? []).cast<String>(),
      draft = json['draft'] as String?,
      filingPending = json['filingPending'] == true;
  final String id, text;
  final bool user, filingPending;
  final List<String> documentIds, suggestions;
  final String? draft;
}

class Conversation extends ConversationSummary {
  Conversation.from(super.json)
    : messages = (json['messages'] as List)
          .cast<Json>()
          .map(ConversationMessage.from)
          .toList(),
      documents = {
        for (final item in (json['documents'] as List).cast<Json>().map(
          ConversationDocument.from,
        ))
          item.id: item,
      },
      super.from();
  final List<ConversationMessage> messages;
  final Map<String, ConversationDocument> documents;
}

class IntakeMap {
  IntakeMap.from(Json json)
    : nodes = {
        for (final n in (json['nodes'] as List).cast<Json>())
          n['id'] as String: n,
      },
      edges = (json['edges'] as List).cast<Json>(),
      sources = (json['sources'] as List).cast<Json>();
  final Map<String, Json> nodes;
  final List<Json> edges, sources;
}

class ConversationRepository {
  ConversationRepository(this.request);
  final CaseRequest request;
  static const path = '/client/conversations';
  String _thread(String id) => '$path/${Uri.encodeComponent(id)}';

  Future<List<ConversationSummary>> list() async {
    final data = await request('GET', path);
    return (data['conversations'] as List)
        .cast<Json>()
        .map(ConversationSummary.from)
        .toList();
  }

  Future<Conversation> create(String id, {String? caseId}) async =>
      Conversation.from(
        await request('POST', path, body: {'id': id, 'caseId': ?caseId}),
      );

  Future<Conversation> load(String id) async =>
      Conversation.from(await request('GET', _thread(id)));

  Future<Conversation> send(
    String id,
    String turnId,
    String text,
    List<String> documents, {
    String? language,
  }) async => Conversation.from(
    await request(
      'POST',
      '${_thread(id)}/turns',
      body: {
        'id': turnId,
        if (text.isNotEmpty) 'text': text,
        if (documents.isNotEmpty) 'documentIds': documents,
        'language': ?language,
      },
    ),
  );

  Future<Conversation> file(
    String id,
    String turnId,
    String destination, {
    String? caseId,
  }) async => Conversation.from(
    await request(
      'POST',
      '${_thread(id)}/filings',
      body: {'turnId': turnId, 'destination': destination, 'caseId': ?caseId},
    ),
  );

  Future<Conversation> editDraft(
    String id,
    String messageId,
    String draft,
  ) async => Conversation.from(
    await request(
      'PATCH',
      '${_thread(id)}/messages/${Uri.encodeComponent(messageId)}/draft',
      body: {'draft': draft},
    ),
  );

  Future<IntakeMap> map(String caseId) async => IntakeMap.from(
    await request(
      'GET',
      '/client/cases/${Uri.encodeComponent(caseId)}/intake-map',
    ),
  );
}
