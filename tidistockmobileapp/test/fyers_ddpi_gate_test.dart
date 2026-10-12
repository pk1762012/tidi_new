import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/fyers_ddpi.dart';

// 2026-10-12: Fyers DDPI active, our stored flag false → forced eDIS, which
// Fyers refuses (-99). DDPI doc §6.15.
void main() {
  test('live DDPI true skips eDIS even when stored flags are false', () {
    expect(
      fyersCanSellWithoutEdis(
          storedDdpiEnabled: false,
          storedAuthorizedForSell: false,
          liveDdpiEnabled: true),
      isTrue,
    );
  });

  test('false or unknown keeps the existing eDIS behaviour', () {
    for (final live in [false, null]) {
      expect(
        fyersCanSellWithoutEdis(
            storedDdpiEnabled: false,
            storedAuthorizedForSell: false,
            liveDdpiEnabled: live),
        isFalse,
      );
    }
  });

  test('stored authorization still wins without a live answer', () {
    expect(
      fyersCanSellWithoutEdis(
          storedDdpiEnabled: false,
          storedAuthorizedForSell: true,
          liveDdpiEnabled: null),
      isTrue,
    );
  });

  test('parses ccxt answer as tri-state', () {
    expect(parseFyersDdpiStatus({'status': 0, 'ddpi_enabled': true}), isTrue);
    expect(parseFyersDdpiStatus({'status': 0, 'ddpi_enabled': false}), isFalse);
    expect(parseFyersDdpiStatus({'status': 0, 'ddpi_enabled': null}), isNull);
    expect(parseFyersDdpiStatus('oops'), isNull);
  });
}
