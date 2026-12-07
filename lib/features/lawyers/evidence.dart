import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';
import '../session/session_controller.dart';

String? _field(dynamic row, String field) {
  final value = row is Map ? row[field] : null;
  return value is String && value.trim().isNotEmpty ? value : null;
}

final _revisionPattern = RegExp(r'^[0-9a-f]{64}$');
String? _revision(dynamic row) {
  final value = _field(row, 'revisionId');
  return value != null && _revisionPattern.hasMatch(value) ? value : null;
}

class EvidenceAccess {
  EvidenceAccess(this.enabled, Map? detail)
    : engaged = detail?['status'] == 'ENGAGED',
      recipientId = _field(detail?['requestedLawyer'], 'id'),
      recipientName = _field(detail?['requestedLawyer'], 'name');
  final bool enabled, engaged;
  final String? recipientId, recipientName;
  bool get send =>
      enabled && engaged && recipientId != null && recipientName != null;
}

class EligibleFile {
  EligibleFile.fromJson(dynamic row)
    : documentId =
          _field(row, 'documentId') ??
          (throw const FormatException('Missing document ID.')),
      revisionId =
          _revision(row) ?? (throw const FormatException('Invalid revision.')),
      filename =
          _field(row, 'filename') ??
          (throw const FormatException('Missing filename.'));
  final String documentId, revisionId, filename;
}

class SharedFile {
  SharedFile.fromJson(dynamic row)
    : filename = _field(row, 'filename'),
      shareId = _field(row, 'shareId'),
      revisionId = _revision(row),
      messageId = _field(row, 'messageId'),
      contentType = _field(row, 'contentType'),
      evidenceDate = _field(row, 'evidenceDate'),
      sharedByName = row is Map ? _field(row['sharedBy'], 'name') : null,
      sharedAt = _field(row, 'sharedAt'),
      size = row is Map && row['sizeBytes'] is int ? row['sizeBytes'] : null,
      available = row is Map && row['availability'] == 'available',
      actions = row is Map && row['actions'] is List
          ? Set<String>.from(row['actions'].whereType<String>())
          : {};
  final String? filename,
      shareId,
      revisionId,
      sharedAt,
      messageId,
      contentType,
      evidenceDate,
      sharedByName;
  final int? size;
  final bool available;
  final Set<String> actions;
  bool allows(String action) =>
      available &&
      shareId != null &&
      revisionId != null &&
      filename != null &&
      size != null &&
      size! >= 0 &&
      actions.contains(action);
}

class EvidencePage<T> {
  EvidencePage(dynamic json, T Function(dynamic) parse)
    : items = (json['items'] as List).map(parse).toList(),
      next = json['nextCursor'] as String?;
  final List<T> items;
  final String? next;
  static String path(String path, String? cursor) => Uri(
    path: path,
    queryParameters: {'limit': '25', 'cursor': ?cursor},
  ).toString();
}

class PendingShare {
  PendingShare(this.file, this.recipientId) : key = const Uuid().v4();
  final EligibleFile file;
  final String recipientId, key;
}

/// The app owns a single instance for this signed-in session. A lost response
/// can be retried after refreshing or reopening the consultation.
class EvidenceRepository {
  EvidenceRepository(this.session) : _generation = session.generation {
    session.addListener(_changed);
  }
  final SessionController session;
  final pending = <String, PendingShare>{};
  int _generation;
  void _changed() {
    if (!session.signedIn || _generation != session.generation) pending.clear();
    _generation = session.generation;
  }

  Future<void> send(String path, PendingShare share) => session.requestWithKey(
    'POST',
    '$path/messages',
    body: {
      'documentId': share.file.documentId,
      'expectedRevisionId': share.file.revisionId,
    },
    idempotencyKey: share.key,
  );
  void dispose() {
    session.removeListener(_changed);
    pending.clear();
  }
}

class EvidenceScope extends InheritedWidget {
  const EvidenceScope({
    super.key,
    required this.repository,
    required super.child,
  });
  final EvidenceRepository repository;
  static EvidenceRepository? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvidenceScope>()?.repository;
  @override
  bool updateShouldNotify(EvidenceScope oldWidget) =>
      repository != oldWidget.repository;
}
