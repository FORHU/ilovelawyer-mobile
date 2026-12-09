import '../cases/case_repository.dart';

class UpfrontApproval {
  UpfrontApproval.fromJson(Json json)
    : consentVersion = _text(json['consentVersion']),
      sharingVersion = _text(json['sharingVersion']),
      permissions = (json['approvalPermissions'] as List).cast<Json>() {
    if (json['mode'] != 'SCOPED_V1' ||
        permissions.length != 2 ||
        !permissions.map((row) => row['purpose']).toSet().containsAll({
          'APPROVAL_CASE',
          'APPROVAL_SENSITIVE',
        })) {
      throw const FormatException('Invalid approval permissions');
    }
    for (final permission in permissions) {
      _text(permission['text']);
    }
  }

  final String consentVersion, sharingVersion;
  final List<Json> permissions;

  Json envelope(String token) => {
    'sharingVersion': sharingVersion,
    'purposes': permissions.map((row) => row['purpose']).toList(),
    'scopeToken': token,
  };
}

class ConsultationConsentScope {
  ConsultationConsentScope.fromJson(Json json)
    : token = _text(json['scopeToken']),
      expiresAt = DateTime.parse(_text(json['expiresAt'])),
      summary = _text(json['summary']),
      lawyerId = _text(json['lawyer']['id']),
      lawyerName = _text(json['lawyer']['name']),
      documents = (json['documents'] as List).cast<Json>(),
      shareConversation = json['shareConversation'] as bool {
    for (final document in documents) {
      _text(document['id']);
      _text(document['name']);
    }
  }

  final String token, summary, lawyerId, lawyerName;
  final DateTime expiresAt;
  final List<Json> documents;
  final bool shareConversation;

  bool get current => expiresAt.isAfter(DateTime.now());
}

String _text(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value;
  throw const FormatException('Incomplete consultation consent');
}
