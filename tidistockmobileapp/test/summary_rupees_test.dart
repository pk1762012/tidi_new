import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/utils/summary_rupees.dart';

void main() {
  // QA 2026-09-21 item 1: "Invested ₹205, Current ₹205, P&L −0.2% (₹1)".
  test('small totals keep paise so the three tiles agree', () {
    expect(summaryRupees(205.4), '205.40');
    expect(summaryRupees(204.9), '204.90');
    expect(summaryRupees(-0.5), '0.50');
  });

  test('large totals retain the same paise precision', () {
    expect(summaryRupees(1234567.49), '12,34,567.49');
    expect(summaryRupees(999.994), '999.99');
  });
}
