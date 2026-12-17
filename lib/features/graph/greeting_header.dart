import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../design_system/theme.dart';
import 'briefing_player.dart';
import 'graph_labels.dart';

// The greeting over the map, as the web client's greeting-header.tsx: today's date, "Good morning,
// Joel", how many things need the client this week, and Play today's briefing (only when there's
// something to brief). On a phone it folds to a pill; a tap opens the whole greeting above it.

/// "JR" from "Joel Ralph", "J" from "Joel"; null with no name.
String? initialsOf(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (parts.isEmpty) return null;
  return parts.take(2).map((w) => w[0].toUpperCase()).join();
}

String? _firstName(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  return parts.isEmpty ? null : parts.first;
}

/// "Good morning, Joel", or without a name "Good morning".
String greetingLine(BuildContext context, String? name, DateTime now) {
  final first = _firstName(name);
  return switch (greetingPart(now)) {
    GreetingPart.morning =>
      first == null
          ? words(context, 'Good morning', '좋은 아침입니다', 'Magandang umaga')
          : words(
              context,
              'Good morning, $first',
              '$first님, 좋은 아침입니다',
              'Magandang umaga, $first',
            ),
    GreetingPart.afternoon =>
      first == null
          ? words(context, 'Good afternoon', '안녕하세요', 'Magandang hapon')
          : words(
              context,
              'Good afternoon, $first',
              '$first님, 안녕하세요',
              'Magandang hapon, $first',
            ),
    GreetingPart.evening =>
      first == null
          ? words(context, 'Good evening', '좋은 저녁입니다', 'Magandang gabi')
          : words(
              context,
              'Good evening, $first',
              '$first님, 좋은 저녁입니다',
              'Magandang gabi, $first',
            ),
  };
}

/// "Nothing needs you this week", "1 thing needs you this week", "3 things need you this week".
String needsYouLine(BuildContext context, int count) => count == 0
    ? words(
        context,
        'Nothing needs you this week',
        '이번 주에 확인할 일이 없습니다',
        'Walang kailangan sa iyo ngayong linggo',
      )
    : count == 1
    ? words(
        context,
        '1 thing needs you this week',
        '이번 주에 확인할 일이 1건 있습니다',
        'May 1 bagay na kailangan sa iyo ngayong linggo',
      )
    : words(
        context,
        '$count things need you this week',
        '이번 주에 확인할 일이 $count건 있습니다',
        'May $count bagay na kailangan sa iyo ngayong linggo',
      );

class GreetingHeader extends StatefulWidget {
  const GreetingHeader({
    super.key,
    required this.name,
    required this.now,
    required this.needsYou,
    required this.canPlay,
    required this.onPlay,
    this.folded = true,
  });

  /// The signed-in client's name; null shows the greeting without one.
  final String? name;
  final DateTime now;

  /// How many things need the client this week ([needsYouCount]).
  final int needsYou;

  /// Whether today's briefing has a step to play.
  final bool canPlay;
  final VoidCallback onPlay;

  /// The pill (a phone); the whole card when false.
  final bool folded;

  @override
  State<GreetingHeader> createState() => _GreetingHeaderState();
}

class _GreetingHeaderState extends State<GreetingHeader> {
  bool _open = false;

  Widget _avatar(Brand b, String? initials) => initials == null
      ? const SizedBox.shrink()
      : Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          margin: const EdgeInsetsDirectional.only(end: 10),
          decoration: BoxDecoration(shape: BoxShape.circle, color: b.raised),
          child: Text(
            initials,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: b.muted,
            ),
          ),
        );

  Widget _playButton(BuildContext context, Brand b) => FilledButton.icon(
    key: const Key('briefing-play'),
    style: FilledButton.styleFrom(
      backgroundColor: b.text,
      foregroundColor: b.canvas,
    ),
    onPressed: () {
      setState(() => _open = false);
      widget.onPlay();
    },
    icon: const Icon(Icons.play_arrow, size: 18),
    label: Text(
      words(
        context,
        "Play today's briefing",
        '오늘의 브리핑 재생',
        'I-play ang buod ngayong araw',
      ),
    ),
  );

  Widget _card(BuildContext context, Brand b, {VoidCallback? onClose}) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final day = DateFormat.MMMMEEEEd(locale).format(widget.now);
    return Material(
      key: const Key('greeting-card'),
      color: b.panel,
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 300,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: b.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _avatar(b, initialsOf(widget.name)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(day, style: TextStyle(fontSize: 12, color: b.muted)),
                      Text(
                        greetingLine(context, widget.name, widget.now),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          height: 1.2,
                          color: b.text,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    tooltip: words(context, 'Close', '닫기', 'Isara'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              needsYouLine(context, widget.needsYou),
              key: const Key('greeting-needs-you'),
              style: TextStyle(fontSize: 14, color: b.muted),
            ),
            if (widget.canPlay) ...[
              const SizedBox(height: 12),
              _playButton(context, b),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (!widget.folded) return _card(context, b);
    final hello = greetingLine(context, widget.name, widget.now);
    final pill = Material(
      key: const Key('greeting-pill'),
      color: b.panel,
      elevation: 3,
      shape: StadiumBorder(side: BorderSide(color: b.line)),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(2, 2, 10, 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _avatar(b, initialsOf(widget.name)),
                      Flexible(
                        child: Text(
                          hello,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, color: b.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.canPlay)
              IconButton.filled(
                key: const Key('briefing-play-pill'),
                style: IconButton.styleFrom(
                  backgroundColor: b.text,
                  foregroundColor: b.canvas,
                ),
                tooltip: words(
                  context,
                  "Play today's briefing",
                  '오늘의 브리핑 재생',
                  'I-play ang buod ngayong araw',
                ),
                icon: const Icon(Icons.play_arrow, size: 18),
                onPressed: () {
                  setState(() => _open = false);
                  widget.onPlay();
                },
              ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_open) ...[
          TapRegion(
            onTapOutside: (_) => setState(() => _open = false),
            child: _card(
              context,
              b,
              onClose: () => setState(() => _open = false),
            ),
          ),
          const SizedBox(height: 8),
        ],
        pill,
      ],
    );
  }
}
