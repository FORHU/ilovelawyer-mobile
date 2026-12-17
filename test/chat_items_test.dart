import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/chat_items.dart';

// Ported from the web client's lib/cases/__tests__/chat-items.test.ts.

const lease = AskTarget(
  key: 'doc-1',
  title: 'Signed lease 2024.pdf',
  documentId: 'doc-1',
);
const deposit = AskTarget(key: 'missing:m1', title: 'Deposit receipt');
const hearing = AskTarget(key: 'date:e1', title: 'Small claims hearing');
const smith = AskTarget(key: 'entity:smith', title: 'John Smith');

void main() {
  group('askAbout', () {
    test("sends a document's id with the question as typed", () {
      final asked = askAbout(lease, '  When does it end? ');
      expect(asked.text, 'When does it end?');
      expect(asked.documentIds, ['doc-1']);
    });

    test("names an item that isn't a document in the text", () {
      final asked = askAbout(deposit, 'Do I need this?');
      expect(asked.text, '[About: Deposit receipt] Do I need this?');
      expect(asked.documentIds, isEmpty);
    });

    test('leaves the question alone with nothing picked', () {
      expect(askAbout(null, ' Hi ').text, 'Hi');
    });

    test(
      "asks nothing when nothing was typed about an item that isn't a document",
      () {
        final asked = askAbout(deposit, '   ');
        expect(asked.text, '');
        expect(asked.documentIds, isEmpty);
      },
    );
  });

  group('itemChips', () {
    const items = [lease, deposit, hearing, smith];

    test('gives a chip for each document the message carries', () {
      expect(
        itemChips(text: 'Here it is', documentIds: ['doc-1'], items: items),
        [lease],
      );
    });

    test(
      'gives a chip for a title named in the text, in the order they appear',
      () {
        expect(
          itemChips(
            text: 'Before the small claims hearing, find the deposit receipt.',
            items: items,
          ),
          [hearing, deposit],
        );
      },
    );

    test('gives no chip for a title two items share', () {
      const twin = AskTarget(
        key: 'doc-2',
        title: 'Deposit receipt',
        documentId: 'doc-2',
      );
      expect(
        itemChips(
          text: 'The deposit receipt matters.',
          items: [...items, twin],
        ),
        isEmpty,
      );
    });

    test('ignores titles shorter than six characters', () {
      const short = AskTarget(key: 'entity:ann', title: 'Ann');
      expect(itemChips(text: 'Ann signed it.', items: [short]), isEmpty);
    });

    test('gives each item one chip', () {
      expect(
        itemChips(
          text: 'Signed lease 2024.pdf says so.',
          documentIds: ['doc-1'],
          items: items,
        ),
        [lease],
      );
    });

    test('skips a document id that is not on the map', () {
      expect(itemChips(text: '', documentIds: ['gone'], items: items), isEmpty);
    });

    test('keeps the map order for two titles named at the same place', () {
      const contract = AskTarget(key: 'a', title: 'Contract draft');
      const longer = AskTarget(key: 'b', title: 'Contract draft two');
      expect(
        itemChips(text: 'See contract draft two.', items: [contract, longer]),
        [contract, longer],
      );
      expect(
        itemChips(text: 'See contract draft two.', items: [longer, contract]),
        [longer, contract],
      );
    });
  });

  group('withoutAbout', () {
    test('drops the item mark a question about an item starts with', () {
      expect(
        withoutAbout('[About: Deposit receipt] Do I need this?'),
        'Do I need this?',
      );
    });

    test('leaves any other text as it is', () {
      expect(
        withoutAbout('What about [About: x] here?'),
        'What about [About: x] here?',
      );
    });
  });

  group('review fixes', () {
    test('keeps a closing bracket in a title from ending the mark', () {
      const odd = AskTarget(key: 'missing:m2', title: 'Bill [March] copy');
      final text = askAbout(odd, 'Where is it?').text;
      expect(aboutOf(text), 'Bill (March) copy');
      expect(withoutAbout(text), 'Where is it?');
    });

    test('reads the item a question was about', () {
      expect(aboutOf('[About: Rent] When is this due?'), 'Rent');
      expect(aboutOf('When is this due?'), isNull);
    });

    test(
      'gives a chip for the item a question was about, however short its title',
      () {
        const rent = AskTarget(key: 'date:e2', title: 'Rent');
        expect(
          itemChips(text: '[About: Rent] When is this due?', items: [rent]),
          [rent],
        );
      },
    );

    test('gives no chip for the asked-about title when two items share it', () {
      const a = AskTarget(key: 'missing:a', title: 'Bank statement');
      const b = AskTarget(key: 'missing:b', title: 'Bank statement');
      expect(
        itemChips(text: '[About: Bank statement] Which one?', items: [a, b]),
        isEmpty,
      );
    });

    test('matches a title only as whole words', () {
      const landlord = AskTarget(key: 'entity:landlord', title: 'Landlord');
      const kim = AskTarget(key: 'entity:kim', title: 'Kim Min');
      expect(
        itemChips(
          text: 'Most landlords do this. Kim Minjun agreed.',
          items: [landlord, kim],
        ),
        isEmpty,
      );
      expect(
        itemChips(
          text: 'Your landlord, Kim Min, agreed.',
          items: [landlord, kim],
        ),
        [landlord, kim],
      );
    });

    test('matches whole words in Korean too', () {
      const owner = AskTarget(key: 'entity:owner', title: '임대인 김민수');
      expect(itemChips(text: '임대인 김민수님이 말했어요', items: [owner]), isEmpty);
      expect(itemChips(text: '임대인 김민수 씨', items: [owner]), [owner]);
    });
  });

  group('canAsk', () {
    test('needs a question for a map item, even a document', () {
      expect(canAsk(text: '', target: lease), isFalse);
      expect(canAsk(text: '  ', target: lease), isFalse);
      expect(canAsk(text: 'What does it say?', target: lease), isTrue);
      expect(canAsk(text: 'Where is it?', target: deposit), isTrue);
    });

    test("doesn't let an added file carry a map item without a question", () {
      expect(canAsk(text: '', target: lease, attachedCount: 1), isFalse);
    });

    test('sends a file added to the box on its own', () {
      expect(canAsk(text: '', target: null, attachedCount: 1), isTrue);
      expect(canAsk(text: '', target: null), isFalse);
    });

    test('waits for an upload still going', () {
      expect(
        canAsk(text: 'Hello', target: null, attachmentPending: true),
        isFalse,
      );
    });
  });
}
