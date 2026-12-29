import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/date_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/home/home_page.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

import 'case_map_page_test.dart' show mapItem, phone, canvas;
import 'graph_page_fixtures.dart';

// Home's case map (Phase 6): By date as a timeline that opens on this week, Today taking the map
// there, the zoom buttons, a missing item's Go to chips and the case switcher. Made-up items only;
// the clock is Tuesday 1 December 2026, so this week runs from 30 November to 6 December.

/// A case map with no graph: items across four months, this week and later.
FakeCase timelineCase({List<Object> links = const []}) => FakeCase()
  ..graph = Exception('graph off')
  ..map = {
    'items': [
      mapItem(
        'doc:s',
        'doc',
        'Tenancy agreement',
        documentId: 's',
        date: '2026-09-10T00:00:00.000Z',
      ),
      mapItem(
        'doc:o',
        'doc',
        'Repair request',
        documentId: 'o',
        date: '2026-10-05T00:00:00.000Z',
      ),
      mapItem(
        'doc:n',
        'doc',
        'Section 8 notice',
        documentId: 'n',
        date: '2026-11-12T00:00:00.000Z',
        status: 'need',
      ),
      mapItem(
        'doc:w',
        'doc',
        'Inspection letter',
        documentId: 'w',
        date: '2026-12-02T00:00:00.000Z',
        status: 'new',
      ),
      mapItem(
        'date:u',
        'date',
        'Hearing',
        date: '2026-12-20T00:00:00.000Z',
        source: 'lawyer',
      ),
      mapItem(
        'missing:m',
        'missing',
        'Bank statement',
        status: 'missing',
        date: '2026-12-01T00:00:00.000Z',
      ),
    ],
    'links': links,
    'graph': 'disabled',
    'previousVisitAt': null,
  };

/// Taps a button in the map's bar, which scrolls sideways on a phone.
Future<void> press(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pump();
  await t.tap(find.byKey(Key(key)));
  await t.pump();
}

/// The screen point a dot is drawn at.
Offset dotOnScreen(WidgetTester tester, String key) {
  final c = canvas(tester);
  final at = c.positions[key]!;
  return c.viewport.toScreen(at.dx, at.dy);
}

void main() {
  testWidgets('By date is one timeline that opens on this week', (t) async {
    phone(t);
    await t.pumpWidget(app(timelineCase(), groupMode: GroupMode.date));
    await settle(t);

    final c = canvas(t);
    final timeline = c.timeline;
    expect(timeline, isNotNull);
    final labels = [for (final g in c.groups) g.key];
    expect(labels.last, upcomingKey);
    expect(labels, contains(thisWeekKey));
    // One row: every group's name at the same height, oldest on the left.
    expect({for (final g in c.groups) g.y}.length, 1);
    final xs = [for (final g in c.groups) g.x];
    expect(xs, [...xs]..sort());
    // Zoomed in on this week, so it sits in the middle of the canvas.
    expect(c.viewport.zoom, greaterThan(1));
    final room = c.viewport.room;
    final week = c.groups.firstWhere((g) => g.key == thisWeekKey);
    final weekAt = c.viewport.toScreen(week.x, week.y);
    expect((weekAt.dx - room.width / 2).abs(), lessThan(1));
    // The oldest month is off to the left, out of view.
    expect(dotOnScreen(t, 's').dx, lessThan(0));
  });

  testWidgets('the zoom buttons step and show the whole case', (t) async {
    phone(t);
    await t.pumpWidget(app(timelineCase(), groupMode: GroupMode.date));
    await settle(t);
    final v = canvas(t).viewport;

    await press(t, 'map-zoom-whole');
    await t.pump();
    expect(v.zoom, closeTo(1, 1e-9));
    expect(dotOnScreen(t, 's').dx, greaterThan(0));

    await press(t, 'map-zoom-in');
    await t.pump();
    expect(v.zoom, closeTo(1.8, 1e-9));
    await press(t, 'map-zoom-out');
    await t.pump();
    expect(v.zoom, closeTo(1, 1e-9));
  });

  testWidgets('Today takes the map back to this week', (t) async {
    phone(t);
    await t.pumpWidget(app(timelineCase(), groupMode: GroupMode.date));
    await settle(t);
    final v = canvas(t).viewport;
    await press(t, 'map-zoom-whole');
    await t.pump();
    expect(v.zoom, closeTo(1, 1e-9));

    await t.ensureVisible(find.byKey(const Key('map-filter-today')));
    await t.tap(find.byKey(const Key('map-filter-today')));
    await t.pump();
    expect(v.zoom, greaterThan(1));
    final c = canvas(t);
    final week = c.groups.firstWhere((g) => g.key == thisWeekKey);
    expect(
      (v.toScreen(week.x, week.y).dx - v.room.width / 2).abs(),
      lessThan(1),
    );
    // Only this week's items stay bright.
    expect(c.dimmed, containsAll(['s', 'o', 'n', 'date:u']));
    expect(c.dimmed, isNot(contains('w')));
  });

  testWidgets('Today frames this week in the other groupings too', (t) async {
    phone(t);
    await t.pumpWidget(app(timelineCase(), groupMode: GroupMode.type));
    await settle(t);
    final c = canvas(t);
    expect(c.timeline, isNull);
    expect(c.viewport.zoom, closeTo(1, 1e-9));
    await t.ensureVisible(find.byKey(const Key('map-filter-today')));
    await t.tap(find.byKey(const Key('map-filter-today')));
    await t.pump();
    expect(canvas(t).viewport.zoom, greaterThanOrEqualTo(1));
    final w = dotOnScreen(t, 'w');
    final room = canvas(t).viewport.room;
    expect(w.dx, inInclusiveRange(0, room.width));
    expect(w.dy, inInclusiveRange(0, room.height));
  });

  testWidgets("a missing item's Go to chips open what it is linked to", (
    t,
  ) async {
    phone(t);
    final fake = timelineCase(
      links: [
        {
          'id': 'k1',
          'source': 'missing:m',
          'target': 'doc:w',
          'kind': 'SAME_EVENT',
          'weight': 0.8,
        },
      ],
    );
    await t.pumpWidget(app(fake, groupMode: GroupMode.date));
    await settle(t);
    // Zoomed out, so the cards of this week's documents don't cover its dots.
    await press(t, 'map-zoom-whole');

    final at = dotOnScreen(t, 'missing:m');
    final canvasBox = t.getTopLeft(find.byType(GraphCanvas));
    await t.tapAt(canvasBox + at);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('map-item-sheet')), findsOneWidget);
    expect(find.text('Go to'), findsOneWidget);
    await t.tap(find.byKey(const Key('map-item-go-w')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('map-item-sheet')), findsNothing);
    expect(canvas(t).selected, 'w');
  });

  group('case switcher', () {
    ClientCase item(String id, String title, String updated) =>
        ClientCase.from({'id': id, 'title': title, 'updatedAt': updated});

    Future<void> pumpHome(
      WidgetTester t,
      List<ClientCase> cases,
      HomeChoice choice,
    ) async {
      final repo = CaseRepository(
        (method, path, {body}) async => [
          for (final c in cases)
            {
              'id': c.id,
              'title': c.title,
              'updatedAt': c.updatedAt?.toIso8601String(),
              'progress': {'done': 2, 'total': 5},
            },
        ],
      );
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => HomePage(
              repo: repo,
              tenant: 'UK',
              choice: choice,
              graph: (c, switchCase) => Scaffold(
                appBar: AppBar(
                  title: TextButton(
                    key: const Key('home-switch-case'),
                    onPressed: switchCase,
                    child: Text('graph:${c.title}'),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      await t.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(extensions: const [Brand.light]),
          routerConfig: router,
        ),
      );
      await t.pumpAndSettle();
    }

    test('a picked case wins while it is still active', () {
      final cases = [
        item('a', 'Deposit', '2026-12-01T00:00:00Z'),
        item('b', 'Wages', '2026-12-21T00:00:00Z'),
      ];
      expect(homeCase(cases)?.id, 'b');
      expect(homeCase(cases, chosen: 'a')?.id, 'a');
      expect(homeCase(cases, chosen: 'gone')?.id, 'b');
    });

    testWidgets('picking another case shows it on Home and keeps it', (
      t,
    ) async {
      final choice = HomeChoice(stored: false);
      await pumpHome(t, [
        item('a', 'Deposit', '2026-12-01T00:00:00Z'),
        item('b', 'Wages', '2026-12-21T00:00:00Z'),
      ], choice);
      expect(find.text('graph:Wages'), findsOneWidget);

      await t.tap(find.byKey(const Key('home-switch-case')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('switch-case-a')), findsOneWidget);
      expect(find.byKey(const Key('switch-case-b')), findsOneWidget);
      await t.tap(find.byKey(const Key('switch-case-a')));
      await t.pumpAndSettle();

      expect(find.text('graph:Deposit'), findsOneWidget);
      expect(choice.id, 'a');
    });

    testWidgets('one active case offers no switcher', (t) async {
      await pumpHome(t, [
        item('a', 'Deposit', '2026-12-01T00:00:00Z'),
      ], HomeChoice(stored: false));
      final button = t.widget<TextButton>(
        find.byKey(const Key('home-switch-case')),
      );
      expect(button.onPressed, isNull);
    });
  });
}
