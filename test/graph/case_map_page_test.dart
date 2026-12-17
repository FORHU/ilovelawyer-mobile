import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/briefing_player.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';

import 'graph_page_fixtures.dart';

// The Graph tab with the case map merged in (Task 12): the map's items as dots, their status marks,
// the greeting, Needs you and Today, today's briefing and the legend. Made-up items only; the
// clock is Tuesday 1 December 2026, 09:05 UTC.

Map<String, Object?> mapItem(
  String id,
  String kind,
  String title, {
  String status = 'none',
  String? date,
  String? addedAt = '2026-11-20T00:00:00.000Z',
  String source = 'upload',
  String? documentId,
  String? quote,
}) => {
  'id': id,
  'kind': kind,
  'title': title,
  'date': date,
  'addedAt': addedAt,
  'status': status,
  'source': source,
  'people': <String>[],
  'parts': 1,
  'quote': quote,
  'documentId': documentId,
};

FakeCase withMap() => FakeCase()
  ..map = {
    'items': [
      mapItem(
        'doc:d1',
        'doc',
        'Tenancy agreement',
        documentId: 'd1',
        status: 'new',
      ),
      mapItem(
        'doc:d2',
        'doc',
        'Deposit receipt',
        documentId: 'd2',
        status: 'seen',
      ),
      mapItem(
        'missing:m1',
        'missing',
        'Bank statement',
        status: 'missing',
        quote: 'Please add the bank statement for March.',
      ),
      mapItem(
        'date:t1',
        'date',
        'Reply to the landlord',
        status: 'need',
        date: '2026-12-03T00:00:00.000Z',
        source: 'lawyer',
      ),
    ],
    'links': <Object>[],
    'graph': 'ready',
    'previousVisitAt': null,
  };

/// A phone's screen: the greeting folds to a pill and the legend to a button.
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

GraphCanvas canvas(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

void main() {
  testWidgets('the map adds its items as dots, with their status marks', (
    tester,
  ) async {
    phone(tester);
    final fake = withMap();
    await tester.pumpWidget(app(fake, name: 'Joel Ralph'));
    await settle(tester);

    final keys = {for (final n in canvas(tester).graph.nodes) n.key};
    expect(keys, containsAll(['d1', 'd2', 'missing:m1', 'date:t1']));
    expect(canvas(tester).statusOf, {
      'd1': 'new',
      'd2': 'seen',
      'missing:m1': 'missing',
      'date:t1': 'need',
    });
    // Asked once with the phone's time zone; the visit is stored once.
    expect(fake.calls, contains('GET /client/cases/c1/map?tz=UTC'));
    expect(
      fake.calls.where((c) => c == 'POST /client/cases/c1/map/visit'),
      hasLength(1),
    );
    expect(find.text('Good morning, Joel'), findsOneWidget);
    expect(find.text('JR'), findsOneWidget);
  });

  testWidgets('the greeting opens to say how many things need the client', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(withMap(), name: 'Joel Ralph'));
    await settle(tester);
    await tester.tap(find.text('Good morning, Joel'));
    await tester.pump();
    expect(find.byKey(const Key('greeting-card')), findsOneWidget);
    // The date due on Thursday and the missing bank statement.
    expect(find.text('2 things need you this week'), findsOneWidget);
    expect(find.text('Tuesday, December 1'), findsOneWidget);
  });

  testWidgets('without a name the greeting has none', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    expect(find.text('Good morning'), findsOneWidget);
  });

  testWidgets("today's briefing walks through what needs the client", (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    await tester.tap(find.byKey(const Key('briefing-play-pill')));
    await tester.pump();

    String line() =>
        tester.widget<Text>(find.byKey(const Key('briefing-line'))).data!;
    expect(line(), 'Reply to the landlord is due in 2 days');
    expect(canvas(tester).selected, 'date:t1');
    expect(find.text("TODAY'S BRIEFING · 1 OF 3"), findsOneWidget);

    // It moves on by itself.
    await tester.pump(briefingStepTime);
    expect(line(), 'We still need Bank statement');
    expect(canvas(tester).selected, 'missing:m1');

    // Paused, it stays.
    await tester.tap(find.byKey(const Key('briefing-pause')));
    await tester.pump(briefingStepTime * 2);
    expect(line(), 'We still need Bank statement');

    await tester.tap(find.byKey(const Key('briefing-next')));
    await tester.pump();
    expect(line(), 'Tenancy agreement was added');
    expect(find.text('Finish'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(find.byKey(const Key('briefing-bar')), findsNothing);
    expect(canvas(tester).selected, isNull);
    expect(find.byKey(const Key('greeting-pill')), findsOneWidget);
  });

  testWidgets('Close ends the briefing', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    await tester.tap(find.byKey(const Key('briefing-play-pill')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('briefing-close')));
    await tester.pump();
    expect(find.byKey(const Key('briefing-bar')), findsNothing);
  });

  testWidgets('Needs you and Today fade what they leave out', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    expect(canvas(tester).dimmed, isEmpty);

    await tester.tap(find.byKey(const Key('map-filter-needs-you')));
    await tester.pump();
    expect(canvas(tester).dimmed, {'d1', 'd2'});

    await tester.tap(find.byKey(const Key('map-filter-needs-you')));
    await tester.tap(find.byKey(const Key('map-filter-today')));
    await tester.pump();
    // Only the date on Thursday falls in this week.
    expect(canvas(tester).dimmed, {'d1', 'd2', 'missing:m1'});
  });

  testWidgets('a missing item opens its own sheet with Upload it', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    canvas(tester).onTapDot!('missing:m1');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('map-item-sheet')), findsOneWidget);
    expect(find.text('Bank statement'), findsWidgets);
    expect(
      find.text('“Please add the bank statement for March.”'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('map-item-upload')), findsOneWidget);
  });

  testWidgets("a lawyer's date says how far off it is", (tester) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    canvas(tester).onTapDot!('date:t1');
    await tester.pumpAndSettle();
    expect(find.text('Thursday, December 3, 2026 · In 2 days'), findsOneWidget);
  });

  testWidgets('the legend says what the marks mean', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(withMap()));
    await settle(tester);
    await tester.tap(find.byKey(const Key('graph-legend')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('graph-legend-sheet')), findsOneWidget);
    expect(find.text('Suggested, still missing'), findsOneWidget);
    expect(find.text('In reply pack'), findsOneWidget);
  });

  testWidgets('with the map, the documents can be grouped by status', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(withMap(), groupMode: GroupMode.status));
    await settle(tester);
    final groups = canvas(tester).groups.map((g) => g.key);
    expect(groups, containsAll(['status:need', 'status:missing']));
  });

  testWidgets(
    'a wide screen shows the greeting whole and the legend as a row',
    (tester) async {
      await tester.pumpWidget(app(withMap(), name: 'Joel Ralph'));
      await settle(tester);
      expect(find.byKey(const Key('greeting-card')), findsOneWidget);
      expect(find.byKey(const Key('greeting-pill')), findsNothing);
      expect(find.text('Suggested, still missing'), findsOneWidget);
      await tester.tap(find.byKey(const Key('briefing-play')));
      await tester.pump();
      expect(find.byKey(const Key('briefing-bar')), findsOneWidget);
      expect(find.byKey(const Key('greeting-card')), findsNothing);
    },
  );

  testWidgets('without the map the graph shows as before', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(FakeCase(), groupMode: GroupMode.status));
    await settle(tester);
    expect(canvas(tester).statusOf, isNull);
    expect(find.byKey(const Key('greeting-pill')), findsNothing);
    expect(find.byKey(const Key('map-filter-needs-you')), findsNothing);
    // Status needs the map, so the documents group by date.
    expect(
      canvas(tester).groups.every((g) => !g.key.startsWith('status:')),
      isTrue,
    );
  });

  testWidgets("a graph that fails still leaves the map's items to draw", (
    tester,
  ) async {
    phone(tester);
    final fake = withMap()..graph = Exception('graph down');
    await tester.pumpWidget(app(fake));
    await settle(tester);
    final keys = {for (final n in canvas(tester).graph.nodes) n.key};
    expect(keys, {'d1', 'd2', 'missing:m1', 'date:t1'});
  });

  testWidgets(
    "with the graph switched off, the map's items still draw and the tab hides",
    (tester) async {
      phone(tester);
      final fake = withMap()
        ..graph = const ApiException(
          404,
          'Graph is off',
          code: 'GRAPHIFY_DISABLED',
        );
      final tabs = GraphAvailability(GraphRepository(fake.request));
      await tester.pumpWidget(app(fake, availability: tabs));
      await settle(tester);
      expect(find.text('The graph is off'), findsNothing);
      final keys = {for (final n in canvas(tester).graph.nodes) n.key};
      expect(keys, {'d1', 'd2', 'missing:m1', 'date:t1'});
      expect(tabs.shows('c1'), isFalse);
    },
  );
}
