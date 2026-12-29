import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'graph_labels.dart';
import 'graph_legend.dart';

// A missing item's or a date's sheet, as the web client's card for them (card-content.ts): what it is,
// its day and how far off, the line it came from, and what to do: Upload it for something missing,
// Confirm the date for a date the lawyer set. A document opens its own sheet instead.

/// "in 3 days", "today", "tomorrow"; null for a past date or anything but a date.
String? daysLeftLabel(BuildContext context, int? days) => switch (days) {
  null => null,
  0 => words(context, 'Today', '오늘', 'Ngayon'),
  1 => words(context, 'Tomorrow', '내일', 'Bukas'),
  _ => words(context, 'In $days days', '$days일 남음', 'Sa loob ng $days araw'),
};

Future<void> showMapItemSheet(
  BuildContext context, {
  required CaseMapItem item,
  required DateTime now,
  VoidCallback? onUpload,
  VoidCallback? onConfirmDate,
  VoidCallback? onAsk,
  List<({String key, String title})> linked = const [],
  ValueChanged<String>? onGoTo,
}) {
  final filipino = GraphLanguage.filipinoOf(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => GraphLanguage(
      filipino: filipino,
      child: Builder(
        builder: (context) => _MapItemSheet(
          item: item,
          now: now,
          onUpload: onUpload,
          onConfirmDate: onConfirmDate,
          onAsk: onAsk,
          linked: linked,
          onGoTo: onGoTo,
        ),
      ),
    ),
  );
}

class _MapItemSheet extends StatelessWidget {
  const _MapItemSheet({
    required this.item,
    required this.now,
    this.onUpload,
    this.onConfirmDate,
    this.onAsk,
    this.linked = const [],
    this.onGoTo,
  });
  final CaseMapItem item;
  final DateTime now;
  final VoidCallback? onUpload, onConfirmDate;

  /// What the item is linked to on the map: a chip each, that goes there.
  final List<({String key, String title})> linked;
  final ValueChanged<String>? onGoTo;

  /// Puts the item in the chat box, for a question about it; no button when null.
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final at = item.date == null ? null : DateTime.tryParse(item.date!);
    // A date is a day, stored as midnight UTC: its own day, whatever the phone's zone.
    final day = at == null
        ? null
        : DateFormat.yMMMMEEEEd(
            locale,
          ).format(item.kind == 'date' ? at.toUtc() : at.toLocal());
    final left = daysLeftLabel(context, daysLeft(item, now));
    final missing = item.kind == 'missing';
    return SafeArea(
      child: Padding(
        key: const Key('map-item-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LegendMark(item.status),
                const SizedBox(width: 8),
                Text(
                  missing
                      ? legendLabel(context, 'missing')
                      : statusLabel(context, item.status),
                  style: TextStyle(fontSize: 12, color: b.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
            if (day != null) ...[
              const SizedBox(height: 6),
              Text(
                left == null ? day : '$day · $left',
                style: TextStyle(fontSize: 14, color: b.muted),
              ),
            ],
            if (item.quote case final quote? when quote.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsetsDirectional.only(start: 10),
                decoration: BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(color: b.line, width: 3),
                  ),
                ),
                child: Text(
                  '“$quote”',
                  style: TextStyle(fontSize: 14, color: b.text),
                ),
              ),
            ],
            if (linked.isNotEmpty && onGoTo != null) ...[
              const SizedBox(height: 14),
              Text(
                words(context, 'Go to', '바로 가기', 'Pumunta sa'),
                style: TextStyle(fontSize: 12, color: b.muted),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final l in linked)
                    ActionChip(
                      key: Key('map-item-go-${l.key}'),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(l.title, overflow: TextOverflow.ellipsis),
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onGoTo!(l.key);
                      },
                    ),
                ],
              ),
            ],
            if (missing && onUpload != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('map-item-upload'),
                onPressed: () {
                  Navigator.of(context).pop();
                  onUpload!();
                },
                child: Text(words(context, 'Upload it', '업로드하기', 'I-upload')),
              ),
            ],
            if (item.kind == 'date' &&
                item.source == 'lawyer' &&
                onConfirmDate != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('map-item-confirm-date'),
                onPressed: () {
                  Navigator.of(context).pop();
                  onConfirmDate!();
                },
                child: Text(
                  words(
                    context,
                    'Confirm the date',
                    '날짜 확인하기',
                    'Kumpirmahin ang petsa',
                  ),
                ),
              ),
            ],
            if (onAsk != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('graph-ask-about'),
                onPressed: () {
                  Navigator.of(context).pop();
                  onAsk!();
                },
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(
                  words(
                    context,
                    'Ask about this',
                    '이 항목에 대해 묻기',
                    'Magtanong tungkol dito',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
