/// Pins the 2026-09-17 broker-connect persistence contract (port of
/// Alphab2bapp `brokerConnectionVerification.test.js` + the
/// `fundsRefreshContract` same-broker token-rotation case).
///
/// Source-content pins, like the RN suite: they lock the shape of the
/// guard so a refactor cannot quietly reintroduce "a WebView login is a
/// saved connection" or "an unreadable record is a brokerless account".
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('SDK-lane connect verifies persistence before success', () {
    final screen =
        _read('lib/components/home/portfolio/Phase3SdkConnectScreen.dart');

    test('verification runs before housekeeping and before pop(true)', () {
      final verifyIdx = screen.indexOf('if (!await _verifyPersisted()) return;');
      final popIdx = screen.indexOf('Navigator.of(context).pop(true)');
      final housekeepingIdx = screen.indexOf(
        "CacheService.instance.invalidate('aq/user/brokers:\${widget.email}');",
      );
      expect(verifyIdx, greaterThan(-1));
      expect(popIdx, greaterThan(verifyIdx));
      expect(housekeepingIdx, greaterThan(verifyIdx));
    });

    test('reads the SDK-native status endpoint via the shared client', () {
      expect(screen, contains('client.verifyPersistedBrokerConnection('));
      expect(screen, contains('AqSdkService.instance.client'));
    });

    test('fails CLOSED on contradiction: clears OAuth phase, stays open', () {
      final catchIdx =
          screen.indexOf('on BrokerPersistenceNotVerifiedError catch (e)');
      expect(catchIdx, greaterThan(-1));
      final block = screen.substring(catchIdx, catchIdx + 900);
      expect(block, contains('_oauthExtraBody = null'));
      expect(block, contains('return false'));
      expect(block, isNot(contains('pop(true)')));
    });

    test('fails OPEN when the record cannot be read', () {
      expect(screen, contains('onUnreadable:'));
      // The unreadable branch must NOT be turned into a block.
      final unreadableIdx = screen.indexOf('onUnreadable:');
      final tail = screen.substring(unreadableIdx, unreadableIdx + 500);
      expect(tail, contains('return true'));
    });

    test('the verification read bypasses the warm user cache', () {
      final invalidateIdx =
          screen.indexOf('AqApiService.instance.invalidateUserCache();');
      final verifyIdx = screen.indexOf('if (!await _verifyPersisted()) return;');
      expect(invalidateIdx, greaterThan(-1));
      expect(invalidateIdx, lessThan(verifyIdx));
    });
  });

  group('BrokerSelectionPage never fabricates a saved connection', () {
    final page = _read('lib/components/home/portfolio/BrokerSelectionPage.dart');

    test('auth-success path re-reads canonical brokers, bounded', () {
      expect(page, contains('_readConnectionAfterConnect(brokerConfig)'));
      expect(page, contains('for (var attempt = 0; attempt < 2; attempt += 1)'));
    });

    test('no credential-less status:connected stub after auth success', () {
      final successIdx = page.indexOf('if (result == true) {');
      final endIdx = page.indexOf('Future<BrokerConnection?> _readConnectionAfterConnect');
      final block = page.substring(successIdx, endIdx);
      expect(block, isNot(contains("status: 'connected'")));
      expect(block, contains('could not be confirmed yet'));
    });
  });

  group('Rebalance: an unreadable record is not a brokerless account', () {
    final page = _read('lib/components/home/portfolio/RebalanceReviewPage.dart');

    test('_checkBrokerConnection preserves selection on read failure', () {
      final stepIdx = page.indexOf('// ── Step 1: Check user-level broker status');
      final pickerIdx = page.indexOf('BrokerSelectionPage.show(', stepIdx);
      final failedIdx = page.indexOf('if (read.failed) {', stepIdx);
      expect(failedIdx, greaterThan(-1));
      expect(failedIdx, lessThan(pickerIdx));
      final block = page.substring(failedIdx, pickerIdx);
      expect(block, contains('_showBrokerRefreshFailed()'));
      expect(block, contains('return null'));
    });

    test('initState fallback does not open the picker on read failure', () {
      expect(page, contains('final prefetchReadFailed = await _prefetchBroker();'));
      expect(page, contains('if (prefetchReadFailed && mounted) {'));
    });

    test('user-facing copy keeps the selection', () {
      expect(page, contains('Your broker selection was not changed.'));
    });
  });

  group('Same-broker OAuth refresh invariant', () {
    final page = _read('lib/components/home/portfolio/RebalanceReviewPage.dart');

    test('funds probe retries with canonical credentials when the token rotated',
        () {
      expect(page, contains('final tokenRotated = fresh != null &&'));
      expect(page, contains('fresh.jwtToken != connectedBroker.jwtToken'));
      final retryIdx = page.indexOf('fundsResp = await _fetchFundsFor(fresh);');
      final dialogIdx = page.indexOf(
        'await _showTokenExpiredDialog(connectedBroker.broker);',
      );
      expect(retryIdx, greaterThan(-1));
      expect(retryIdx, lessThan(dialogIdx));
    });

    test('canonical read bypasses the user cache and checks status', () {
      final idx = page.indexOf('Future<BrokerConnection?> _readCanonicalCredentials');
      final block = page.substring(idx, idx + 1600);
      expect(block, contains('invalidateUserCache()'));
      expect(block, contains("!= 'connected'"));
    });
  });

  group('AqApiService.readUserDetails separates unreadable from empty', () {
    final svc = _read('lib/service/AqApiService.dart');

    test('exposes a failed flag distinct from a null user', () {
      expect(svc, contains('class UserDetailsRead'));
      expect(svc, contains('const UserDetailsRead.failed(this.error)'));
      expect(svc, contains('Future<UserDetailsRead> readUserDetails(String email)'));
    });

    test('404 is a positive empty read; other non-200 is unreadable', () {
      expect(svc, contains('if (resp.statusCode == 404) {'));
      expect(svc, contains("UserDetailsRead.failed('HTTP \${resp.statusCode}')"));
    });
  });
}
