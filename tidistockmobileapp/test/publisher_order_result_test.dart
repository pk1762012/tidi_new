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
}
