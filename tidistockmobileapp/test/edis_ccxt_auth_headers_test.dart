/// Tidi QA 2026-10-09: a Fyers customer with eDIS enabled got
/// "Authorization Failed — Failed to get holdings form (401)". The Fyers
/// eDIS calls were sent without the signed ccxt headers (@validate_token),
/// and the Angel One check targeted a non-existent route
/// (/angelone/verify-dis) — also unsigned. Pin the request shape.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final api = File('lib/service/AqApiService.dart').readAsStringSync();

  String block(String name) {
    final i = api.indexOf('Future<http.Response> $name(');
    expect(i, isNonNegative, reason: name);
    return api.substring(i, api.indexOf('\n  }\n', i));
  }

  test('Fyers eDIS calls send the signed ccxt headers', () {
    for (final name in ['fyersGenerateTpin', 'fyersSubmitHoldings']) {
      final b = block(name);
      expect(b, contains('headers: _headers()'), reason: name);
      expect(b, isNot(contains("headers: {'Content-Type'")), reason: name);
    }
  });

  test('Angel One eDIS check hits /angelone/verify-edis, signed, with email',
      () {
    final b = block('angelOneVerifyDis');
    expect(b, contains("angelone/verify-edis"));
    expect(b, isNot(contains("angelone/verify-dis'")));
    expect(b, contains('headers: _headers()'));
    expect(b, contains("'userEmail'"));
  });

  test('no ccxt call is sent with a bare Content-Type header', () {
    final bare = RegExp(
      r"Uri\.parse\('\$\{ccxtUrl\}[^']*'\),\s*headers: \{'Content-Type'",
    );
    expect(bare.hasMatch(api), isFalse);
  });
}
