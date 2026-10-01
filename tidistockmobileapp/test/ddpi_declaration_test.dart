// Plan item 4 (2026-10-01): ask once about DDPI right after connecting.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/widgets/ddpi_declaration_sheet.dart';

Map<String, dynamic> user(String broker, [Map<String, dynamic> extra = const {}]) => {
      'connected_brokers': [
        {'broker': broker, 'status': 'connected', ...extra},
      ],
    };

void main() {
  test('asks for a connected broker without an answer', () {
    expect(needsDdpiQuestion(user('Upstox'), 'Upstox'), isTrue);
  });

  test('skips answered, expired, Zerodha and DummyBroker', () {
    expect(needsDdpiQuestion(user('Upstox', {'ddpi_self_declared': 'no'}), 'Upstox'), isFalse);
    expect(needsDdpiQuestion(user('Upstox', {'status': 'expired'}), 'Upstox'), isFalse);
    expect(needsDdpiQuestion(user('Zerodha'), 'Zerodha'), isFalse);
    expect(needsDdpiQuestion(user('DummyBroker'), 'DummyBroker'), isFalse);
    expect(needsDdpiQuestion(null, 'Upstox'), isFalse);
  });

  test('asked after a successful connect; never writes authorization', () {
    final page = File('lib/components/home/portfolio/BrokerSelectionPage.dart').readAsStringSync();
    expect(page, contains('await maybeAskDdpiDeclaration('));
    final sheet = File('lib/widgets/ddpi_declaration_sheet.dart').readAsStringSync();
    expect(sheet, isNot(contains('is_authorized_for_sell')));
    final api = File('lib/service/AqApiService.dart').readAsStringSync();
    expect(api, contains('api/sell-auth/ddpi-declaration'));
  });
}
