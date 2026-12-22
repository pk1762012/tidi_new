import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/market/scans/ScanUi.dart';

void main() {
  test('technical row facts: trend, RSI, distance from high, patterns', () {
    final facts = technicalRowFacts({
      'Trend': 'Bullish',
      'RSI_14': 66.4,
      '52_Week_High': 2860,
      'Last_Close': '2860.00',
      'Patterns': {'Hammer': 'Bullish', 'Doji': 'Neutral'},
    });
    expect(facts, ['Bullish', 'RSI 66', 'Near 52W high', '2 patterns']);
  });

  test('technical row facts skip missing values', () {
    expect(technicalRowFacts({'Last_Close': 100}), isEmpty);
  });
}
