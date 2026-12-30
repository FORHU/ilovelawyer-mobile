import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';

void main() {
  Json record([Json extra = const {}]) => {
    'id': 'c1',
    'title': 'Deposit',
    'where': 'Antipolo',
    ...extra,
  };

  test('off the UK site the header names the region the client gave', () {
    final c = ClientCase.from(record({'region': 'Rizal'}));
    expect(c.placeLabel(korean: false), 'Rizal');
  });

  test('without a region the town stays, and the UK keeps its part', () {
    expect(ClientCase.from(record()).placeLabel(korean: false), 'Antipolo');
    expect(
      ClientCase.from(
        record({'region': 'Rizal', 'ukJurisdiction': 'England'}),
      ).placeLabel(korean: false),
      'Antipolo, England',
    );
  });

  test("the other side: the people entered, or else the overview's", () {
    expect(
      ClientCase.from(
        record({
          'otherSide': ['Bright Homes Ltd'],
        }),
      ).otherPartyNames,
      ['Bright Homes Ltd'],
    );
    expect(
      ClientCase.from(
        record({
          'others': [
            {'name': 'Mr Reyes', 'role': 'Opposing party'},
          ],
          'otherSide': ['Bright Homes Ltd'],
        }),
      ).otherPartyNames,
      ['Mr Reyes'],
    );
  });
}
