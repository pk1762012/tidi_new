// Pins the idempotency contract that locked four accounts out of Kotak on
// 2026-09-21. The connect route stored `phone_number` as "+91XXXXXXXXXX" and
// the reconnect forms prepended "+91" again, so the backend received
// fourteen digits and rejected it — with the mobile field read-only, leaving
// the customer no way out.
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/utils/indian_mobile.dart';

void main() {
  group('normalizeIndianMobile', () {
    test('the shapes a form or a stored field can produce', () {
      for (final input in [
        '9876543210',
        '+919876543210',
        '919876543210',
        '09876543210',
        '+91 98765 43210',
        '+91-98765-43210',
      ]) {
        expect(normalizeIndianMobile(input), '9876543210', reason: input);
      }
    });

    test('reduces the double-prefixed form — the regression', () {
      expect(normalizeIndianMobile('+91+919876543210'), '9876543210');
    });

    test('is stable under a form that keeps re-prefixing', () {
      var v = '+919876543210';
      for (var i = 0; i < 5; i++) {
        v = '+91${normalizeIndianMobile(v)}';
      }
      expect(normalizeIndianMobile(v), '9876543210');
    });

    test('never truncates a genuine ten-digit number beginning 91', () {
      expect(normalizeIndianMobile('9198765432'), '9198765432');
    });

    test('rejects what is not a mobile', () {
      for (final input in [null, '', '   ', '98765', '+91', 'not a phone']) {
        expect(normalizeIndianMobile(input), isNull, reason: '$input');
      }
    });
  });

  group('toE164IndianMobile', () {
    test('builds the form Kotak NEO requires', () {
      expect(toE164IndianMobile('9876543210'), '+919876543210');
      expect(toE164IndianMobile('+91+919876543210'), '+919876543210');
    });

    test('null in, null out — never "+91null"', () {
      expect(toE164IndianMobile(null), isNull);
      expect(toE164IndianMobile('rubbish'), isNull);
    });
  });
}
