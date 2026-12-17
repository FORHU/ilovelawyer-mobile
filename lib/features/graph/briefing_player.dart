import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'graph_labels.dart';

// Today's briefing on the Graph tab, as the web client's lib/cases/briefing.ts and briefing-bar.tsx:
// a short tour of what needs the client, built from the case map by fixed rules (no AI). Dates due
// within a week come first, soonest first; then what's still missing, oldest first; then what's new,
// newest first. On a quiet day it still plays: the dates coming up, soonest first, then the latest
// items added.

/// A date this many days away, or nearer, needs the client this week (as the API's NEED_WITHIN_DAYS).
const dueWithinDays = 7;
const briefingMaxSteps = 5;

/// How long each step stays before the briefing moves on (the design's 6.5 s).
const briefingStepTime = Duration(milliseconds: 6500);

enum BriefingKind { due, missing, fresh, upcoming, recent }

class BriefingStep {
  const BriefingStep({
    required this.itemId,
    required this.kind,
    required this.title,
    this.days,
  });

  /// The item's dot on the canvas (nodeKeyOf).
  final String itemId;
  final BriefingKind kind;
  final String title;

  /// For a due or upcoming date, the days left (0 is today); null otherwise.
  final int? days;

  @override
  bool operator ==(Object other) =>
      other is BriefingStep &&
      other.itemId == itemId &&
      other.kind == kind &&
      other.title == title &&
      other.days == days;

  @override
  int get hashCode => Object.hash(itemId, kind, title, days);

  @override
  String toString() => 'BriefingStep($itemId, ${kind.name}, $title, $days)';
}

String _statusIn(CaseMapItem item, Map<String, String>? statusOf) =>
    statusOf?[nodeKeyOf(item)] ?? item.status;

/// A date that needs the client (as the Needs you filter has it) and falls from today to
/// [dueWithinDays] days out: its days left, else null.
int? _dueIn(CaseMapItem item, DateTime now, Map<String, String>? statusOf) {
  if (item.kind != 'date' || _statusIn(item, statusOf) != 'need') return null;
  final left = daysLeft(item, now);
  return left != null && left <= dueWithinDays ? left : null;
}

DateTime? _added(CaseMapItem item) =>
    item.addedAt == null ? null : DateTime.tryParse(item.addedAt!);

/// Oldest first, or newest first with [newest]; an item with no date added goes last either way.
int Function(CaseMapItem, CaseMapItem) _byAdded(bool newest) => (a, b) {
  final ta = _added(a), tb = _added(b);
  if (ta == null || tb == null) return ta == null ? (tb == null ? 0 : 1) : -1;
  return newest ? tb.compareTo(ta) : ta.compareTo(tb);
};

/// A stable sort: Dart's List.sort isn't, and the web's is.
List<T> _sorted<T>(Iterable<T> items, int Function(T, T) compare) {
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in indexed) item];
}

/// [statusOf] is the map's own marks, so an item kept new for this visit stays new.
List<BriefingStep> buildBriefing(
  List<CaseMapItem> items,
  DateTime now, {
  int max = briefingMaxSteps,
  Map<String, String>? statusOf,
}) {
  BriefingStep step(CaseMapItem item, BriefingKind kind, [int? days]) =>
      BriefingStep(
        itemId: nodeKeyOf(item),
        kind: kind,
        title: item.title,
        days: days,
      );
  final due = [
    for (final (item, days) in _sorted([
      for (final item in items)
        if (_dueIn(item, now, statusOf) case final days?) (item, days),
    ], (a, b) => a.$2.compareTo(b.$2)))
      step(item, BriefingKind.due, days),
  ];
  final missing = [
    for (final item in _sorted(
      items.where((i) => _statusIn(i, statusOf) == 'missing'),
      _byAdded(false),
    ))
      step(item, BriefingKind.missing),
  ];
  final fresh = [
    for (final item in _sorted(
      items.where((i) => _statusIn(i, statusOf) == 'new'),
      _byAdded(true),
    ))
      step(item, BriefingKind.fresh),
  ];
  final room = max < 0 ? 0 : max;
  final busy = [...due, ...missing, ...fresh];
  if (busy.isNotEmpty) return busy.take(room).toList();
  // A quiet day: what's coming up, then what was added last.
  final upcoming = [
    for (final (item, days) in _sorted([
      for (final item in items)
        if (item.kind == 'date')
          if (daysLeft(item, now) case final days?) (item, days),
    ], (a, b) => a.$2.compareTo(b.$2)))
      step(item, BriefingKind.upcoming, days),
  ];
  final shown = {for (final s in upcoming) s.itemId};
  final recent = [
    for (final item in _sorted(
      items.where(
        (i) =>
            i.kind != 'date' &&
            i.kind != 'missing' &&
            !shown.contains(nodeKeyOf(i)) &&
            _added(i) != null,
      ),
      _byAdded(true),
    ))
      step(item, BriefingKind.recent),
  ];
  return [...upcoming, ...recent].take(room).toList();
}

/// How many things need the client this week: dates due within a week and missing items.
int needsYouCount(
  List<CaseMapItem> items,
  DateTime now, {
  Map<String, String>? statusOf,
}) => items
    .where(
      (item) =>
          _statusIn(item, statusOf) == 'missing' ||
          _dueIn(item, now, statusOf) != null,
    )
    .length;

enum GreetingPart { morning, afternoon, evening }

/// The greeting by the viewer's own clock: morning from 05:00, afternoon from 12:00, evening from
/// 18:00.
GreetingPart greetingPart(DateTime now) {
  final hour = now.hour;
  if (hour >= 5 && hour < 12) return GreetingPart.morning;
  if (hour >= 12 && hour < 18) return GreetingPart.afternoon;
  return GreetingPart.evening;
}

/// Where the briefing is. [quiet] means the step was reached by skipping past an item that left the
/// map while paused: it isn't shown until the client resumes or presses Next.
class BriefingState {
  const BriefingState({
    required this.steps,
    this.index = 0,
    this.paused = false,
    this.quiet = false,
  });
  final List<BriefingStep> steps;
  final int index;
  final bool paused, quiet;
  BriefingStep get step => steps[index];
  bool get last => index == steps.length - 1;

  BriefingState copyWith({int? index, bool? paused, bool? quiet}) =>
      BriefingState(
        steps: steps,
        index: index ?? this.index,
        paused: paused ?? this.paused,
        quiet: quiet ?? this.quiet,
      );
}

/// Past a step whose item has left the map, to the next one still on it (null past the end).
/// Skipping while paused is quiet. The same state when the step's item is still there.
BriefingState? skipOffMap(BriefingState state, bool Function(String) isOnMap) {
  if (isOnMap(state.step.itemId)) return state;
  for (var i = state.index + 1; i < state.steps.length; i++) {
    if (isOnMap(state.steps[i].itemId)) {
      return state.copyWith(index: i, quiet: state.paused);
    }
  }
  return null;
}

/// Plays today's briefing: each step shows its item ([onShow]), then moves on after
/// [briefingStepTime] unless paused, or never by itself when [autoAdvance] is off (reduced motion).
/// A step whose item has left the map ([isOnMap]) is skipped. Ending it calls [onEnd] once.
class BriefingPlayer extends ChangeNotifier {
  BriefingPlayer({
    required this.isOnMap,
    required this.onShow,
    required this.onEnd,
    this.stepTime = briefingStepTime,
  });

  bool Function(String key) isOnMap;
  void Function(String key) onShow;
  VoidCallback onEnd;
  final Duration stepTime;

  /// Off under reduced motion: the client moves on with Next.
  bool autoAdvance = true;

  BriefingState? _state;
  Timer? _timer;
  bool _disposed = false;

  BriefingState? get state => _state;
  bool get playing => _state != null;

  void play(List<BriefingStep> steps) {
    if (steps.isEmpty) return;
    _set(BriefingState(steps: steps));
  }

  void next() {
    final s = _state;
    if (s == null) return;
    _set(
      s.index + 1 < s.steps.length
          ? s.copyWith(index: s.index + 1, quiet: false)
          : null,
    );
  }

  void togglePause() {
    final s = _state;
    if (s != null) _set(s.copyWith(paused: !s.paused, quiet: false));
  }

  /// Pauses it, as a sheet opening over the map does.
  void pause() {
    final s = _state;
    if (s != null && !s.paused) _set(s.copyWith(paused: true));
  }

  void close() => _set(null);

  /// Looks again at whether the step's item is still on the map, as after a filter or a reload.
  void recheck() {
    final s = _state;
    if (s != null) _set(s);
  }

  void _set(BriefingState? to) {
    final before = _state;
    var state = to;
    if (state != null) state = skipOffMap(state, isOnMap);
    _state = state;
    _timer?.cancel();
    _timer = null;
    if (state == null) {
      if (before != null) onEnd();
    } else {
      final moved =
          before == null ||
          before.index != state.index ||
          before.quiet != state.quiet;
      if (moved && !state.quiet) onShow(state.step.itemId);
      if (!state.paused && autoAdvance) {
        _timer = Timer(stepTime, () {
          if (!_disposed) next();
        });
      }
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// The words for a step: "Hearing is due in 3 days".
String briefingLine(BuildContext context, BriefingStep step) {
  final t = step.title;
  final d = step.days;
  return switch (step.kind) {
    BriefingKind.due when d == 0 => words(
      context,
      '$t is due today',
      '$t 기한이 오늘입니다',
      'Ngayon ang takdang araw ng $t',
    ),
    BriefingKind.due when d == 1 => words(
      context,
      '$t is due tomorrow',
      '$t 기한이 내일입니다',
      'Bukas ang takdang araw ng $t',
    ),
    BriefingKind.due => words(
      context,
      '$t is due in $d days',
      '$t 기한이 $d일 남았습니다',
      'Ang $t ay sa loob ng $d araw',
    ),
    BriefingKind.missing => words(
      context,
      'We still need $t',
      '$t이(가) 아직 필요합니다',
      'Kailangan pa namin ang $t',
    ),
    BriefingKind.upcoming when d == 0 => words(
      context,
      '$t is today',
      '$t은(는) 오늘입니다',
      'Ngayon ang $t',
    ),
    BriefingKind.upcoming => words(
      context,
      '$t is coming up in $d days',
      '$t까지 $d일 남았습니다',
      'Darating ang $t sa loob ng $d araw',
    ),
    BriefingKind.recent => words(
      context,
      '$t is on your case',
      '$t이(가) 사건에 있습니다',
      'Nasa iyong kaso ang $t',
    ),
    BriefingKind.fresh => words(
      context,
      '$t was added',
      '$t이(가) 추가되었습니다',
      'Naidagdag ang $t',
    ),
  };
}

/// The dark bar at the bottom of the map while the briefing plays.
class BriefingBar extends StatelessWidget {
  const BriefingBar({super.key, required this.player});
  final BriefingPlayer player;

  @override
  Widget build(BuildContext context) {
    final state = player.state;
    if (state == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    final line = briefingLine(context, state.step);
    final heading = words(
      context,
      "Today's briefing · ${state.index + 1} of ${state.steps.length}",
      '오늘의 브리핑 · ${state.steps.length}개 중 ${state.index + 1}번째',
      'Buod ngayong araw · ${state.index + 1} sa ${state.steps.length}',
    );
    final onInk = b.canvas;
    return Semantics(
      container: true,
      label: words(context, "Today's briefing", '오늘의 브리핑', 'Buod ngayong araw'),
      child: Material(
        key: const Key('briefing-bar'),
        color: b.text,
        elevation: 6,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            heading.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                              color: onInk.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        for (final (i, _) in state.steps.indexed)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: onInk.withValues(
                                alpha: i == state.index
                                    ? 1
                                    : i < state.index
                                    ? 0.5
                                    : 0.2,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        line,
                        key: const Key('briefing-line'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: onInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('briefing-pause'),
                color: onInk,
                tooltip: state.paused
                    ? words(
                        context,
                        'Resume briefing',
                        '브리핑 계속',
                        'Ituloy ang buod',
                      )
                    : words(
                        context,
                        'Pause briefing',
                        '브리핑 일시정지',
                        'I-pause ang buod',
                      ),
                icon: Icon(state.paused ? Icons.play_arrow : Icons.pause),
                onPressed: player.togglePause,
              ),
              FilledButton(
                key: const Key('briefing-next'),
                style: FilledButton.styleFrom(
                  backgroundColor: onInk,
                  foregroundColor: b.text,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: player.next,
                child: Text(
                  state.last
                      ? words(context, 'Finish', '마치기', 'Tapusin')
                      : words(context, 'Next', '다음', 'Susunod'),
                ),
              ),
              IconButton(
                key: const Key('briefing-close'),
                color: onInk,
                tooltip: words(
                  context,
                  'Close briefing',
                  '브리핑 닫기',
                  'Isara ang buod',
                ),
                icon: const Icon(Icons.close),
                onPressed: player.close,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
