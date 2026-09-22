import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/utils/market_hours.dart';

void main() {
  // 21 Sep 2026 (Monday) 12:09 UTC = 17:39 IST — the Upstox attempt from QA.
  test('after 15:30 IST on a weekday is closed', () {
    expect(isNseClosedNow(nowUtc: DateTime.utc(2026, 9, 21, 12, 9)), isTrue);
  });
  test('inside 09:15–15:30 IST on a weekday is open', () {
    expect(isNseClosedNow(nowUtc: DateTime.utc(2026, 9, 21, 4, 11)), isFalse);
    expect(isNseClosedNow(nowUtc: DateTime.utc(2026, 9, 21, 3, 45)), isFalse); // 09:15
    expect(isNseClosedNow(nowUtc: DateTime.utc(2026, 9, 21, 3, 44)), isTrue); // 09:14
  });
  test('weekends are closed', () {
    expect(isNseClosedNow(nowUtc: DateTime.utc(2026, 9, 20, 5, 0)), isTrue); // Sunday
  });
}
