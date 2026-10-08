import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/order_result.dart';

void main() {
  test('parses string quantities and SDK broker IDs safely', () {
    final row = OrderResult.fromJson({
      'symbol': 'BRIDGESE',
      'quantity': '24',
      'status': 'FILLED',
      'brokerOrderId': 'broker-123',
      'publisherTag': '10021565',
    });

    expect(row.quantity, 24);
    expect(row.orderId, 'broker-123');
    expect(row.publisherTag, '10021565');
    expect(row.isSuccess, isTrue);
    expect(row.effectiveFilledQuantity, 24);
  });

  test('preserves broker truth for an accepted open limit order', () {
    final row = OrderResult.fromJson({
      'symbol': 'TAPARIA',
      'quantity': 7,
      'status': 'PENDING',
      'orderStatus': 'OPEN',
      'brokerOrderId': '260929000195646',
      'filledQuantity': 0,
      'unfilledQuantity': 7,
      'averagePrice': 0,
      'price': 15.62,
      'orderType': 'LIMIT',
      'exchange': 'BSE',
    });

    expect(row.status, 'pending');
    expect(row.brokerStatus, 'OPEN');
    expect(row.orderId, '260929000195646');
    expect(row.orderType, 'LIMIT');
    expect(row.exchange, 'BSE');
    expect(row.price, 15.62);
    expect(row.effectiveFilledQuantity, 0);
    expect(row.remainingQuantity, 7);
  });

  test('exact-tag refresh preserves an unobserved seventh order', () {
    final initial = [
      OrderResult.fromJson({
        'symbol': 'BRIDGESE',
        'quantity': 24,
        'status': 'PENDING',
        'publisherTag': '10021565',
      }),
      OrderResult.fromJson({
        'symbol': 'TAPARIA',
        'quantity': 14,
        'status': 'PENDING',
        'publisherTag': '44118388',
      }),
    ];
    final polled = [
      OrderResult.fromJson({
        'symbol': 'BRIDGESE',
        'quantity': '24',
        'orderStatus': 'COMPLETE',
        'publisherTag': '10021565',
      }),
      OrderResult.fromJson({
        'symbol': 'TAPARIA',
        'quantity': '14',
        'orderStatus': 'COMPLETE',
        'publisherTag': 'unrelated-tag',
      }),
    ];

    final merged = mergePublisherOrderResults(initial, polled);

    expect(merged, hasLength(2));
    expect(merged.first.isSuccess, isTrue);
    expect(merged.last.symbol, 'TAPARIA');
    expect(merged.last.status, 'pending');
  });

  test('broker refresh updates only the exact Publisher tag', () {
    final initial = [
      OrderResult.fromJson({
        'symbol': 'TAPARIA',
        'transactionType': 'BUY',
        'quantity': 14,
        'status': 'PLACED',
        'publisherTag': '23176486',
      }),
      OrderResult.fromJson({
        'symbol': 'IDEA',
        'transactionType': 'BUY',
        'quantity': 8,
        'status': 'PENDING',
        'publisherTag': 'other-tag',
      }),
    ];

    final open = mergePublisherBrokerStatuses(initial, [
      {
        'tag': '23176486',
        'orderId': '260916151169835',
        'orderStatus': 'OPEN',
        'filledShares': 0,
        'exchange': 'BSE',
        'orderType': 'LIMIT',
      },
      {'tag': 'unrelated-tag', 'orderStatus': 'COMPLETE', 'filledShares': 14},
    ]);

    expect(open.first.status, 'pending');
    expect(open.first.orderId, '260916151169835');
    expect(open.first.exchange, 'BSE');
    expect(open.first.orderType, 'LIMIT');
    expect(open.last.status, 'pending');

    final filled = mergePublisherBrokerStatuses(open, [
      {
        'tag': '23176486',
        'orderId': '260916151169835',
        'orderStatus': 'COMPLETE',
        'filledShares': 14,
      },
    ]);
    expect(filled.first.isSuccess, isTrue);
    expect(filled.last.status, 'pending');

    final stale = mergePublisherBrokerStatuses(filled, [
      {'tag': '23176486', 'orderStatus': 'OPEN', 'filledShares': 0},
    ]);
    expect(stale.first.isSuccess, isTrue);
  });

  test('partial and rejected Publisher orders remain distinct', () {
    final initial = [
      OrderResult.fromJson({
        'symbol': 'TAPARIA',
        'transactionType': 'BUY',
        'quantity': 14,
        'status': 'PLACED',
        'publisherTag': '23176486',
      }),
    ];

    final partial = mergePublisherBrokerStatuses(initial, [
      {'tag': '23176486', 'orderStatus': 'OPEN', 'filledShares': 6},
    ]);
    expect(partial.single.status, 'partial');
    expect(partial.single.effectiveFilledQuantity, 6);
    expect(partial.single.remainingQuantity, 8);

    final rejected = mergePublisherBrokerStatuses(partial, [
      {
        'tag': '23176486',
        'orderStatus': 'REJECTED',
        'orderStatusMessage': 'Exchange rejected the order',
      },
    ]);
    expect(rejected.single.isFailed, isTrue);
    expect(rejected.single.message, 'Exchange rejected the order');
  });

  test('COMPLETE with zero filled and all shares pending is not a fill', () {
    final row = OrderResult.fromJson({
      'symbol': 'TAPARIA',
      'quantity': 8,
      'orderStatus': 'COMPLETE',
      'filledShares': 0,
      'unfilledShares': 8,
    });

    expect(row.status, 'pending');
    expect(row.effectiveFilledQuantity, 0);
    expect(row.remainingQuantity, 8);
    expect(row.toApiJson()['filledShares'], 0);
  });

  test('partial fill is preserved in API projection', () {
    final row = OrderResult.fromJson({
      'symbol': 'IDEA',
      'quantity': 6,
      'orderStatus': 'PARTIALLY FILLED',
      'filledShares': 4,
      'unfilledShares': 2,
    });

    expect(row.isPartial, isTrue);
    expect(row.effectiveFilledQuantity, 4);
    expect(row.remainingQuantity, 2);
    expect(row.toApiJson()['filledQuantity'], 4);
  });

  test('sell authorization recovery uses backend classification only', () {
    final authFailure = OrderResult.fromJson({
      'symbol': 'IDEA',
      'transactionType': 'SELL',
      'quantity': 6,
      'orderStatus': 'REJECTED',
      'classification': 'SELL_AUTH_REQUIRED',
    });
    final ordinaryFailure = OrderResult.fromJson({
      'symbol': 'TCS',
      'transactionType': 'SELL',
      'quantity': 1,
      'orderStatus': 'REJECTED',
      'orderStatusMessage': 'Insufficient funds',
    });

    expect(authFailure.isSellAuthorizationFailure, isTrue);
    expect(authFailure.toApiJson()['classification'], 'SELL_AUTH_REQUIRED');
    expect(ordinaryFailure.isSellAuthorizationFailure, isFalse);
  });

  test('dependent BUY is shown as not attempted, not a broker rejection', () {
    final row = OrderResult.fromJson({
      'symbol': 'KARNAWATI',
      'transactionType': 'BUY',
      'quantity': 62,
      'orderStatus': 'NOT_ATTEMPTED',
      'classification': 'DEPENDENT_LEG_NOT_ATTEMPTED',
      'orderStatusMessage': 'Sell phase failed - buy order not attempted',
    });

    expect(row.isFailed, isTrue);
    expect(row.isNotAttempted, isTrue);
    expect(row.message, contains('not attempted'));
  });

  test('portal broker generic all-sell failure retains AlphaB2B recovery', () {
    final rows = [
      OrderResult.fromJson({
        'symbol': 'BRIDGESE',
        'transactionType': 'SELL',
        'quantity': 9,
        'orderStatus': 'FAILURE',
      }),
      OrderResult.fromJson({
        'symbol': 'SWASTIVI',
        'transactionType': 'SELL',
        'quantity': 20,
        'orderStatus': 'FAILURE',
      }),
    ];

    expect(
      shouldRecoverPortalSellAuthorization(
        brokerName: 'ICICI Direct',
        expectedSellCount: 2,
        results: rows,
      ),
      isTrue,
    );
  });

  test('portal fallback never overrides a stronger failure classification', () {
    final rows = [
      OrderResult.fromJson({
        'symbol': 'BRIDGESE',
        'transactionType': 'SELL',
        'quantity': 9,
        'orderStatus': 'FAILURE',
        'classification': 'TOKEN_EXPIRED',
      }),
    ];

    expect(
      shouldRecoverPortalSellAuthorization(
        brokerName: 'ICICI Direct',
        expectedSellCount: 1,
        results: rows,
      ),
      isFalse,
    );
  });

  test('Upstox static IP mismatch never opens TPIN recovery', () {
    final rows = [
      OrderResult.fromJson({
        'symbol': 'PCJEWELLER-EQ',
        'transactionType': 'SELL',
        'quantity': 2,
        'orderStatus': 'FAILURE',
        'orderStatusMessage':
            'UDAPI1154: Access blocked due to static IP restrictions; configured static IP does not match the request origin IP.',
      }),
    ];

    expect(
      shouldRecoverPortalSellAuthorization(
        brokerName: 'Upstox',
        expectedSellCount: 1,
        results: rows,
      ),
      isFalse,
    );
  });

  group('portal fallback respects a specific broker reason (2026-10-08 ICICI)', () {
    OrderResult icici(String message) => OrderResult.fromJson({
      'symbol': 'IDEA-EQ',
      'transactionType': 'SELL',
      'quantity': 3,
      'orderStatus': 'FAILURE',
      'orderStatusMessage': message,
    });

    for (final message in [
      'Orders not allowed between 15:15 and 15:20:',
      'IOC Order for this stock is allowed in Normal Session only.:',
      'Insufficient funds',
    ]) {
      test('"$message" does not open EDIS recovery', () {
        expect(
          shouldRecoverPortalSellAuthorization(
            brokerName: 'ICICI Direct',
            expectedSellCount: 1,
            results: [icici(message)],
          ),
          isFalse,
        );
      });
    }

    for (final message in [
      'Insufficient Mandate Qty: Please visit the Demat Allocation page to Add Mandate',
      'FAILURE',
      'Order rejected',
    ]) {
      test('"$message" still opens EDIS recovery', () {
        expect(
          shouldRecoverPortalSellAuthorization(
            brokerName: 'ICICI Direct',
            expectedSellCount: 1,
            results: [icici(message)],
          ),
          isTrue,
        );
      });
    }
  });

  test('partial authorization rejection exposes only unfilled quantity', () {
    final row = OrderResult.fromJson({
      'symbol': 'IDEA',
      'transactionType': 'SELL',
      'quantity': 6,
      'orderStatus': 'PARTIALLY FILLED',
      'filledShares': 4,
      'unfilledShares': 2,
      'classification': 'SELL_AUTH_REVOKED',
    });

    expect(row.isPartial, isTrue);
    expect(row.isSellAuthorizationFailure, isTrue);
    expect(row.remainingQuantity, 2);
  });

  test('retry merge preserves full quantity and cumulative partial fills', () {
    final original = OrderResult.fromJson({
      'symbol': 'IDEA',
      'transactionType': 'SELL',
      'quantity': 6,
      'orderStatus': 'PARTIALLY FILLED',
      'filledShares': 4,
      'unfilledShares': 2,
      'averagePrice': 10,
      'classification': 'SELL_AUTH_REQUIRED',
    });
    final retry = OrderResult.fromJson({
      'symbol': 'IDEA',
      'transactionType': 'SELL',
      'quantity': 2,
      'orderStatus': 'COMPLETE',
      'filledShares': 2,
      'unfilledShares': 0,
      'averagePrice': 13,
    });

    final merged = mergeRetryOrderResult(original, retry);

    expect(merged.quantity, 6);
    expect(merged.effectiveFilledQuantity, 6);
    expect(merged.remainingQuantity, 0);
    expect(merged.status, 'success');
    expect(merged.price, 11);
    expect(merged.classification, isNull);
  });

  test('portfolio poll cannot replace the current batch with old holdings', () {
    final current = [
      OrderResult.fromJson({
        'symbol': 'IDEA',
        'quantity': 2,
        'orderId': 'new-order',
        'orderStatus': 'OPEN',
        'filledShares': 1,
        'unfilledShares': 1,
      }),
    ];
    final cumulativeHoldings = [
      OrderResult.fromJson({
        'symbol': 'IDEA',
        'quantity': 12,
        'orderId': 'old-order',
        'orderStatus': 'COMPLETE',
        'filledShares': 10,
      }),
    ];

    final merged = mergeExecutionPollResults(current, cumulativeHoldings);

    expect(merged.single.orderId, 'new-order');
    expect(merged.single.quantity, 2);
    expect(merged.single.effectiveFilledQuantity, 1);
    expect(merged.single.isPartial, isTrue);
  });

  test('exact order-id poll updates status but keeps batch quantity', () {
    final current = [
      OrderResult.fromJson({
        'symbol': 'IDEA',
        'quantity': 2,
        'orderId': 'new-order',
        'orderStatus': 'OPEN',
      }),
    ];
    final poll = [
      OrderResult.fromJson({
        'symbol': 'IDEA',
        'quantity': 12,
        'orderId': 'new-order',
        'orderStatus': 'PARTIAL',
        'filledShares': 1,
        'unfilledShares': 1,
      }),
    ];

    final merged = mergeExecutionPollResults(current, poll);

    expect(merged.single.quantity, 2);
    expect(merged.single.effectiveFilledQuantity, 1);
    expect(merged.single.remainingQuantity, 1);
    expect(merged.single.isPartial, isTrue);
  });

  test(
    'recovery result retains earlier completed buys beside repaired sells',
    () {
      final earlier = [
        OrderResult.fromJson({
          'symbol': 'IDEA-EQ',
          'transactionType': 'BUY',
          'quantity': 11,
          'orderStatus': 'COMPLETE',
          'filledShares': 11,
        }),
        OrderResult.fromJson({
          'symbol': 'BRIDGESE',
          'transactionType': 'SELL',
          'quantity': 9,
          'orderStatus': 'FAILURE',
        }),
      ];
      final repaired = [
        OrderResult.fromJson({
          'symbol': 'BRIDGESE',
          'transactionType': 'SELL',
          'quantity': 9,
          'orderStatus': 'COMPLETE',
          'filledShares': 9,
        }),
      ];

      final merged = mergeRecoveryDisplayResults(earlier, repaired);

      expect(merged, hasLength(2));
      expect(
        merged.map((row) => row.symbol),
        containsAll(['IDEA-EQ', 'BRIDGESE']),
      );
      expect(merged.every((row) => row.isSuccess), isTrue);
    },
  );

  test('current recovery row replaces the earlier state for the same leg', () {
    final earlier = [
      OrderResult.fromJson({
        'symbol': 'ESSARSHPNG-EQ',
        'transactionType': 'SELL',
        'quantity': 2,
        'orderStatus': 'FAILURE',
      }),
    ];
    final repaired = [
      OrderResult.fromJson({
        'symbol': 'ESSARSHPNG',
        'transactionType': 'SELL',
        'quantity': 2,
        'orderStatus': 'COMPLETE',
        'filledShares': 2,
      }),
    ];

    final merged = mergeRecoveryDisplayResults(earlier, repaired);

    expect(merged, hasLength(1));
    expect(merged.single.isSuccess, isTrue);
  });
}
