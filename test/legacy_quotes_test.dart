import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/lawyers/legacy_quotes.dart';

Json money(int minor) => {'amountMinor': minor, 'currency': 'GBP'};

Json quotation({String expiresAt = '2099-01-01T00:00:00Z'}) => {
  'id': 'q1',
  'total': money(45000),
  'expiresAt': expiresAt,
};

void main() {
  test('money and expiry', () {
    expect(formatMoney(money(45000)), '£450');
    expect(formatMoney(money(45050)), '£450.50');
    expect(quoteExpired(quotation(expiresAt: '2000-01-01T00:00:00Z')), isTrue);
    expect(usesQuotes({'workflow': 'LEGACY'}), isTrue);
    expect(usesQuotes({}), isTrue);
    expect(usesQuotes({'workflow': 'DIRECT'}), isFalse);
    expect(usesQuotes({'workflow': 'KR_DIRECT'}), isFalse);
  });

  Future<List<String>> pump(
    WidgetTester t,
    Json detail, {
    Future<bool> Function(BuildContext, Json, String)? openPayment,
    String paymentStatus = 'SUCCEEDED',
  }) async {
    final calls = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              LegacyQuoteStage(
                detail: detail,
                item: '/client/lawyer-requests/r1',
                tenant: 'UK',
                locked: false,
                run: (fn) => fn(),
                onChanged: () async {},
                openPayment: openPayment,
                paymentCheckEvery: Duration.zero,
                request: (method, path, {body}) async {
                  calls.add('$method $path${body == null ? '' : ' $body'}');
                  if (path.endsWith('/payment') && method == 'POST') {
                    return {
                      'intent': {
                        'clientSecret': 'pi_x_secret',
                        'publishableKey': 'pk_test',
                      },
                    };
                  }
                  if (path.endsWith('/payment')) {
                    return {
                      'payment': {'status': paymentStatus},
                    };
                  }
                  return {};
                },
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return calls;
  }

  testWidgets('a quote is accepted or declined by its claim', (t) async {
    final calls = await pump(t, {
      'status': 'QUOTED',
      'workflow': 'LEGACY',
      'lawyers': [
        {
          'claimId': 'c1',
          'lawyer': {'name': 'Sarah Kim'},
          'quote': {
            'type': 'FIXED_FEE',
            'amount': money(45000),
            'message': 'I can help',
          },
          'quotation': quotation(),
        },
      ],
    });
    expect(find.text('Quote received'), findsOneWidget);
    expect(find.text('Accept and pay £450'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('quote-decline-c1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quote-accept-c1')));
    await t.pumpAndSettle();
    expect(calls, [
      'POST /client/lawyer-requests/r1/decline {claimId: c1}',
      'POST /client/lawyer-requests/r1/confirm {disclosureAcknowledged: true, claimId: c1}',
    ]);
  });

  testWidgets('the accepted quote is paid through Stripe, then checked', (
    t,
  ) async {
    Json? opened;
    final calls = await pump(
      t,
      {
        'status': 'CONFIRMED',
        'awaitingPayment': true,
        'lawyer': {'name': 'Sarah Kim'},
        'quotation': quotation(),
      },
      openPayment: (_, intent, payLabel) async {
        opened = intent;
        return true;
      },
    );
    await t.tap(find.byKey(const ValueKey('quote-pay')));
    await t.pumpAndSettle();
    expect(opened?['clientSecret'], 'pi_x_secret');
    expect(calls, [
      'POST /client/lawyer-requests/r1/quotations/q1/payment {}',
      'GET /client/lawyer-requests/r1/payment',
    ]);
    expect(
      find.text('Your payment went through. Setting up your engagement…'),
      findsOneWidget,
    );
  });

  testWidgets('a quote that expired before it was paid can\'t be paid', (
    t,
  ) async {
    await pump(t, {
      'status': 'CONFIRMED',
      'awaitingPayment': true,
      'lawyer': {'name': 'Sarah Kim'},
      'quotation': quotation(expiresAt: '2000-01-01T00:00:00Z'),
    });
    expect(find.byKey(const ValueKey('quote-pay')), findsNothing);
  });
}
