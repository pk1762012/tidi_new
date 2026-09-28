import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('protected cash reservation is reviewable and never a retry loop', () {
    final source = _read(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    );
    expect(source, contains("_contractActionCode == 'REVIEW_OTHER_PORTFOLIO'"));
    expect(source, contains('_reviewOtherPortfolio'));
    expect(
      source,
      contains('_applyRebalanceContract(Map<String, dynamic>.from(refusal))'),
    );
  });

  test('funds verification uses AlphaB2B broker-specific routes', () {
    final source = _read('lib/service/AqApiService.dart');
    expect(source, contains("'upstox': 'upstox/funds'"));
    expect(source, contains("'icicidirect': 'icici/funds'"));
    expect(source, contains("'dhan': 'dhan/funds'"));
    expect(
      source,
      isNot(contains("Uri.parse('\${ccxtUrl}rebalance/fetch-funds')")),
    );
  });

  test('SDK result hydration understands broker fill vocabulary', () {
    final source = _read(
      'lib/components/home/portfolio/ExecutionStatusPage.dart',
    );
    expect(source, contains("'COMPLETE'"));
    expect(source, contains("'EXECUTED'"));
    expect(source, contains("'TRADED'"));
  });
}
