import 'package:flutter/foundation.dart';

typedef CaseRequest =
    Future<dynamic> Function(String method, String path, {Object? body});
typedef Json = Map<String, dynamic>;

class ClientCase {
  const ClientCase(
    this.id,
    this.title,
    this.notes,
    this.location, {
    this.updatedAt,
    this.credits,
    this.documentCount,
    this.areas = const [],
    this.progress,
    this.ukJurisdiction,
    this.outsideUk = false,
  });
  final CaseProgress? progress;

  /// The part of the UK a UK case is in; null when not known (or not a UK case).
  final String? ukJurisdiction;
  final bool outsideUk;
  final DateTime? updatedAt;
  final int? credits, documentCount;
  final List<String> areas;
  final String id, title, notes, location;

  String placeLabel({required bool korean}) {
    if (outsideUk) return korean ? '영국 외 지역' : 'Outside the UK';
    return {
      location.trim(),
      ukJurisdiction?.trim() ?? '',
    }.where((part) => part.isNotEmpty).join(', ');
  }

  factory ClientCase.from(Json json) => ClientCase(
    json['id'] as String,
    json['title'] as String,
    json['notes'] as String? ?? '',
    json['where'] as String? ?? '',
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    credits: json['credits'] as int?,
    documentCount: (json['documents'] as List?)?.length,
    areas: ((json['areas'] as List?) ?? const [])
        .whereType<Map>()
        .map((area) => area['name'])
        .whereType<String>()
        .toList(),
    ukJurisdiction: json['ukJurisdiction'] as String?,
    outsideUk: json['outsideUk'] == true,
    progress: json['progress'] is Map
        ? CaseProgress.from((json['progress'] as Map).cast<String, dynamic>())
        : null,
  );
}

/// The case card's preparation progress, from GET /client/cases (null from an older API).
class CaseProgress {
  const CaseProgress({
    required this.done,
    required this.total,
    this.nextEvidence,
    this.nextEvidenceId,
    this.nextStep,
    this.events = 0,
    this.documents = 0,
    this.questionsLeft = 0,
  });
  factory CaseProgress.from(Json json) {
    final next = json['next'] is Map ? json['next'] as Map : null;
    return CaseProgress(
      done: json['done'] as int? ?? 0,
      total: json['total'] as int? ?? 5,
      nextEvidence: next?['kind'] == 'evidence'
          ? next!['label'] as String?
          : null,
      nextEvidenceId: next?['kind'] == 'evidence'
          ? next!['id'] as String?
          : null,
      nextStep: next?['kind'] == 'step' ? next!['step'] as String? : null,
      events: json['events'] as int? ?? 0,
      documents: json['documents'] as int? ?? 0,
      questionsLeft: json['questionsLeft'] as int? ?? 0,
    );
  }
  final int done, total, events, documents, questionsLeft;

  /// A piece of proof to add next, by name; else [nextStep]: story, area, place, proof or questions.
  final String? nextEvidence, nextEvidenceId, nextStep;
}

class CaseArea {
  const CaseArea(this.code, this.name);
  final String code, name;
}

class EvidenceEvent {
  EvidenceEvent.from(Json item)
    : label = item['label'] as String,
      date = DateTime.tryParse(item['date'] as String? ?? ''),
      documentId = item['sourceDocumentId'] as String?,
      documentName = item['sourceDocumentName'] as String?;
  final String label;
  final DateTime? date;
  final String? documentId, documentName;
}

class CaseOverview {
  CaseOverview.from(Json item)
    : summary = item['summary'] as String?,
      timeline = (item['timeline'] as List)
          .cast<Json>()
          .map(EvidenceEvent.from)
          .toList();
  final String? summary;
  final List<EvidenceEvent> timeline;
}

class CaseRepository extends ChangeNotifier {
  CaseRepository(this.request);
  void refresh() => notifyListeners();
  final CaseRequest request;
  Future<int?> caseCredits() async {
    final pricing = await request('GET', '/client/pricing');
    return pricing is Map && pricing['case'] is Map
        ? pricing['case']['credits'] as int?
        : null;
  }

  Future<List<ClientCase>> list({bool archived = false}) async =>
      (await request(
                'GET',
                archived ? '/client/cases?archived=true' : '/client/cases',
              )
              as List)
          .cast<Json>()
          .map(ClientCase.from)
          .toList();
  Future<ClientCase> get(String id) async => ClientCase.from(
    await request('GET', '/client/cases/${Uri.encodeComponent(id)}') as Json,
  );
  Future<CaseOverview> overview(String id) async => CaseOverview.from(
    await request('GET', '/client/cases/${Uri.encodeComponent(id)}/overview')
        as Json,
  );
  Future<List<CaseArea>> areas() async =>
      (await request('GET', '/client/case-areas') as List)
          .cast<Json>()
          .map((e) => CaseArea(e['code'] as String, e['name'] as String))
          .toList();
  Future<ClientCase> create({
    required String title,
    required List<String> areas,
    required String? jurisdiction,
    required bool outsideUk,
    required String where,
    required String notes,
    String? side,
    List<Map<String, String>> others = const [],
    Map<String, Object?>? budget,
  }) async {
    final created = ClientCase.from(
      await request(
            'POST',
            '/client/cases',
            body: {
              'title': title.trim(),
              'areas': areas,
              'ukJurisdiction': jurisdiction,
              'outsideUk': outsideUk,
              'where': where.trim(),
              'notes': notes.trim(),
              'side': side,
              'others': others,
              'budget': ?budget,
            },
          )
          as Json,
    );
    refresh();
    return created;
  }
}
