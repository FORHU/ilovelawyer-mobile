import 'package:flutter/material.dart';

typedef ProofDate = ({String date, String purpose});

ProofDate? suggestedProofDate(Map<dynamic, dynamic> draft) {
  final raw = draft['dateSuggestion'];
  if (raw is! Map || raw['date'] is! String || raw['purpose'] is! String) {
    return null;
  }
  final date = raw['date'] as String;
  final purpose = (raw['purpose'] as String).trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) || purpose.isEmpty) {
    return null;
  }
  final parsed = DateTime.tryParse(date);
  if (parsed == null || parsed.toIso8601String().split('T').first != date) {
    return null;
  }
  return (date: date, purpose: purpose);
}

Map<String, Object?> proofDateConfirmation(
  ProofDate? chosen,
  Map<dynamic, dynamic> draft,
) {
  if (chosen == null || suggestedProofDate(draft) != chosen) {
    return {'eventDate': null};
  }
  return {'eventDate': chosen.date, 'eventPurpose': chosen.purpose};
}

class ProofDateChoice extends StatelessWidget {
  const ProofDateChoice({
    super.key,
    required this.draft,
    required this.chosen,
    required this.onChanged,
  });
  final Map<dynamic, dynamic> draft;
  final ProofDate? chosen;
  final ValueChanged<ProofDate?>? onChanged;
  @override
  Widget build(BuildContext context) {
    final suggestion = suggestedProofDate(draft);
    if (suggestion == null) return const SizedBox.shrink();
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    return CheckboxListTile(
      key: ValueKey('proof-date-${draft['id']}'),
      contentPadding: EdgeInsets.zero,
      title: Text(
        ko
            ? '타임라인에 ${suggestion.date} 추가'
            : 'Add ${suggestion.date} to the timeline',
      ),
      subtitle: Text(
        '${ko ? '자료에서 찾은 날짜' : 'Date found on proof'} · ${suggestion.purpose}',
      ),
      value: chosen == suggestion,
      onChanged: onChanged == null
          ? null
          : (v) => onChanged!(v == true ? suggestion : null),
    );
  }
}
