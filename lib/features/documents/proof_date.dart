import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

typedef ProofDate = ({String date, String purpose});

/// One clear date from a waiting file, or null when it isn't one (a bad day, no purpose).
ProofDate? _proofDate(Object? raw) {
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

/// Every clear date found in a waiting file, in its order (`dateSuggestions`, ilovelawyer-api#930),
/// or the one date an older API offers (`dateSuggestion`), as the web's datesOf.
List<ProofDate> suggestedProofDates(Map<dynamic, dynamic> draft) {
  final many = draft['dateSuggestions'];
  if (many is List) {
    final out = <ProofDate>[];
    for (final raw in many) {
      final date = _proofDate(raw);
      if (date != null && !out.contains(date)) out.add(date);
    }
    return out;
  }
  final one = _proofDate(draft['dateSuggestion']);
  return one == null ? const [] : [one];
}

/// The first date a waiting file offers, or null.
ProofDate? suggestedProofDate(Map<dynamic, dynamic> draft) {
  final dates = suggestedProofDates(draft);
  return dates.isEmpty ? null : dates.first;
}

/// Whether two reads of a waiting file offer the same dates.
bool sameProofDates(Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) =>
    listEquals(suggestedProofDates(a), suggestedProofDates(b));

/// The ticked dates the file still offers, in its order.
List<ProofDate> stillOffered(
  List<ProofDate>? chosen,
  Map<dynamic, dynamic> draft,
) => [
  for (final date in suggestedProofDates(draft))
    if (chosen?.contains(date) ?? false) date,
];

/// The confirm body: every ticked date as `events`, and one date the older way too, for an API
/// that takes no more. No date leaves the timeline alone.
Map<String, Object?> proofDateConfirmation(
  List<ProofDate>? chosen,
  Map<dynamic, dynamic> draft,
) {
  final dates = stillOffered(chosen, draft);
  if (dates.isEmpty) return {'eventDate': null};
  return {
    'events': [
      for (final d in dates) {'date': d.date, 'purpose': d.purpose},
    ],
    if (dates.length == 1) ...{
      'eventDate': dates.first.date,
      'eventPurpose': dates.first.purpose,
    },
  };
}

/// A box for each date found in the file: the client ticks the ones to add to the timeline.
class ProofDateChoice extends StatelessWidget {
  const ProofDateChoice({
    super.key,
    required this.draft,
    required this.chosen,
    required this.onChanged,
  });
  final Map<dynamic, dynamic> draft;
  final List<ProofDate>? chosen;
  final ValueChanged<List<ProofDate>>? onChanged;
  @override
  Widget build(BuildContext context) {
    final dates = suggestedProofDates(draft);
    if (dates.isEmpty) return const SizedBox.shrink();
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    final ticked = stillOffered(chosen, draft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, date) in dates.indexed)
          CheckboxListTile(
            key: ValueKey(
              i == 0
                  ? 'proof-date-${draft['id']}'
                  : 'proof-date-${draft['id']}-$i',
            ),
            contentPadding: EdgeInsets.zero,
            title: Text(
              ko ? '타임라인에 ${date.date} 추가' : 'Add ${date.date} to the timeline',
            ),
            subtitle: Text(
              '${ko ? '자료에서 찾은 날짜' : 'Date found on proof'} · ${date.purpose}',
            ),
            value: ticked.contains(date),
            onChanged: onChanged == null
                ? null
                : (v) => onChanged!([
                    for (final d in dates)
                      if (d == date ? v == true : ticked.contains(d)) d,
                  ]),
          ),
      ],
    );
  }
}
