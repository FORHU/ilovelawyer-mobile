import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/date_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';

// By date as a timeline (Phase 6): the date groups in one row, oldest first, a Today mark on this
// week, and the viewport opening on it. Pure layout, no drawing.

const phoneRoom = RowRoom(
  width: 352,
  height: 420,
  labelWidths: {},
  labelHeight: 30,
  gap: 6,
  dotReach: 6,
);

List<({String key, List<String> documentIds})> groups(List<String> keys) => [
  for (final (i, k) in keys.indexed)
    (key: k, documentIds: [for (var n = 0; n <= i % 3; n++) '$k-$n']),
];

void main() {
  group('timeline room', () {
    test('one row, wider than a phone once past two and a half groups', () {
      final two = timelineRoom(phoneRoom, 2);
      expect(two.rows, 1);
      expect(two.width, phoneRoom.width);
      final six = timelineRoom(phoneRoom, 6);
      expect(six.width, closeTo(phoneRoom.width * 6 / 2.5, 1e-9));
      expect(six.height, phoneRoom.height);
      expect(timelineScrolls(2), isFalse);
      expect(timelineScrolls(3), isTrue);
    });

    test('the groups line up left to right in their order', () {
      final keys = [
        'date:2026-09',
        'date:2026-10',
        'date:2026-11',
        thisWeekKey,
        upcomingKey,
      ];
      final arranged = arrangeGroups(
        groups(keys),
        timelineRoom(phoneRoom, keys.length),
      );
      final boxes = arranged.boxes;
      expect([for (final b in boxes) b.key], keys);
      for (var i = 1; i < boxes.length; i++) {
        expect(boxes[i].y, closeTo(boxes.first.y, 1e-9));
        expect(boxes[i].x, greaterThan(boxes[i - 1].x));
      }
    });

    test('other groupings still wrap onto rows on a phone', () {
      final arranged = arrangeGroups(
        groups(['a', 'b', 'c', 'd', 'e', 'f']),
        phoneRoom,
      );
      final rows = {for (final b in arranged.boxes) b.y.toStringAsFixed(6)};
      expect(rows.length, greaterThan(1));
    });
  });

  group('timeline', () {
    GroupBox box(String key, double x, [double size = 2]) =>
        GroupBox(key, x, 0, size, size);

    test('none without groups', () {
      expect(timelineOf(const []), isNull);
    });

    test('today is this week, and the focus frames its group', () {
      final t = timelineOf([
        box('date:2026-10', 0),
        box('date:2026-11', 4),
        box(thisWeekKey, 8, 3),
        box(upcomingKey, 12),
      ])!;
      expect(t.today, 8);
      expect(t.focus.center, const Offset(8, 0));
      expect(t.focus.width, greaterThanOrEqualTo(3));
      expect(t.start, -1);
      expect(t.end, 13);
    });

    test('with nothing this week, today sits between past and upcoming', () {
      final t = timelineOf([
        box('date:2026-10', 0),
        box('date:2026-11', 4),
        box(upcomingKey, 10),
      ])!;
      // Between November's right edge (5) and Upcoming's left edge (9).
      expect(t.today, 7);
      expect(t.focus.center.dx, 7);
    });

    test('with everything in the past, today is past the end', () {
      final t = timelineOf([box('date:2026-10', 0), box('date:2026-11', 4)])!;
      expect(t.today, greaterThan(5));
      expect(t.end, t.today);
    });

    test('with everything still to come, today is before the start', () {
      final t = timelineOf([box(upcomingKey, 0)])!;
      expect(t.today, lessThan(-1));
      expect(t.start, t.today);
    });
  });

  group('viewport', () {
    const size = Size(400, 400);
    const whole = Rect.fromLTRB(-50, -5, 50, 5);

    test('a fit after a focused refit frames the focus, zoomed in', () {
      final v = GraphViewport()..room = size;
      v.refit(
        focus: Rect.fromCenter(
          center: const Offset(40, 0),
          width: 10,
          height: 10,
        ),
        maxZoom: todayZoom,
      );
      v.fit(whole, size);
      expect(v.fitted, isTrue);
      expect(v.zoom, closeTo(todayZoom, 1e-9));
      final centre = v.toScreen(40, 0);
      expect(centre.dx, closeTo(200, 1e-6));
      expect(centre.dy, closeTo(200, 1e-6));
    });

    test('the focus is used once; the whole case comes back', () {
      final v = GraphViewport()..room = size;
      v.refit(
        focus: Rect.fromCenter(
          center: const Offset(40, 0),
          width: 10,
          height: 10,
        ),
        maxZoom: todayZoom,
      );
      v.fit(whole, size);
      v.fitWhole();
      expect(v.zoom, closeTo(1, 1e-9));
      expect(v.toScreen(0, 0).dx, closeTo(200, 1e-6));
    });

    test('the zoom buttons step about the middle, within the limits', () {
      final v = GraphViewport()..room = size;
      v.fit(whole, size);
      v.zoomStep(1.8);
      expect(v.zoom, closeTo(1.8, 1e-9));
      expect(v.toScreen(0, 0).dx, closeTo(200, 1e-6));
      for (var i = 0; i < 10; i++) {
        v.zoomStep(1.8);
      }
      expect(v.zoom, closeTo(maxZoom, 1e-9));
    });

    test('a frame never zooms out past the whole case', () {
      final v = GraphViewport()..room = size;
      v.fit(whole, size);
      v.frame(const Rect.fromLTRB(-500, -500, 500, 500));
      expect(v.zoom, closeTo(1, 1e-9));
    });
  });
}
