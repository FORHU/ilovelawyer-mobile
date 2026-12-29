import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_date.dart';

void main() {
  final draft = {
    'id': 'd',
    'dateSuggestions': [
      {'date': '2026-04-07', 'purpose': 'Deposit paid'},
      {'date': '2026-05-01', 'purpose': 'Tenancy ended'},
      {'date': '2026-02-30', 'purpose': 'Not a day'},
    ],
  };

  test('offers every clear date in the file, in order', () {
    expect(suggestedProofDates(draft), [
      (date: '2026-04-07', purpose: 'Deposit paid'),
      (date: '2026-05-01', purpose: 'Tenancy ended'),
    ]);
  });

  test('falls back to the one date an older API offers', () {
    expect(
      suggestedProofDates({
        'dateSuggestion': {'date': '2026-04-07', 'purpose': 'Deposit paid'},
      }),
      [(date: '2026-04-07', purpose: 'Deposit paid')],
    );
  });

  test('confirms every ticked date as events', () {
    expect(
      proofDateConfirmation(suggestedProofDates(draft), draft),
      {
        'events': [
          {'date': '2026-04-07', 'purpose': 'Deposit paid'},
          {'date': '2026-05-01', 'purpose': 'Tenancy ended'},
        ],
      },
    );
    expect(proofDateConfirmation(const [], draft), {'eventDate': null});
    expect(
      proofDateConfirmation([(date: '2020-01-01', purpose: 'Gone')], draft),
      {'eventDate': null},
    );
  });
}
