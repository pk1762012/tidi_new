import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/widgets/ChartOfTheDayCard.dart';

FundamentalScanItem _scan(String id, {required bool free, int stocks = 0}) =>
    FundamentalScanItem.fromJson({
      'id': id,
      'slug': id,
      'title': id,
      'description': 'd',
      'isFree': free,
      'stocks': [
        for (var i = 0; i < stocks; i++) {'displaySymbol': 'S$i', 'companyName': 'C$i'},
      ],
    });

void main() {
  test('scan of the day rotates daily through free scans', () {
    final scans = [
      _scan('a', free: true),
      _scan('pro', free: false),
      _scan('b', free: true),
    ];
    final d0 = DateTime(2026, 1, 1);
    expect(FundamentalScanItem.ofTheDay(scans, d0)!.id, 'a');
    expect(FundamentalScanItem.ofTheDay(scans, d0.add(const Duration(days: 1)))!.id, 'b');
    expect(FundamentalScanItem.ofTheDay(const []), isNull);
  });

  test("today's charts: three distinct stocks that move on each day", () {
    final scan = _scan('a', free: true, stocks: 10);
    final d0 = DateTime(2026, 1, 1);
    final day0 = ChartOfTheDayCard.pickStocks(scan, d0).map((s) => s.symbol).toList();
    final day1 = ChartOfTheDayCard.pickStocks(scan, d0.add(const Duration(days: 1)))
        .map((s) => s.symbol)
        .toList();
    expect(day0, ['S0', 'S1', 'S2']);
    expect(day1, ['S3', 'S4', 'S5']);
    expect(ChartOfTheDayCard.pickStocks(_scan('x', free: true)), isEmpty);
  });
}
