import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/briefing_player.dart';
import 'package:ilovelawyer_mobile/features/graph/case_map.dart';

// The web client's lib/cases/__tests__/briefing.test.ts and briefing-bar.test.ts, ported. Made-up
// items only.

final now = DateTime.utc(2026, 12, 16, 9);

CaseMapItem item({
  String id = 'doc:x',
  String kind = 'doc',
  String title = 'A document',
  String? date,
  String? addedAt = '2026-12-01T00:00:00.000Z',
  String status = 'seen',
  String? documentId,
}) => CaseMapItem(
  id: id,
  kind: kind,
  title: title,
  date: date,
  addedAt: addedAt,
  status: status,
  parts: 1,
  documentId: documentId,
);

CaseMapItem date(String id, String day, [String? title]) => item(
  id: 'date:$id',
  kind: 'date',
  title: title ?? id,
  date: '${day}T00:00:00.000Z',
  status: 'need',
);
CaseMapItem missing(String id, String? addedAt) => item(
  id: 'missing:$id',
  kind: 'missing',
  title: id,
  status: 'missing',
  addedAt: addedAt,
);
CaseMapItem fresh(String id, String addedAt) => item(
  id: 'doc:$id',
  title: id,
  status: 'new',
  addedAt: addedAt,
  documentId: id,
);

List<(BriefingKind, String)> kinds(List<BriefingStep> steps) => [
  for (final s in steps) (s.kind, s.title),
];

void main() {
  group("today's briefing", () {
    test('dates due in the next 7 days come first, soonest first', () {
      final steps = buildBriefing([
        date('hearing', '2026-12-22'),
        date('reply', '2026-12-18'),
        missing('lease', null),
      ], now);
      expect(steps.take(2), const [
        BriefingStep(
          itemId: 'date:reply',
          kind: BriefingKind.due,
          title: 'reply',
          days: 2,
        ),
        BriefingStep(
          itemId: 'date:hearing',
          kind: BriefingKind.due,
          title: 'hearing',
          days: 6,
        ),
      ]);
    });

    test(
      'a date due today is 0 days away; past or more than 7 days out are left out',
      () {
        final steps = buildBriefing([
          date('today', '2026-12-16'),
          date('past', '2026-12-10'),
          date('far', '2026-12-24'),
        ], now);
        expect(steps, const [
          BriefingStep(
            itemId: 'date:today',
            kind: BriefingKind.due,
            title: 'today',
            days: 0,
          ),
        ]);
      },
    );

    test('then open missing items, oldest added first', () {
      final steps = buildBriefing([
        missing('late', '2026-12-10T00:00:00.000Z'),
        missing('unknown', null),
        missing('early', '2026-12-02T00:00:00.000Z'),
        date('d', '2026-12-17'),
      ], now);
      expect(kinds(steps), [
        (BriefingKind.due, 'd'),
        (BriefingKind.missing, 'early'),
        (BriefingKind.missing, 'late'),
        (BriefingKind.missing, 'unknown'),
      ]);
      expect(steps[1].days, isNull);
    });

    test('then new items, newest first', () {
      final steps = buildBriefing([
        fresh('old', '2026-12-14T00:00:00.000Z'),
        fresh('newest', '2026-12-16T08:00:00.000Z'),
        missing('m', null),
      ], now);
      expect(
        [for (final s in steps) (s.kind, s.itemId)],
        [
          (BriefingKind.missing, 'missing:m'),
          (BriefingKind.fresh, 'newest'),
          (BriefingKind.fresh, 'old'),
        ],
      );
    });

    test("a step points at the item's dot: a document by its id", () {
      expect(
        buildBriefing([fresh('d1', '2026-12-15T00:00:00.000Z')], now)[0].itemId,
        'd1',
      );
    });

    test('never more than 5 steps', () {
      final items = [
        for (var i = 0; i < 9; i++)
          missing('m$i', '2026-12-0${i + 1}T00:00:00.000Z'),
      ];
      expect(buildBriefing(items, now), hasLength(5));
      expect(buildBriefing(items, now, max: 3), hasLength(3));
    });

    test('an empty case gives no steps and needsYouCount 0', () {
      expect(buildBriefing(const [], now), isEmpty);
      expect(needsYouCount(const [], now), 0);
    });

    test('dates without a day give no steps', () {
      expect(
        buildBriefing([item(id: 'date:n', kind: 'date', status: 'none')], now),
        isEmpty,
      );
    });

    test(
      'on a quiet day still plays: dates coming up, soonest first, then the latest added',
      () {
        final later = item(
          id: 'date:hearing',
          kind: 'date',
          title: 'hearing',
          date: '2027-01-20T00:00:00.000Z',
          status: 'none',
        );
        final soon = item(
          id: 'date:tenancy',
          kind: 'date',
          title: 'tenancy',
          date: '2026-12-30T00:00:00.000Z',
          status: 'none',
        );
        final past = item(
          id: 'date:old',
          kind: 'date',
          title: 'old',
          date: '2026-01-01T00:00:00.000Z',
          status: 'none',
        );
        final older = item(
          id: 'doc:a',
          title: 'a',
          addedAt: '2026-12-01T00:00:00.000Z',
          documentId: 'a',
        );
        final newer = item(
          id: 'doc:b',
          title: 'b',
          addedAt: '2026-12-10T00:00:00.000Z',
          documentId: 'b',
        );
        expect(buildBriefing([older, later, newer, past, soon], now), const [
          BriefingStep(
            itemId: 'date:tenancy',
            kind: BriefingKind.upcoming,
            title: 'tenancy',
            days: 14,
          ),
          BriefingStep(
            itemId: 'date:hearing',
            kind: BriefingKind.upcoming,
            title: 'hearing',
            days: 35,
          ),
          BriefingStep(itemId: 'b', kind: BriefingKind.recent, title: 'b'),
          BriefingStep(itemId: 'a', kind: BriefingKind.recent, title: 'a'),
        ]);
        // Anything that needs the client comes instead.
        expect(
          buildBriefing([
            older,
            soon,
            missing('m', null),
          ], now).map((s) => s.kind),
          [BriefingKind.missing],
        );
      },
    );

    test(
      'needsYouCount counts dates due this week and missing items, not new ones',
      () {
        expect(
          needsYouCount([
            date('a', '2026-12-18'),
            date('far', '2026-12-30'),
            missing('m', null),
            fresh('n', '2026-12-15T00:00:00.000Z'),
          ], now),
          2,
        );
      },
    );

    test(
      "goes by the map's own marks: an item kept new for this visit stays a new step",
      () {
        final reloaded = item(
          id: 'doc:up',
          title: 'up',
          status: 'seen',
          addedAt: '2026-12-16T08:00:00.000Z',
          documentId: 'up',
        );
        expect(buildBriefing([reloaded], now).map((s) => s.kind), [
          BriefingKind.recent,
        ]);
        expect(buildBriefing([reloaded], now, statusOf: {'up': 'new'}), const [
          BriefingStep(itemId: 'up', kind: BriefingKind.fresh, title: 'up'),
        ]);
      },
    );

    test('a date counts as due only while it needs the client', () {
      final settled = item(
        id: 'date:s',
        kind: 'date',
        title: 's',
        date: '2026-12-18T00:00:00.000Z',
        status: 'none',
      );
      expect(buildBriefing([settled], now).map((s) => s.kind), [
        BriefingKind.upcoming,
      ]);
      expect(needsYouCount([settled, missing('m', null)], now), 1);
    });

    test(
      'greetingPart: 04:59 evening, 05:00 morning, 12:00 afternoon, 18:00 evening',
      () {
        DateTime at(int h, int m) => DateTime(2026, 12, 16, h, m);
        expect(greetingPart(at(4, 59)), GreetingPart.evening);
        expect(greetingPart(at(5, 0)), GreetingPart.morning);
        expect(greetingPart(at(11, 59)), GreetingPart.morning);
        expect(greetingPart(at(12, 0)), GreetingPart.afternoon);
        expect(greetingPart(at(17, 59)), GreetingPart.afternoon);
        expect(greetingPart(at(18, 0)), GreetingPart.evening);
      },
    );
  });

  group('the briefing player', () {
    const steps = [
      BriefingStep(itemId: 'a', kind: BriefingKind.missing, title: 'a'),
      BriefingStep(itemId: 'b', kind: BriefingKind.missing, title: 'b'),
      BriefingStep(itemId: 'c', kind: BriefingKind.missing, title: 'c'),
    ];

    test('skipOffMap moves past a step whose item left the map', () {
      const state = BriefingState(steps: steps);
      expect(skipOffMap(state, (_) => true), same(state));
      expect(skipOffMap(state, (k) => k != 'a')!.index, 1);
      expect(skipOffMap(state, (k) => k == 'never'), isNull);
      final paused = skipOffMap(
        const BriefingState(steps: steps, paused: true),
        (k) => k == 'c',
      )!;
      expect((paused.index, paused.quiet), (2, true));
    });

    testWidgets('shows each step, moves on by itself, and ends once', (
      tester,
    ) async {
      {
        final shown = <String>[];
        var ended = 0;
        final player = BriefingPlayer(
          isOnMap: (_) => true,
          onShow: shown.add,
          onEnd: () => ended++,
        );
        player.play(steps);
        expect(shown, ['a']);
        await tester.pump(briefingStepTime);
        expect(shown, ['a', 'b']);
        player.togglePause();
        await tester.pump(briefingStepTime * 3);
        expect(shown, ['a', 'b']);
        player.togglePause();
        player.next();
        expect(shown, ['a', 'b', 'c']);
        expect(player.state!.last, isTrue);
        player.next();
        expect(player.playing, isFalse);
        expect(ended, 1);
        player.close();
        expect(ended, 1);
        player.dispose();
      }
    });

    testWidgets('never moves on by itself under reduced motion', (
      tester,
    ) async {
      {
        final shown = <String>[];
        final player = BriefingPlayer(
          isOnMap: (_) => true,
          onShow: shown.add,
          onEnd: () {},
        )..autoAdvance = false;
        player.play(steps);
        await tester.pump(briefingStepTime * 4);
        expect(shown, ['a']);
        player.dispose();
      }
    });
  });
}
