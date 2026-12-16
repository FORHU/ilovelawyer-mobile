import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'case_repository.dart';

// The client's own case timeline, as the web app's lib/cases/timeline-events.ts: saved events
// (the client's, the AI's older stored ones, and suggestions the client adopted) at
// /client/cases/{id}/timeline-events. A save sends every editable field; an edit also sends the
// revision it started from, and a newer one is refused (409 TIMELINE_CONFLICT).

enum DatePrecision { day, month, year, unknown }

DatePrecision precisionFrom(Object? value) => switch (value) {
  'DAY' => DatePrecision.day,
  'MONTH' => DatePrecision.month,
  'YEAR' => DatePrecision.year,
  _ => DatePrecision.unknown,
};

extension DatePrecisionWire on DatePrecision {
  String get wire => name.toUpperCase();

  /// How much of an ISO date this precision keeps: 2024-03-05, 2024-03, 2024, or nothing.
  int get length => switch (this) {
    DatePrecision.day => 10,
    DatePrecision.month => 7,
    DatePrecision.year => 4,
    DatePrecision.unknown => 0,
  };

  /// [date] cut to this precision; null when nothing is left.
  String? cut(String? date) {
    if (date == null || length == 0 || date.length < length) return null;
    return date.substring(0, length);
  }
}

final _datePatterns = {
  DatePrecision.year: RegExp(r'^\d{4}$'),
  DatePrecision.month: RegExp(r'^\d{4}-(0[1-9]|1[0-2])$'),
  DatePrecision.day: RegExp(r'^\d{4}-\d{2}-\d{2}$'),
};

/// Whether [date] is what the API takes for [precision] (null for an unknown date).
bool validEventDate(String? date, DatePrecision precision) {
  if (precision == DatePrecision.unknown) return date == null;
  if (date == null || !_datePatterns[precision]!.hasMatch(date)) return false;
  if (precision != DatePrecision.day) return true;
  final parsed = DateTime.tryParse('${date}T00:00:00Z');
  return parsed != null && parsed.toIso8601String().substring(0, 10) == date;
}

class EventLink {
  const EventLink(this.kind, this.itemId);
  EventLink.from(Json json)
    : kind = json['kind'] as String,
      itemId = json['itemId'] as String;

  /// DOCUMENT (a file on the case) or REFERENCE (evidence someone else holds).
  final String kind;
  final String itemId;
  Json toJson() => {'kind': kind, 'itemId': itemId};
  @override
  bool operator ==(Object other) =>
      other is EventLink && other.kind == kind && other.itemId == itemId;
  @override
  int get hashCode => Object.hash(kind, itemId);
}

class TimelineFields {
  const TimelineFields({
    required this.title,
    this.explanation,
    this.people = const [],
    this.date,
    this.precision = DatePrecision.unknown,
    this.approximate = false,
    this.disputed = false,
    this.links = const [],
  });
  final String title;
  final String? explanation;
  final List<String> people;

  /// YYYY-MM-DD, YYYY-MM or YYYY to match [precision]; null for an unknown date.
  final String? date;
  final DatePrecision precision;
  final bool approximate, disputed;
  final List<EventLink> links;

  Json toJson() => {
    'title': title,
    'explanation': explanation,
    'people': people,
    'date': date,
    'datePrecision': precision.wire,
    'approximate': approximate,
    'disputed': disputed,
    'links': [for (final l in links) l.toJson()],
  };
}

class TimelineEvent extends TimelineFields {
  TimelineEvent.from(Json json)
    : id = json['id'] as String,
      revision = json['revision'] as int? ?? 0,
      origin = json['origin'] as String? ?? 'CLIENT',
      intakeItemId = json['intakeItemId'] as String?,
      super(
        title: json['title'] as String? ?? '',
        explanation: json['explanation'] as String?,
        people: [...(json['people'] as List? ?? const []).whereType<String>()],
        date: json['date'] as String?,
        precision: precisionFrom(json['datePrecision']),
        approximate: json['approximate'] == true,
        disputed: json['disputed'] == true,
        links: [
          for (final l in (json['links'] as List? ?? const []).whereType<Map>())
            EventLink.from(l.cast<String, dynamic>()),
        ],
      );
  final String id;
  final int revision;

  /// CLIENT, STORED (an event the AI recorded earlier) or INTAKE (an adopted suggestion).
  final String origin;
  final String? intakeItemId;
}

/// A dated event the intake read from the client's story or documents: a suggestion until the
/// client reviews and saves it.
class IntakeEvent {
  IntakeEvent.from(Json json)
    : id = json['id'] as String? ?? '',
      text = json['text'] as String? ?? '',
      date = json['date'] as String?,
      precision = precisionFrom(json['datePrecision']),
      documentIds = [
        for (final s in (json['sources'] as List? ?? const []).whereType<Map>())
          if (s['kind'] == 'DOCUMENT' && s['documentId'] is String)
            s['documentId'] as String,
      ];
  final String id, text;
  final String? date;
  final DatePrecision precision;
  final List<String> documentIds;
}

/// Something an event can link to: a file on the case, or evidence someone else holds.
class EvidenceChoice {
  const EvidenceChoice(this.link, this.label, {this.search = ''});
  final EventLink link;
  final String label;

  /// Lower-cased text the evidence search matches.
  final String search;
}

/// What an editor starts from, and how its save is sent.
class EventDraft {
  EventDraft({
    String? id,
    required this.fields,
    this.revision,
    this.intakeItemId,
  }) : id = id ?? const Uuid().v4();
  final String id;
  final TimelineFields fields;

  /// Set when editing a saved event: the save is then a PATCH.
  final int? revision;
  final String? intakeItemId;
  bool get editing => revision != null;
}

/// A new event's fields; from an intake suggestion, its text, date and the case files it came
/// from (web's initialFields).
TimelineFields initialFields([
  IntakeEvent? event,
  Iterable<String> documentIds = const [],
]) {
  if (event == null) return const TimelineFields(title: '');
  final available = documentIds.toSet();
  final date = event.precision.cut(event.date);
  return TimelineFields(
    title: event.text,
    date: date,
    precision: date == null ? DatePrecision.unknown : event.precision,
    links: [
      for (final id in {...event.documentIds})
        if (available.contains(id)) EventLink('DOCUMENT', id),
    ],
  );
}

/// The intake's events not yet saved. An event whose id appears once can be adopted (saved
/// with its intakeItemId); a repeated id can only start a separate event (web's
/// intakeSuggestions).
List<({IntakeEvent item, bool unique})> intakeSuggestions(
  List<IntakeEvent> generated,
  List<TimelineEvent> saved,
) {
  final counts = <String, int>{};
  for (final item in generated) {
    counts[item.id] = (counts[item.id] ?? 0) + 1;
  }
  final adopted = {for (final s in saved) s.intakeItemId};
  return [
    for (final item in generated)
      if (!(item.id.isNotEmpty &&
          counts[item.id] == 1 &&
          adopted.contains(item.id)))
        (item: item, unique: item.id.isNotEmpty && counts[item.id] == 1),
  ];
}

/// "5 Mar 2024", "Mar 2024" or "2024" (Korean: 2024년 3월 5일 …), as precise as the event is.
String formatEventDate(String date, DatePrecision precision, String locale) {
  final parsed = DateTime.tryParse(switch (precision) {
    DatePrecision.year => '$date-01-01',
    DatePrecision.month => '$date-01',
    _ => date,
  });
  if (parsed == null) return date;
  return switch (precision) {
    DatePrecision.year => DateFormat.y(locale).format(parsed),
    DatePrecision.month => DateFormat.yMMM(locale).format(parsed),
    _ => DateFormat.yMMMd(locale).format(parsed),
  };
}

class TimelineApi {
  const TimelineApi(this.request);
  final CaseRequest request;
  String _path(String caseId) =>
      '/client/cases/${Uri.encodeComponent(caseId)}/timeline-events';

  Future<List<TimelineEvent>> events(String caseId) async => [
    for (final e
        in (await request('GET', _path(caseId)) as List).whereType<Map>())
      TimelineEvent.from(e.cast<String, dynamic>()),
  ];

  /// Adds the draft's event, or saves the edit of a saved one.
  Future<TimelineEvent> save(
    String caseId,
    EventDraft draft,
    TimelineFields fields,
  ) async {
    final body = fields.toJson();
    final saved = draft.editing
        ? await request(
            'PATCH',
            '${_path(caseId)}/${Uri.encodeComponent(draft.id)}',
            body: {...body, 'revision': draft.revision},
          )
        : await request(
            'POST',
            _path(caseId),
            body: {
              ...body,
              'id': draft.id,
              'intakeItemId': ?draft.intakeItemId,
            },
          );
    return TimelineEvent.from((saved as Map).cast<String, dynamic>());
  }

  /// The intake's suggested events; none while it isn't ready.
  Future<List<IntakeEvent>> suggestions(String caseId) async {
    final data = await request(
      'GET',
      '/client/cases/${Uri.encodeComponent(caseId)}/intake',
    );
    if (data is! Map || data['timeline'] is! List) return const [];
    return [
      for (final e in (data['timeline'] as List).whereType<Map>())
        IntakeEvent.from(e.cast<String, dynamic>()),
    ];
  }

  /// The case's files, then the evidence other people hold (left out when it can't load).
  Future<List<EvidenceChoice>> evidence(String caseId) async {
    final path = '/client/cases/${Uri.encodeComponent(caseId)}';
    final results = await Future.wait([
      request('GET', path),
      request(
        'GET',
        '$path/evidence/references',
      ).then<Object?>((v) => v, onError: (_) => null),
    ]);
    final found = results[0];
    final documents = found is Map && found['documents'] is List
        ? (found['documents'] as List).whereType<Map>().toList()
        : const <Map>[];
    final references = results[1] is List
        ? (results[1] as List).whereType<Map>().toList()
        : const <Map>[];
    String text(Object? v) => v is String ? v : '';
    return [
      for (final d in documents)
        if (d['id'] is String)
          EvidenceChoice(
            EventLink('DOCUMENT', d['id'] as String),
            text(d['name']).isEmpty ? 'Document' : text(d['name']),
            search: [
              d['name'],
              d['note'],
              d['category'],
            ].map(text).join(' ').toLowerCase(),
          ),
      for (final r in references)
        if (r['id'] is String)
          EvidenceChoice(
            EventLink('REFERENCE', r['id'] as String),
            references.any(
                  (o) => o['id'] != r['id'] && o['label'] == r['label'],
                )
                ? '${text(r['label'])} · ${text(r['heldBy'])} · ${r['id']}'
                : text(r['label']),
            search: [
              r['label'],
              r['heldBy'],
              r['note'],
            ].map(text).join(' ').toLowerCase(),
          ),
    ];
  }
}

/// The saved list after [row] was saved: replaced in place, or added.
List<TimelineEvent> withSaved(List<TimelineEvent> list, TimelineEvent row) =>
    list.any((e) => e.id == row.id)
    ? [for (final e in list) e.id == row.id ? row : e]
    : [...list, row];

/// Names one per line, trimmed, blanks and repeats dropped.
List<String> peopleFrom(String text) {
  final seen = <String>{};
  return [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty && seen.add(line.trim())) line.trim(),
  ];
}
