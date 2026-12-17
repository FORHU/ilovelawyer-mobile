import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/graph/reply_pack.dart';

// The reply pack (Task 15), as the web client's lib/cases/reply-pack.ts and reply-pack.tsx: what
// is kept, the check for risky words, and the sheet's ways on. Made-up items only.

class MemoryStore implements ReplyPackStore {
  MemoryStore([Map<String, String>? kept]) : kept = kept ?? {};
  final Map<String, String> kept;
  Completer<void>? hold;

  @override
  Future<String?> read(String key) async {
    await hold?.future;
    return kept[key];
  }

  @override
  Future<void> write(String key, String value) async => kept[key] = value;
}

Widget host(Widget child) => MaterialApp(
  theme: ThemeData(extensions: const [Brand.light]),
  home: Scaffold(body: child),
);

const titles = {'d1': 'Tenancy agreement', 'd2': 'Deposit receipt'};

void main() {
  group('ReplyPack', () {
    test('reads a stored pack back, and anything broken as empty', () {
      expect(ReplyPack.parse(null), ReplyPack.empty);
      expect(ReplyPack.parse(''), ReplyPack.empty);
      expect(ReplyPack.parse('not json'), ReplyPack.empty);
      expect(ReplyPack.parse('[1, 2]'), ReplyPack.empty);
      expect(
        ReplyPack.parse('{"ids": ["a", 3, "a", "b"], "draft": 7}'),
        const ReplyPack(ids: ['a', 'b']),
      );
      expect(
        ReplyPack.parse('{"ids": ["a"], "draft": "Hi"}'),
        const ReplyPack(ids: ['a'], draft: 'Hi'),
      );
    });

    test('keeps what it is given, through encode and parse', () {
      const pack = ReplyPack(ids: ['d2', 'd1'], draft: 'The flat was clean.');
      expect(ReplyPack.parse(pack.encode()), pack);
    });

    test('adds an item, and takes it out again', () {
      final one = ReplyPack.empty.toggle('a');
      expect(one.ids, ['a']);
      expect(one.toggle('b').toggle('a').ids, ['b']);
      expect(one.toggle('b').without('b').ids, ['a']);
      expect(one.withDraft('Hi').toggle('b').draft, 'Hi');
    });

    test('is kept under the same key as on the web', () {
      expect(replyPackKey('c1'), 'ilovelawyer:reply-pack:c1');
    });
  });

  group('riskyWords', () {
    test('finds the words to check before sending', () {
      expect(riskyWords('The flat was left clean, as the photos show.'), []);
      expect(
        riskyWords(
          "I'm sorry about the stain, it was my fault and I'll pay for it.",
        ),
        ['sorry', 'my fault', "I'll pay"],
      );
      expect(riskyWords('I agree I owe you £200'), ['owe', 'agree']);
      expect(riskyWords('I apologise'), ['apologise']);
      expect(riskyWords('Borrowed sorrow'), []);
    });

    test('reads curly apostrophes and other spellings', () {
      expect(riskyWords('I’ll pay half'), ["I'll pay"]);
      expect(riskyWords('Apologies for the delay'), ['apologise']);
      expect(riskyWords('I broke the handle'), ['I caused']);
      expect(riskyWords('I admit it was late'), ['admit']);
    });
  });

  group('ReplyPackController', () {
    test('reads the stored pack once', () async {
      final store = MemoryStore({
        replyPackKey('c1'): const ReplyPack(ids: ['d1']).encode(),
      });
      final pack = ReplyPackController(caseId: 'c1', store: store);
      await Future<void>.delayed(Duration.zero);
      expect(pack.pack.ids, ['d1']);
      expect(pack.contains('d1'), isTrue);
      pack.dispose();
    });

    test('keeps every change, and a change made first wins', () async {
      final store = MemoryStore({
        replyPackKey('c1'): const ReplyPack(ids: ['old']).encode(),
      })..hold = Completer();
      final pack = ReplyPackController(caseId: 'c1', store: store);
      pack.toggle('d1');
      store.hold!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(pack.pack.ids, ['d1']);
      expect(ReplyPack.parse(store.kept[replyPackKey('c1')]).ids, ['d1']);
      pack.dispose();
    });
  });

  group('ReplyPackPill', () {
    testWidgets('shows the count, and nothing when the pack is empty', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        host(ReplyPackPill(count: 0, onOpen: () => opened++)),
      );
      expect(find.textContaining('Reply pack'), findsNothing);

      await tester.pumpWidget(
        host(ReplyPackPill(count: 2, onOpen: () => opened++)),
      );
      expect(find.text('Reply pack · 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reply-pack-pill')));
      expect(opened, 1);
    });
  });

  group('ReplyPackSheet', () {
    late ReplyPackController pack;
    late MemoryStore store;
    final picked = <String>[];
    final putInChat = <String>[];
    final copied = <String>[];

    Future<void> show(
      WidgetTester tester, {
      ReplyPack start = ReplyPack.empty,
      bool withChat = true,
      bool copyFails = false,
    }) async {
      store = MemoryStore({replyPackKey('c1'): start.encode()});
      pack = ReplyPackController(caseId: 'c1', store: store);
      addTearDown(pack.dispose);
      picked.clear();
      putInChat.clear();
      copied.clear();
      await tester.pumpWidget(
        host(
          Builder(
            builder: (_) => ReplyPackSheet(
              pack: pack,
              titleOf: (key) => titles[key],
              onPick: picked.add,
              onPutInChat: withChat ? putInChat.add : null,
              copy: (text) async {
                if (copyFails) throw Exception('no clipboard');
                copied.add(text);
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final draft = find.byKey(const Key('reply-pack-draft'));

    testWidgets('says how to fill an empty pack', (tester) async {
      await show(tester);
      expect(find.text('IN YOUR PACK (0)'), findsOneWidget);
      expect(
        find.text('Pick an item on the map, then Add to reply pack.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'lists the items still on the map, shows one, and takes one out',
      (tester) async {
        await show(tester, start: const ReplyPack(ids: ['d1', 'gone', 'd2']));
        expect(find.text('IN YOUR PACK (2)'), findsOneWidget);
        expect(find.text('Tenancy agreement'), findsOneWidget);

        await tester.tap(find.text('Deposit receipt'));
        expect(picked, ['d2']);

        await tester.tap(
          find.byTooltip('Take Tenancy agreement out of the pack'),
        );
        await tester.pump();
        expect(find.text('Tenancy agreement'), findsNothing);
        expect(ReplyPack.parse(store.kept[replyPackKey('c1')]).ids, [
          'gone',
          'd2',
        ]);
      },
    );

    testWidgets('warns on words that can read as admitting fault', (
      tester,
    ) async {
      await show(tester);
      expect(
        find.textContaining('Stick to facts you can show'),
        findsOneWidget,
      );

      await tester.enterText(draft, "I'm sorry, it was my fault.");
      await tester.pump();
      expect(
        find.textContaining('Your reply says "sorry", "my fault".'),
        findsOneWidget,
      );
      expect(pack.pack.draft, "I'm sorry, it was my fault.");
    });

    testWidgets('copies the reply with its items', (tester) async {
      await show(
        tester,
        start: const ReplyPack(ids: ['d1'], draft: 'The flat was clean.'),
      );
      await tester.ensureVisible(find.byKey(const Key('reply-pack-copy')));
      await tester.tap(find.byKey(const Key('reply-pack-copy')));
      await tester.pump();
      expect(copied, ['The flat was clean.\n\nAttached:\n- Tenancy agreement']);
      expect(find.text('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Copied'), findsNothing);
    });

    testWidgets('shows the stored draft once it is read', (tester) async {
      await show(tester, start: const ReplyPack(draft: 'The flat was clean.'));
      expect(
        tester.widget<TextField>(draft).controller!.text,
        'The flat was clean.',
      );
    });

    testWidgets('says so when copying fails', (tester) async {
      await show(tester, start: const ReplyPack(draft: 'Hi'), copyFails: true);
      await tester.ensureVisible(find.byKey(const Key('reply-pack-copy')));
      await tester.tap(find.byKey(const Key('reply-pack-copy')));
      await tester.pump();
      expect(copied, isEmpty);
      expect(find.textContaining('Could not copy'), findsOneWidget);
    });

    testWidgets('puts a request for help in the chat box, and sends nothing', (
      tester,
    ) async {
      await show(
        tester,
        start: const ReplyPack(ids: ['d1', 'd2'], draft: 'The flat was clean.'),
      );
      final button = find.byKey(const Key('reply-pack-chat'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      expect(putInChat, [
        'Help me write my reply. Use these items from my case:\n\n'
            '- Tenancy agreement\n- Deposit receipt\n\n'
            'My draft so far:\nThe flat was clean.',
      ]);
    });

    testWidgets('has no chat button without the case chat', (tester) async {
      await show(tester, start: const ReplyPack(ids: ['d1']), withChat: false);
      expect(find.byKey(const Key('reply-pack-chat')), findsNothing);
      expect(find.byKey(const Key('reply-pack-copy')), findsOneWidget);
    });
  });
}
