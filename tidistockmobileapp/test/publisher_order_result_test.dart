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
}
