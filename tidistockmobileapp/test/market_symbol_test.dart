import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/utils/market_symbol.dart';

void main() {
  test('quote suffixes map back to portfolio symbols', () {
    final aligned = alignPricesToRequestedSymbols(
      ['IDEA', 'GIPCL-EQ', 'BRIDGESE'],
      {'IDEA-EQ': 9.2, 'GIPCL': 183.4, 'BRIDGESE': 31.5},
    );

    expect(aligned, {'IDEA': 9.2, 'GIPCL-EQ': 183.4, 'BRIDGESE': 31.5});
  });
}
