import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/portfolio/manual_placement_sheet.dart';
import 'package:tidistockmobileapp/components/home/portfolio/repair_resume_plan.dart';

void main() {
  test('Angel One cautionary rejection is classified as cautionary', () {
    expect(
      isCautionaryListingText(
        'The order cannot be processed as the token is categorised under '
        'cautionary listings by the exchange.',
      ),
      isTrue,
    );
    expect(isCautionaryListingText('Cautionary Listing Restriction'), isTrue);
  });

  test('insufficient funds and empty messages are not cautionary', () {
    expect(
      isCautionaryListingText(
        'Your order has been rejected due to Insufficient Funds.',
      ),
      isFalse,
    );
    expect(isCautionaryListingText('cautionary'), isFalse);
    expect(isCautionaryListingText(null), isFalse);
  });

  test('repair normalisation keeps the rejection reason from ccxt', () {
    final trade = normalizeRepairTrade({
      'advSymbol': 'ESSARSHPNG-EQ',
      'advQTY': 22,
      'advExchange': 'NSE',
      'transactionType': 'BUY',
      'orderStatusMessage':
          'The order cannot be processed as the token is categorised under '
          'cautionary listings by the exchange.',
      'classification': 'RESTRICTED_SCRIP',
    });
    expect(trade, isNotNull);
    expect(isCautionaryListingText(trade!['orderStatusMessage']), isTrue);
    expect(trade['classification'], 'RESTRICTED_SCRIP');
  });
}
