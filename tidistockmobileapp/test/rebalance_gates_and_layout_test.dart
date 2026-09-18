// Guards for the five defects reported on 2026-09-18 against the tidi app,
// before the store build. See
// prod-alphaquark-github/docs/server_issues/2026-09-18-tidi-rebalance-gates.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('broker disconnect', () {
    final api = _read('lib/service/AqApiService.dart');
    final manage =
        _read('lib/components/home/portfolio/ManageBrokersPage.dart');

    test('reports the authoritative result instead of always succeeding', () {
      expect(api, contains('class BrokerDisconnectResult'));
      expect(api, contains('Future<BrokerDisconnectResult> disconnectBroker'));
      // The caller must be able to tell failure from success.
      expect(manage, contains('if (!result.ok)'));
      expect(manage, contains('Could not disconnect'));
    });

    test('a disconnect no longer claims the customer needs no broker', () {
      // Scoped to disconnectBroker's own body: `saveNoBrokerRequired` still
      // sends this flag, and should — that is the explicit opt-out. Only the
      // disconnect path must not, because conflating the two suppressed the
      // broker picker on the rebalance screen.
      final start = api.indexOf('disconnectBroker({');
      expect(start, greaterThan(-1));
      final end = api.indexOf('Future<http.Response> _disconnectUserBroker', start);
      expect(end, greaterThan(start));
      final body = api.substring(start, end);
      expect(body.contains("'noBrokerRequired': true"), isFalse);
    });

    test('only the explicit opt-out sets the no-broker preference', () {
      // Exactly one `true` writer: _handleContinueWithoutBroker.
      final trueWrites = 'setNoBrokerPreference(true)'.allMatches(manage).length;
      expect(trueWrites, 1);
      expect(manage, contains('_handleContinueWithoutBroker'));
    });
  });

  group('rebalance calculate', () {
    final page =
        _read('lib/components/home/portfolio/RebalanceReviewPage.dart');

    test('userFund is read from live broker funds, not hardcoded', () {
      expect(page, contains('_resolveUserFund'));
      expect(page, contains('availablecash'));
      // The old pin.
      expect(page.contains("final userFund = '0';"), isFalse);
    });

    test("'0' survives only as the documented fallback", () {
      expect(page, contains("if (broker == null || broker.broker == 'DummyBroker') return '0';"));
    });

    test('the subscription-amount gate is driven by status, not message text',
        () {
      expect(
        page,
        contains("msgLower.contains('subscription amount') && serverStatus == 1"),
      );
    });

    test('the low-allowed-balance gate stays status-driven', () {
      expect(page, contains('_lowAllowedBalanceBlocking = serverStatus == 1'));
    });
  });

  group('layout', () {
    test('no button is wrapped in a fixed-height SizedBox', () {
      // A fixed height clips a label that scales with the system font.
      final offenders = <String>[];
      final pattern = RegExp(
        r'SizedBox\(\s*(?:width:\s*double\.infinity,\s*)?height:\s*\d+,\s*child:\s*(?:Elevated|Outlined|Text)Button',
      );
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (pattern.hasMatch(entity.readAsStringSync())) {
          offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty,
          reason: 'use ConstrainedBox(minHeight:) so the button grows');
    });

    test('text scaling is clamped once at the app root', () {
      final main = _read('lib/main.dart');
      expect(main, contains('MediaQuery.withClampedTextScaling'));
      expect(main, contains('maxScaleFactor: 1.3'));
    });
  });
}
