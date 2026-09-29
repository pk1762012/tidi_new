import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/portfolio/order_status_payload.dart';

void main() {
  test('prefers OPEN execution ledger over confirmed holdings', () {
    final rows = extractOrderStatusRows({
      'data': {
        'advice_executed': {
          'order_results': [
            {
              'symbol': 'TAPARIA',
              'orderId': '260929000195646',
              'orderStatus': 'OPEN',
              'filledShares': 0,
              'quantity': 7,
            },
          ],
        },
        'user_net_pf_model': {
          'order_results': [
            {'symbol': 'IDEA-EQ', 'orderStatus': 'COMPLETE'},
          ],
        },
      },
    });

    expect(rows, hasLength(1));
    expect((rows.single as Map)['symbol'], 'TAPARIA');
    expect((rows.single as Map)['orderStatus'], 'OPEN');
  });

  test('falls back to holdings for legacy responses', () {
    final rows = extractOrderStatusRows({
      'data': {
        'user_net_pf_model': {
          'order_results': [
            {'symbol': 'IDEA-EQ', 'orderStatus': 'COMPLETE'},
          ],
        },
      },
    });

    expect(rows, hasLength(1));
    expect((rows.single as Map)['symbol'], 'IDEA-EQ');
  });
}
