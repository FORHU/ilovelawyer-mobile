import 'dart:math' as math;
import 'dart:ui';

import 'graph_groups.dart';

// By date as a timeline, as the prototype's case map lays it out: the date groups in one row, oldest
// on the left, then this week, then anything dated later, with a gold Today mark where the client
// is now. The map opens zoomed on this week, so today is in view, and the client pinches out to see
// the whole case by date. Pure functions from the groups' boxes to places, so they test without
// drawing.

/// The groups a phone shows across its width before the timeline runs past the screen.
const timelineGroupsPerScreen = 2.5;

/// How far the map zooms in on this week, against the scale that fits the whole timeline: the
/// prototype opens its case map at 2.6.
const todayZoom = 2.6;

/// The key of the date group that holds this week.
const thisWeekKey = 'date:thisWeek';

/// The key of the date group for anything dated after this week.
const upcomingKey = 'date:upcoming';

/// The room for a timeline of [groups] date groups: one row, as wide as it needs to give each
/// group about a phone's [timelineGroupsPerScreen]th of the screen.
RowRoom timelineRoom(RowRoom room, int groups) => RowRoom(
  width: room.width * math.max(1, groups / timelineGroupsPerScreen),
  height: room.height,
  labelWidths: room.labelWidths,
  labelHeight: room.labelHeight,
  gap: room.gap,
  dotReach: room.dotReach,
  rows: 1,
);

/// Whether the timeline runs past one screen, so the map should open on this week rather than on
/// the whole case.
bool timelineScrolls(int groups) => groups > timelineGroupsPerScreen;

/// The timeline under the date groups, in graph units: the line through the groups' middles, from
/// the first group's left edge to the last one's right, the row's top and bottom, where today is,
/// and the part of the map that frames today.
class Timeline {
  const Timeline({
    required this.y,
    required this.start,
    required this.end,
    required this.top,
    required this.bottom,
    required this.today,
    required this.focus,
  });

  final double y, start, end, top, bottom;

  /// Where the Today mark goes across the timeline.
  final double today;

  /// What the map frames to show today: this week's group, or where this week would be.
  final Rect focus;
}

/// The timeline for date groups laid out in one row, or null with no groups. Today is this week's
/// group when there is one; otherwise between the last past group and the first one still to
/// come, or past the end of the row when everything is in the past.
Timeline? timelineOf(List<GroupBox> boxes) {
  if (boxes.isEmpty) return null;
  double left(GroupBox b) => b.x - b.width / 2;
  double right(GroupBox b) => b.x + b.width / 2;
  final top = boxes.map((b) => b.y - b.height / 2).reduce(math.min);
  final bottom = boxes.map((b) => b.y + b.height / 2).reduce(math.max);
  final y = (top + bottom) / 2;
  final start = left(boxes.first), end = right(boxes.last);
  final rowHeight = math.max(bottom - top, 1.0);

  final week = boxes.where((b) => b.key == thisWeekKey).firstOrNull;
  final upcomingAt = boxes.indexWhere((b) => b.key == upcomingKey);
  final double today;
  final Rect focus;
  if (week != null) {
    today = week.x;
    focus = Rect.fromCenter(
      center: Offset(week.x, week.y),
      width: math.max(week.width, rowHeight) * 1.5,
      height: math.max(week.height, rowHeight) * 1.5,
    );
  } else {
    final past = upcomingAt == -1 ? boxes : boxes.sublist(0, upcomingAt);
    final next = upcomingAt == -1 ? null : boxes[upcomingAt];
    if (past.isEmpty) {
      today = left(next!) - rowHeight * 0.25;
    } else if (next == null) {
      today = right(past.last) + rowHeight * 0.25;
    } else {
      today = (right(past.last) + left(next)) / 2;
    }
    focus = Rect.fromCenter(
      center: Offset(today, y),
      width: rowHeight * 1.5,
      height: rowHeight * 1.5,
    );
  }
  return Timeline(
    y: y,
    start: math.min(start, today),
    end: math.max(end, today),
    top: top,
    bottom: bottom,
    today: today,
    focus: focus,
  );
}
