import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'accepted broker orders are not described as unconfirmed submissions',
    () {
      final source = File(
        'lib/components/home/portfolio/ExecutionStatusPage.dart',
      ).readAsStringSync();

      expect(
        source,
        contains(r"'Order accepted by $_effectiveBrokerName — $brokerStatus'"),
      );
      expect(
        source,
        contains(
          r"'${row.effectiveFilledQuantity} of ${row.quantity} filled$price. '",
        ),
      );
      expect(source, contains("row['status'] = switch (sdkStatus)"));
      expect(source, contains("result.orderType ?? 'MARKET'"));
      expect(source, contains("result.exchange ?? 'NSE'"));
      expect(source, contains(r"₹${result.price!.toStringAsFixed(2)}"));
      expect(source, contains('_openBrokerVerifiedRepair'));
      expect(source, contains("'Check & Retry Orders'"));
      expect(source, isNot(contains("'View Portfolio / Repair'")));
    },
  );
}
