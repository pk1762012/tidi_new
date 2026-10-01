// Plan items 2+3 (2026-10-01): DdpiAuthPage renders the server's single
// sell-authorization guide, with built-in copy only as the offline fallback.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = File('lib/components/home/portfolio/DdpiAuthPage.dart')
      .readAsStringSync();
  final api = File('lib/service/AqApiService.dart').readAsStringSync();

  test('fetches the shared guide endpoint', () {
    expect(api, contains("api/sell-auth/guides/"));
    expect(page, matches(RegExp(r'getSellAuthGuide\(\s*widget\.broker\.broker')));
  });

  test('steps, link and title come from the guide with a fallback', () {
    expect(page, contains("_stepRow('\${index + 1}', _guideSteps[index])"));
    expect(page, contains('if (_guideOpenUrl != null)'));
    expect(page, contains('return _manualAuthorizationSteps;'));
    expect(page, contains(': _guideTitle,'));
    expect(page, isNot(contains('"Manual Authorization Required"')));
  });
}
