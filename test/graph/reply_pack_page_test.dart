import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/reply_pack.dart';

import 'case_map_page_test.dart' show withMap;
import 'graph_page_fixtures.dart';

// The reply pack on the Graph tab (Task 15): Add to reply pack in a document's sheet, the pill with
// the count, the pack's sheet, and Put in chat box, which fills the box and sends nothing. Kept on
// the phone only. Made-up items only.

const turns = 'POST /client/conversations/t1/turns?viewCaseId=c1';

GraphCanvas canvas(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

Finder get pill => find.byKey(const Key('reply-pack-pill'));
Finder get toggle => find.byKey(const Key('graph-pack-toggle'));

Future<void> pumpABit(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openSheet(WidgetTester tester, String key) async {
  canvas(tester).onTapDot!(key);
  await pumpABit(tester);
}

Future<void> closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(4, 4));
  await pumpABit(tester);
}

void main() {
  testWidgets('no pack without the case map', (tester) async {
    await tester.pumpWidget(app(FakeCase()));
    await settle(tester);
    expect(canvas(tester).packed, isNull);
    await openSheet(tester, 'd1');
    expect(toggle, findsNothing);
  });

  testWidgets(
    'Add to reply pack turns the dot green and shows the pill, kept on the phone',
    (tester) async {
      final store = MemoryPackStore();
      await tester.pumpWidget(app(withMap(), packStore: store));
      await settle(tester);
      expect(canvas(tester).packed, isEmpty);
      expect(pill, findsNothing);

      await openSheet(tester, 'd1');
      await tester.ensureVisible(toggle);
      expect(find.text('Add to reply pack'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('Remove from reply pack'), findsOneWidget);
      await closeSheet(tester);

      expect(canvas(tester).packed, {'d1'});
      expect(find.text('Reply pack · 1'), findsOneWidget);
      expect(ReplyPack.parse(store.kept['ilovelawyer:reply-pack:c1']).ids, [
        'd1',
      ]);

      await openSheet(tester, 'd1');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await closeSheet(tester);
      expect(canvas(tester).packed, isEmpty);
      expect(pill, findsNothing);
    },
  );

  testWidgets('a pack kept from an earlier visit comes back', (tester) async {
    final store = MemoryPackStore()
      ..kept['ilovelawyer:reply-pack:c1'] = const ReplyPack(
        ids: ['d2', 'not-on-the-map'],
        draft: 'The flat was clean.',
      ).encode();
    await tester.pumpWidget(app(withMap(), packStore: store));
    await settle(tester);
    expect(canvas(tester).packed, {'d2', 'not-on-the-map'});
    expect(find.text('Reply pack · 1'), findsOneWidget);

    await tester.tap(pill);
    await pumpABit(tester);
    final sheet = find.byType(ReplyPackSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('IN YOUR PACK (1)')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Deposit')),
      findsOneWidget,
    );
  });

  testWidgets('Put in chat box fills the box and sends nothing', (
    tester,
  ) async {
    final fake = withMap();
    final store = MemoryPackStore()
      ..kept['ilovelawyer:reply-pack:c1'] = const ReplyPack(
        ids: ['d1'],
        draft: 'The flat was clean.',
      ).encode();
    await tester.pumpWidget(app(fake, chat: true, packStore: store));
    await settle(tester);

    await tester.tap(pill);
    await pumpABit(tester);
    final put = find.byKey(const Key('reply-pack-chat'));
    await tester.ensureVisible(put);
    await tester.tap(put);
    await pumpABit(tester);

    expect(find.byType(ReplyPackSheet), findsNothing);
    final box = tester.widget<TextField>(
      find.byKey(const Key('graph-chat-input')).first,
    );
    expect(
      box.controller!.text,
      startsWith('Help me write my reply. Use these items from my case:'),
    );
    expect(box.controller!.text, endsWith('The flat was clean.'));
    expect(fake.calls, isNot(contains(turns)));
  });
}
