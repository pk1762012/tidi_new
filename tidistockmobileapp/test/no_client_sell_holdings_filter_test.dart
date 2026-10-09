/// 2026-10-09: the review screen must not drop SELL legs based on a
/// phone-side broker-holdings read. The server caps every SELL at the live
/// broker holding at order time; a client copy can only disagree with it and
/// silently remove a SELL the server approved (an advisor exit the customer
/// would then never execute). The removed filter never ran in production —
/// its Node route 500'd on every call — so pin that it stays gone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File(
    'lib/components/home/portfolio/RebalanceReviewPage.dart',
  ).readAsStringSync();

  test('review screen does not read broker holdings to filter SELL legs', () {
    expect(page, isNot(contains('getBrokerHoldings(')));
    expect(page, isNot(contains('_parseBrokerHoldings')));
    expect(page, isNot(contains('not held in')));
    expect(page, isNot(contains('No valid trades remaining after holdings check')));
  });
}
