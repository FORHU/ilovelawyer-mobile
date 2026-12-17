import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/chat_items.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_chat_bar.dart';

// The Graph tab's chat box (Task 14): the drop tracker, as the web's chat-drop.ts, and the chat
// behind the box.

const lease = AskTarget(key: 'd1', title: 'Lease.pdf', documentId: 'd1');
const deposit = AskTarget(key: 'missing:m1', title: 'Deposit receipt');

/// The case chat's API: answers each question, or waits on [hold] when it is set.
class FakeChat {
  final sent = <Map<String, Object?>>[];
  Completer<void>? hold;

  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/client/conversations') {
      return {'id': 't1', 'caseId': 'c1', 'messages': [], 'documents': []};
    }
    sent.add({'path': path, ...(body! as Map).cast<String, Object?>()});
    await hold?.future;
    return {'id': 't1', 'caseId': 'c1', 'messages': [], 'documents': []};
  }
}

void main() {
  group('ChatDropTracker', () {
    const box = Rect.fromLTWH(0, 500, 400, 60);

    test('is over the box only while the finger is', () {
      final drop = ChatDropTracker(() => box);
      expect(drop.move(const Offset(100, 100)), isFalse);
      expect(drop.over, isFalse);
      expect(drop.move(const Offset(100, 520)), isTrue);
      expect(drop.over, isTrue);
      expect(drop.move(const Offset(120, 530)), isFalse);
      expect(drop.move(const Offset(100, 100)), isTrue);
      expect(drop.over, isFalse);
    });

    test('says on release whether it was let go over the box', () {
      final drop = ChatDropTracker(() => box);
      drop.move(const Offset(100, 520));
      expect(drop.end(const Offset(100, 520)), isTrue);
      expect(drop.over, isFalse);
      expect(drop.end(const Offset(100, 100)), isFalse);
    });

    test('a drag called off counts where it last was', () {
      final drop = ChatDropTracker(() => box);
      drop.move(const Offset(100, 520));
      expect(drop.end(null), isTrue);
      drop.move(const Offset(100, 100));
      expect(drop.end(null), isFalse);
    });

    test('never hits a box that is not showing', () {
      final drop = ChatDropTracker(() => null);
      expect(drop.move(const Offset(100, 520)), isFalse);
      expect(drop.end(const Offset(100, 520)), isFalse);
    });
  });

  group('GraphChat', () {
    late BuildContext context;
    Future<void> host(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    testWidgets('sends nothing when the consent step is turned down', (
      tester,
    ) async {
      await host(tester);
      final api = FakeChat();
      final chat = GraphChat(
        repo: ConversationRepository(api.request),
        caseId: 'c1',
        confirmConsent: (_) async => false,
      )..input.text = 'Hello';
      expect(await chat.send(context), isFalse);
      expect(api.sent, isEmpty);
      expect(chat.input.text, 'Hello');
    });

    testWidgets(
      'sends a missing item by its title, in the language asked, and empties the box',
      (tester) async {
        await host(tester);
        final api = FakeChat();
        final chat = GraphChat(
          repo: ConversationRepository(api.request),
          caseId: 'c1',
          language: () => 'ko',
        );
        chat
          ..ask(deposit)
          ..input.text = 'Do I need this?';
        expect(await chat.send(context), isTrue);
        expect(
          api.sent.single['text'],
          '[About: Deposit receipt] Do I need this?',
        );
        expect(api.sent.single.containsKey('documentIds'), isFalse);
        expect(api.sent.single['language'], 'ko');
        expect(
          api.sent.single['path'],
          '/client/conversations/t1/turns?viewCaseId=c1',
        );
        expect(chat.target, isNull);
        expect(chat.input.text, isEmpty);
      },
    );

    testWidgets('another item picked while one was sending stays', (
      tester,
    ) async {
      await host(tester);
      final api = FakeChat()..hold = Completer();
      final chat = GraphChat(
        repo: ConversationRepository(api.request),
        caseId: 'c1',
      );
      chat
        ..ask(lease)
        ..input.text = 'When does it end?';
      final sending = chat.send(context);
      await tester.pump();
      expect(chat.sending, isTrue);
      expect(chat.ready, isFalse);
      chat.ask(deposit);
      api.hold!.complete();
      expect(await sending, isTrue);
      expect(api.sent.single['documentIds'], ['d1']);
      expect(chat.target, deposit);
    });
  });

  testWidgets('Send waits for a typed question, and the chip can be removed', (
    tester,
  ) async {
    final chat = GraphChat(
      repo: ConversationRepository(FakeChat().request),
      caseId: 'c1',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphChatBar(chat: chat, onSent: () {}),
        ),
      ),
    );
    bool sendable() =>
        tester
            .widget<IconButton>(find.byKey(const Key('graph-chat-send')))
            .onPressed !=
        null;
    expect(sendable(), isFalse);
    expect(find.text('Ask about your case'), findsOneWidget);
    expect(find.byKey(const Key('graph-chat-open')), findsNothing);

    chat.ask(lease);
    await tester.pump();
    expect(find.text('Lease.pdf'), findsOneWidget);
    expect(find.text('Type a question about this item'), findsOneWidget);
    expect(sendable(), isFalse);

    await tester.enterText(find.byKey(const Key('graph-chat-input')), ' ');
    await tester.pump();
    expect(sendable(), isFalse);
    await tester.enterText(find.byKey(const Key('graph-chat-input')), 'Why?');
    await tester.pump();
    expect(sendable(), isTrue);

    await tester.tap(find.byTooltip('Remove Lease.pdf'));
    await tester.pump();
    expect(chat.target, isNull);
    expect(find.text('Lease.pdf'), findsNothing);
  });
}
