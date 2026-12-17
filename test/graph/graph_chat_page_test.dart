import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_chat_bar.dart';

import 'graph_page_fixtures.dart';

// The Graph tab's chat (Task 14): a box under the map that asks the case's own assistant. Ask about
// this in an item's sheet, or holding a dot and dragging it onto the box, puts the item in the box;
// Send waits for a typed question, and a document goes with the message by its id.

const turns = 'POST /client/conversations/t1/turns?viewCaseId=c1';

GraphCanvas canvas(WidgetTester tester) =>
    tester.widget<GraphCanvas>(find.byType(GraphCanvas));

Finder get target => find.byKey(const Key('graph-chat-target'));

bool sendable(WidgetTester tester) =>
    tester
        .widget<IconButton>(find.byKey(const Key('graph-chat-send')))
        .onPressed !=
    null;

Future<void> pumpABit(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> askAboutInSheet(WidgetTester tester, String key) async {
  canvas(tester).onTapDot!(key);
  await pumpABit(tester);
  final ask = find.byKey(const Key('graph-ask-about'));
  await tester.ensureVisible(ask);
  await tester.tap(ask);
  await pumpABit(tester);
}

void main() {
  testWidgets('no chat box when the case chat is not given', (tester) async {
    await tester.pumpWidget(app(FakeCase()));
    await settle(tester);
    expect(find.byType(GraphChatBar), findsNothing);
    expect(canvas(tester).onHoldDot, isNull);
  });

  testWidgets(
    'Ask about this puts the document in the box, and Send waits for a question',
    (tester) async {
      final fake = FakeCase();
      await tester.pumpWidget(app(fake, chat: true));
      await settle(tester);
      expect(find.byType(GraphChatBar), findsOneWidget);
      expect(sendable(tester), isFalse);

      await askAboutInSheet(tester, 'd2');
      expect(
        find.descendant(of: target, matching: find.text('Deposit receipt.jpg')),
        findsOneWidget,
      );
      expect(find.text('Type a question about this item'), findsOneWidget);
      // An item alone would go as a bare attachment.
      expect(sendable(tester), isFalse);

      await tester.enterText(
        find.byKey(const Key('graph-chat-input')),
        'Was the deposit paid?',
      );
      await tester.pump();
      expect(sendable(tester), isTrue);

      await tester.tap(find.byKey(const Key('graph-chat-send')));
      await pumpABit(tester);
      final sent = fake.bodies[turns]! as Map;
      expect(sent['text'], 'Was the deposit paid?');
      expect(sent['documentIds'], ['d2']);
      expect(fake.consentAsked, 1);

      // The assistant opens with the answer, and the question's document as a chip.
      expect(find.byType(GraphAssistant), findsOneWidget);
      expect(
        find.text('The receipt shows the deposit was paid.'),
        findsOneWidget,
      );
      final chip = find.widgetWithText(ActionChip, 'Deposit receipt.jpg');
      expect(chip, findsOneWidget);
      // The box is empty again.
      expect(target, findsNothing);

      // The chip picks its item on the map.
      await tester.tap(chip);
      await pumpABit(tester);
      expect(find.byType(GraphAssistant), findsNothing);
      expect(canvas(tester).selected, 'd2');
    },
  );

  testWidgets('a dot held and let go over the box goes in it', (tester) async {
    final fake = FakeCase();
    await tester.pumpWidget(app(fake, chat: true));
    await settle(tester);
    final from = tester.getCenter(find.byType(GraphCanvas));
    final box = tester.getCenter(find.byType(GraphChatBar));

    canvas(tester).onHoldDot!('d1', from);
    await tester.pump();
    expect(find.byKey(const Key('graph-drag-chip')), findsOneWidget);
    expect(find.text('Let go to ask about this item'), findsNothing);

    canvas(tester).onHoldMove!(box);
    await tester.pump();
    expect(find.text('Let go to ask about this item'), findsOneWidget);

    canvas(tester).onHoldEnd!(box);
    await tester.pump();
    expect(find.byKey(const Key('graph-drag-chip')), findsNothing);
    expect(find.text('Let go to ask about this item'), findsNothing);
    expect(
      find.descendant(of: target, matching: find.text('Tenancy agreement.pdf')),
      findsOneWidget,
    );
    expect(fake.calls.where((c) => c.contains('/conversations')), isEmpty);
  });

  testWidgets('a real long press on a dot drags it into the box', (
    tester,
  ) async {
    await tester.pumpWidget(app(FakeCase(), chat: true));
    await settle(tester);
    final c = canvas(tester);
    final at = c.positions['d2']!;
    final dot =
        tester.getTopLeft(find.byType(GraphCanvas)) +
        c.viewport.toScreen(at.dx, at.dy);
    final box = tester.getCenter(find.byType(GraphChatBar));

    final finger = await tester.startGesture(dot);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(find.byKey(const Key('graph-drag-chip')), findsOneWidget);
    await finger.moveTo(box);
    await tester.pump();
    expect(find.text('Let go to ask about this item'), findsOneWidget);
    await finger.up();
    await tester.pump();
    expect(
      find.descendant(of: target, matching: find.text('Deposit receipt.jpg')),
      findsOneWidget,
    );
  });

  testWidgets('a dot let go anywhere else changes nothing', (tester) async {
    await tester.pumpWidget(app(FakeCase(), chat: true));
    await settle(tester);
    final from = tester.getCenter(find.byType(GraphCanvas));

    canvas(tester).onHoldDot!('d1', from);
    await tester.pump();
    canvas(tester).onHoldMove!(from + const Offset(30, 10));
    await tester.pump();
    canvas(tester).onHoldEnd!(from + const Offset(30, 10));
    await tester.pump();
    expect(target, findsNothing);
    expect(find.byKey(const Key('graph-drag-chip')), findsNothing);
  });

  testWidgets(
    'a question that fails stays in the box, and goes again as the same turn',
    (tester) async {
      final fake = FakeCase()..chatFails = true;
      await tester.pumpWidget(app(fake, chat: true));
      await settle(tester);
      await askAboutInSheet(tester, 'd1');
      await tester.enterText(
        find.byKey(const Key('graph-chat-input')),
        'When does it end?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('graph-chat-send')));
      await pumpABit(tester);
      expect(
        find.text("That didn't go through. Try asking again."),
        findsOneWidget,
      );
      expect(find.text('When does it end?'), findsOneWidget);
      expect(target, findsOneWidget);
      expect(find.byType(GraphAssistant), findsNothing);
      final firstTurn = (fake.bodies[turns]! as Map)['id'];

      fake.chatFails = false;
      await tester.tap(find.byKey(const Key('graph-chat-send')));
      await pumpABit(tester);
      expect((fake.bodies[turns]! as Map)['id'], firstTurn);
      expect(find.byType(GraphAssistant), findsOneWidget);
      // The consent step is asked once.
      expect(fake.consentAsked, 1);
    },
  );

  testWidgets('the chat button opens the case conversation', (tester) async {
    final fake = FakeCase()
      ..chat.addAll([
        {'id': 'm1', 'role': 'user', 'text': 'Hello'},
        {'id': 'm2', 'role': 'assistant', 'text': 'Hi, how can I help?'},
      ]);
    await tester.pumpWidget(app(fake, chat: true));
    await settle(tester);
    await tester.tap(find.byKey(const Key('graph-chat-open')));
    await pumpABit(tester);
    expect(find.byType(GraphAssistant), findsOneWidget);
    expect(find.text('Hi, how can I help?'), findsOneWidget);
    expect(fake.calls, contains('POST /client/conversations'));
  });
}
