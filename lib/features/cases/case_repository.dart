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
    this.documentCount,
    this.areas = const [],
    this.progress,
    this.ukJurisdiction,
    this.outsideUk = false,
    this.areaCodes = const [],
    this.side,
    this.others = const [],
    this.chosenLawyer,
    this.chosenLawyerKnown = false,
    this.region,
    this.otherSide = const [],
  });
  final CaseProgress? progress;

  /// The lawyer the client chose before the case (Find a lawyer), as the API keeps it on the case;
  /// null when none is, or the request to them was made.
  final Json? chosenLawyer;

  /// The API says who it keeps (an API older than the web's f6ee831 doesn't): only then does the
  /// phone hand over a lawyer it holds, or take one off.
  final bool chosenLawyerKnown;

  /// Off the UK site, the region or province the client gave for the case ("Rizal", "경기도"),
  /// apart from the town; read from their story (ilovelawyer-api#928). Null when not given.
  final String? region;

  /// On the case list only: the other side the case's overview names, when nobody was entered
  /// in [others] (ilovelawyer-api#928).
  final List<String> otherSide;

  /// Who is on the other side: the people entered on the case, or else the ones its overview
  /// names. Empty when neither has anyone.
  List<String> get otherPartyNames =>
      others.isNotEmpty ? [for (final o in others) o.name] : otherSide;

  /// The codes of [areas], in the same order: what an edit sends back.
  final List<String> areaCodes;

  /// CLAIMANT or RESPONDENT; null when the client isn't sure yet.
  final String? side;

  /// The other people or companies in the case.
  final List<CaseParty> others;

  /// The part of the UK a UK case is in; null when not known (or not a UK case).
  final String? ukJurisdiction;
  final bool outsideUk;
  final DateTime? updatedAt;
  final int? documentCount;
  final List<String> areas;
  final String id, title, notes, location;

  /// Where a case is, for its header: the town and the part of the UK, or off the UK site the
  /// region the client gave in place of the town (as the web's placeLabel, #928).
  String placeLabel({required bool korean}) {
    if (outsideUk) return korean ? '영국 외 지역' : 'Outside the UK';
    final given = region?.trim() ?? '';
    return {
      given.isNotEmpty && ukJurisdiction == null ? given : location.trim(),
      ukJurisdiction?.trim() ?? '',
    }.where((part) => part.isNotEmpty).join(', ');
  }

  factory ClientCase.from(Json json) => ClientCase(
    json['id'] as String,
    json['title'] as String,
    json['notes'] as String? ?? '',
    json['where'] as String? ?? '',
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    documentCount: (json['documents'] as List?)?.length,
    areas: ((json['areas'] as List?) ?? const [])
        .whereType<Map>()
        .map((area) => area['name'])
        .whereType<String>()
        .toList(),
    areaCodes: ((json['areas'] as List?) ?? const [])
        .whereType<Map>()
        .map((area) => area['code'])
        .whereType<String>()
        .toList(),
    side: json['side'] as String?,
    others: ((json['others'] as List?) ?? const [])
        .whereType<Map>()
        .where((p) => p['name'] is String)
        .map(
          (p) => CaseParty(
            p['name'] as String,
            p['role'] as String? ?? 'Opposing party',
          ),
        )
        .toList(),
    ukJurisdiction: json['ukJurisdiction'] as String?,
    outsideUk: json['outsideUk'] == true,
    region: json['region'] is String ? json['region'] as String : null,
    otherSide: ((json['otherSide'] as List?) ?? const [])
        .whereType<String>()
        .where((name) => name.trim().isNotEmpty)
        .toList(),
    progress: json['progress'] is Map
        ? CaseProgress.from((json['progress'] as Map).cast<String, dynamic>())
        : null,
    chosenLawyer: json['chosenLawyer'] is Map
        ? (json['chosenLawyer'] as Map).cast<String, dynamic>()
        : null,
    chosenLawyerKnown: json.containsKey('chosenLawyer'),
  );
}

/// Another person or company in a case, and their role: Opposing party, Witness or Other.
class CaseParty {
  const CaseParty(this.name, this.role);
  final String name, role;
  Json toJson() => {'name': name, 'role': role};
  @override
  bool operator ==(Object other) =>
      other is CaseParty && other.name == name && other.role == role;
  @override
  int get hashCode => Object.hash(name, role);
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

/// A lawyer request in one of these is over.
const closedRequestStatuses = {'CLOSED', 'EXPIRED', 'WITHDRAWN'};

/// A deleted case still inside its restore period, from GET /client/cases/pending-deletion.
class PendingCase {
  const PendingCase(
    this.id,
    this.name,
    this.purgeAt, {
    this.purgeStarted = false,
  });
  factory PendingCase.from(Json json) => PendingCase(
    json['id'] as String,
    json['caseName'] as String? ?? '',
    DateTime.tryParse(json['clientPurgeAt'] as String? ?? ''),
    purgeStarted: json['clientPurgeStarted'] == true,
  );
  final String id, name;

  /// When the case is deleted for good; it can be restored until then.
  final DateTime? purgeAt;

  /// The final deletion is already running: nothing can be done with it.
  final bool purgeStarted;

  bool restorable(DateTime now) =>
      !purgeStarted && purgeAt != null && purgeAt!.isAfter(now);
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
  String _case(String id) => '/client/cases/${Uri.encodeComponent(id)}';

  /// Stops the AI answer to [messageId] while it is being written; the API keeps what was
  /// written so far. Returns `{messageId, replyStatus, assistantMessageId?}`: a replyStatus of DONE
  /// or FAILED means the answer had already ended.
  Future<Json> cancelMessage(String caseId, String messageId) async {
    final res = await request(
      'POST',
      '${_case(caseId)}/messages/${Uri.encodeComponent(messageId)}/cancel',
    );
    return res is Map ? Json.from(res) : <String, dynamic>{};
  }

  /// Changes some of the case's details (PATCH takes any of them). Refused with 409
  /// CASE_LOCKED_BY_REQUEST when a lawyer holds the request and the type of issue, the part of
  /// the UK or the people would change.
  Future<ClientCase> update(String id, Json changes) async {
    final saved = ClientCase.from(
      await request('PATCH', _case(id), body: changes) as Json,
    );
    refresh();
    return saved;
  }

  /// Sets the case aside. On KR refused (409 CASE_HAS_OPEN_REQUEST or
  /// CASE_HAS_ACTIVE_ENGAGEMENT) while the case has an open lawyer request;
  /// elsewhere an open request nobody accepted is withdrawn.
  Future<void> archive(String id) async {
    await request('POST', '${_case(id)}/archive');
    refresh();
  }

  Future<void> unarchive(String id) async {
    await request('POST', '${_case(id)}/unarchive');
    refresh();
  }

  /// Deletes the case: after the 30-day restore period, or at once with [now].
  /// KR deletes an archived case at once either way, and refuses an active one
  /// (409 CASE_NOT_ARCHIVED).
  Future<void> delete(String id, {bool now = false}) async {
    await request(
      'DELETE',
      now ? '${_case(id)}?now=true' : _case(id),
      body: now ? const {'confirm': true} : null,
    );
    refresh();
  }

  Future<List<PendingCase>> pendingDeletion() async =>
      ((await request('GET', '/client/cases/pending-deletion') as List?) ??
              const [])
          .whereType<Map>()
          .map((e) => PendingCase.from(e.cast<String, dynamic>()))
          .toList();

  Future<void> restoreDeletion(String id) async {
    await request('POST', '${_case(id)}/restore-deletion');
    refresh();
  }

  /// The case's lawyer request that is still open (waiting for a lawyer, or
  /// accepted), or null. The status only: what archiving on KR checks first.
  Future<String?> openRequestStatus(String id) async {
    final page = await request(
      'GET',
      '/client/lawyer-requests?caseId=${Uri.encodeQueryComponent(id)}&limit=5',
    );
    final rows = page is Map && page['data'] is List
        ? (page['data'] as List).whereType<Map>()
        : const <Map>[];
    for (final row in rows) {
      final status = row['status'];
      if (status is String && !closedRequestStatuses.contains(status)) {
        return status;
      }
    }
    return null;
  }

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
    String? chosenLawyerId,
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
              // The lawyer chosen on Find a lawyer before the case: kept with it.
              'chosenLawyerId': ?chosenLawyerId,
            },
          )
          as Json,
    );
    refresh();
    return created;
  }

  /// The lawyer chosen for the case, or null once the client goes another way. Nothing is sent to
  /// the lawyer. 404 LAWYER_NOT_FOUND, 409 REQUEST_ALREADY_OPEN.
  Future<void> chooseLawyer(String caseId, String? lawyerId) async {
    await request(
      'PUT',
      '/client/cases/${Uri.encodeComponent(caseId)}/chosen-lawyer',
      body: {'lawyerId': lawyerId},
    );
    refresh();
  }
}
