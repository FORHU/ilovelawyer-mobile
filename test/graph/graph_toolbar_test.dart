import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_settings.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

/// Two linked documents that both name Maria Santos, and one document with no links.
FakeCase toolbarCase() => FakeCase()
  ..graph = graphJson(
    [
      node(
        'd1',
        'Tenancy agreement.pdf',
        entities: [entity('p1', 'Maria Santos')],
      ),
      node(
        'd2',
        'Deposit receipt.jpg',
        entities: [entity('p1', 'Maria Santos')],
      ),
      node('d3', 'Council letter.pdf'),
    ],
    edges: [edge('l1', 'd1', 'd2')],
  )
  ..documents = [
    FakeCase.doc('d1', 'READY'),
    FakeCase.doc('d2', 'READY'),
    FakeCase.doc('d3', 'READY'),
  ];

GraphCanvas canvasOf(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

Future<void> pickGroup(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('graph-group-by')));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<GroupMode>, label));
  await settle(tester);
  await tester.pumpAndSettle();
}

void main() {
  group('GraphSettings', () {
    test(
      'a stored value out of range is pulled back in, and junk is ignored',
      () {
        final s = GraphSettings.parse(
          '{"nodeSize": 9, "linkThickness": -1, "textFade": "x", "linkForce": 0.25}',
        );
        expect(s.nodeSize, 2.5);
        expect(s.linkThickness, 0.2);
        expect(s.textFade, 0.5);
        expect(s.linkForce, 0.25);
        expect(GraphSettings.parse('not json'), const GraphSettings());
        expect(GraphSettings.parse(null), const GraphSettings());
      },
    );

    test(
      'the phone keeps the grouping and settings under the web\'s keys',
      () async {
        SharedPreferences.setMockInitialValues({
          graphGroupByKey: 'person',
          graphSettingsKey: '{"nodeSize": 2}',
        });
        final prefs = GraphPrefs();
        await prefs.restore();
        expect(prefs.groupMode, GroupMode.person);
        expect(prefs.settings.nodeSize, 2);

        prefs.groupMode = GroupMode.links;
        prefs.settings = prefs.settings.withValue('repelForce', 0.9);
        await Future<void>.delayed(Duration.zero);
        final store = await SharedPreferences.getInstance();
        expect(store.getString(graphGroupByKey), 'links');
        expect(store.getString(graphSettingsKey), contains('"repelForce":0.9'));
      },
    );

    test('a grouping the phone doesn\'t know falls back to By date', () async {
      SharedPreferences.setMockInitialValues({graphGroupByKey: 'nonsense'});
      final prefs = GraphPrefs();
      await prefs.restore();
      expect(prefs.groupMode, GroupMode.date);
    });
  });

  testWidgets(
    'documents are grouped By date at first, and Group by changes it',
    (tester) async {
      final prefs = GraphPrefs(stored: false);
      await tester.pumpWidget(app(toolbarCase(), prefs: prefs));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('By date'), findsOneWidget);
      var canvas = canvasOf(tester);
      expect(canvas.groups, isNotEmpty);
      expect(canvas.positions.keys, containsAll(['d1', 'd2', 'd3']));

      await pickGroup(tester, 'By type');
      expect(prefs.groupMode, GroupMode.type);
      canvas = canvasOf(tester);
      expect(
        canvas.groups.map((g) => g.label),
        containsAll(['PDF · 2', 'Image · 1']),
      );
      // A group's documents share its colour.
      final group = {for (final n in canvas.graph.nodes) n.key: n.group};
      expect(group['d1'], group['d3']);
      expect(group['d1'], isNot(group['d2']));

      await pickGroup(tester, 'Connections');
      expect(prefs.groupMode, GroupMode.links);
      canvas = canvasOf(tester);
      expect(canvas.groups, isEmpty);
      expect(canvas.positions.keys, containsAll(['d1', 'd2', 'd3']));

      // The list shows the documents under the same groups.
      await pickGroup(tester, 'By type');
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(find.text('PDF'), findsOneWidget);
      expect(find.text('Image'), findsOneWidget);
    },
  );

  testWidgets(
    'the settings hide unlinked documents, link kinds, and draw names as dots',
    (tester) async {
      final prefs = GraphPrefs(stored: false);
      await tester.pumpWidget(app(toolbarCase(), prefs: prefs));
      await settle(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('graph-settings')));
      await tester.pumpAndSettle();
      expect(find.text('Graph settings'), findsWidgets);

      await tester.tap(find.byKey(const Key('graph-setting-orphans')));
      await tester.pumpAndSettle();
      expect(
        canvasOf(tester).graph.nodes.map((n) => n.key),
        isNot(contains('d3')),
      );

      await tester.tap(find.text('Person'));
      await tester.pumpAndSettle();
      final names = canvasOf(
        tester,
      ).graph.nodes.where((n) => n.kind == CanvasNodeKind.entity);
      expect(names, hasLength(1));
      // The name sits among the documents that mention it.
      expect(canvasOf(tester).positions.keys, contains(names.single.key));

      await tester.tap(find.text('Similar'));
      await tester.pumpAndSettle();
      expect(
        canvasOf(tester).graph.edges.map((e) => e.key),
        isNot(contains('l1')),
      );
    },
  );

  testWidgets('the sliders change the look, and Reset puts them back', (
    tester,
  ) async {
    final prefs = GraphPrefs(stored: false);
    await tester.pumpWidget(app(toolbarCase(), prefs: prefs));
    await settle(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('graph-settings')));
    await tester.pumpAndSettle();
    final slider = find.byKey(const Key('graph-setting-nodeSize'));
    await tester.scrollUntilVisible(
      slider,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(prefs.settings.nodeSize, greaterThan(1));

    final reset = find.byKey(const Key('graph-settings-reset'));
    await tester.scrollUntilVisible(
      reset,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(prefs.settings, const GraphSettings());
  });

  testWidgets('Group by and the settings speak Filipino and Korean', (
    tester,
  ) async {
    await tester.pumpWidget(app(toolbarCase(), filipino: true));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('Ayon sa petsa'), findsOneWidget);
    await tester.tap(find.byKey(const Key('graph-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Mga setting ng graph'), findsWidgets);
    expect(find.text('Mga dokumentong walang ugnayan'), findsOneWidget);

    await tester.pumpWidget(app(toolbarCase(), locale: const Locale('ko')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('날짜별'), findsOneWidget);
  });
}
