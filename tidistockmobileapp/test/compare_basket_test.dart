import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/market/scans/ScanUi.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';

FundamentalScanStock _s(String sym) =>
    FundamentalScanStock.fromJson({'displaySymbol': sym, 'companyName': sym});

void main() {
  testWidgets('compare basket holds up to four stocks and toggles', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));
    final b = CompareBasket.instance..clear();
    for (final sym in ['A', 'B', 'C', 'D', 'E']) {
      b.toggle(ctx, _s(sym));
    }
    expect(b.items.value.map((s) => s.symbol), ['A', 'B', 'C', 'D']);
    expect(b.contains('E'), isFalse);
    b.toggle(ctx, _s('B'));
    expect(b.items.value.map((s) => s.symbol), ['A', 'C', 'D']);
    expect(b.contains('a.NS'), isTrue);
    b.clear();
    await tester.pump(const Duration(seconds: 5));
  });

  test('row facts: P/E, market cap and distance from the 52-week high', () {
    final s = FundamentalScanStock.fromJson({
      'displaySymbol': 'X',
      'metrics': {'peRatio': 18.24, 'marketCapCr': 12400, 'drawdownFromHighPct': 7.6},
    });
    expect(fundamentalRowFacts(s), ['P/E 18.2', '₹12.4K Cr', '8% below 52W high']);
  });
}
