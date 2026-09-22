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
    final screen = _read(
      'lib/components/home/portfolio/Phase3SdkConnectScreen.dart',
    );

    test('verification runs before housekeeping and before pop(true)', () {
      final verifyIdx = screen.indexOf(
        'if (!await _verifyPersisted()) return;',
      );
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
      final catchIdx = screen.indexOf(
        'on BrokerPersistenceNotVerifiedError catch (e)',
      );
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
      final invalidateIdx = screen.indexOf(
        'AqApiService.instance.invalidateUserCache();',
      );
      final verifyIdx = screen.indexOf(
        'if (!await _verifyPersisted()) return;',
      );
      expect(invalidateIdx, greaterThan(-1));
      expect(invalidateIdx, lessThan(verifyIdx));
    });
  });

  group('BrokerSelectionPage never fabricates a saved connection', () {
    final page = _read(
      'lib/components/home/portfolio/BrokerSelectionPage.dart',
    );

    test('auth-success path re-reads canonical brokers, bounded', () {
      expect(page, contains('_readConnectionAfterConnect(brokerConfig)'));
      expect(
        page,
        contains('for (var attempt = 0; attempt < 2; attempt += 1)'),
      );
    });

    test('no credential-less status:connected stub after auth success', () {
      final successIdx = page.indexOf('if (result == true) {');
      final endIdx = page.indexOf(
        'Future<BrokerConnection?> _readConnectionAfterConnect',
      );
      final block = page.substring(successIdx, endIdx);
      expect(block, isNot(contains("status: 'connected'")));
      expect(block, contains('could not be confirmed yet'));
    });
  });

  group('Rebalance: an unreadable record is not a brokerless account', () {
    final page = _read(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    );

    test('_checkBrokerConnection preserves selection on read failure', () {
      final stepIdx = page.indexOf(
        '// ── Step 1: Check user-level broker status',
      );
      final pickerIdx = page.indexOf('BrokerSelectionPage.show(', stepIdx);
      final failedIdx = page.indexOf('if (read.failed) {', stepIdx);
      expect(failedIdx, greaterThan(-1));
      expect(failedIdx, lessThan(pickerIdx));
      final block = page.substring(failedIdx, pickerIdx);
      expect(block, contains('_showBrokerRefreshFailed()'));
      expect(block, contains('return null'));
    });

    test('initState fallback does not open the picker on read failure', () {
      expect(
        page,
        contains('final prefetchReadFailed = await _prefetchBroker();'),
      );
      expect(page, contains('if (prefetchReadFailed && mounted) {'));
    });

    test('user-facing copy keeps the selection', () {
      expect(page, contains('Your broker selection was not changed.'));
    });
  });

  group('Same-broker OAuth refresh invariant', () {
    final page = _read(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    );

    test(
      'funds probe retries with canonical credentials when the token rotated',
      () {
        expect(
          page,
          matches(RegExp(r'final tokenRotated\s*=\s*fresh != null &&')),
        );
        expect(page, contains('fresh.jwtToken != connectedBroker.jwtToken'));
        final retryIdx = page.indexOf(
          'fundsResp = await _fetchFundsFor(fresh);',
        );
        final dialogIdx = page.indexOf(
          'await _showTokenExpiredDialog(connectedBroker.broker);',
        );
        expect(retryIdx, greaterThan(-1));
        expect(retryIdx, lessThan(dialogIdx));
      },
    );

    test('canonical read bypasses the user cache and checks status', () {
      final idx = page.indexOf(
        'Future<BrokerConnection?> _readCanonicalCredentials',
      );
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
      expect(
        svc,
        contains('Future<UserDetailsRead> readUserDetails(String email)'),
      );
    });

    test('404 is a positive empty read; other non-200 is unreadable', () {
      expect(svc, contains('if (resp.statusCode == 404) {'));
      expect(
        svc,
        contains("UserDetailsRead.failed('HTTP \${resp.statusCode}')"),
      );
    });
  });

  // ── 2026-09-18, tidi SDK APK ───────────────────────────────────────
  // Upstox showed `broker_login_url_missing (HTTP 400)` and ICICI
  // `broker_persist_failed (HTTP 400)` — our internal symptoms, not the
  // cause. The causes ("Check your 'client_id' and 'redirect_uri'…"
  // UDAPI100068, and Breeze "Authentication Fail :: Invalid Checksum.")
  // were already in the response body under `upstream`, and both are
  // self-service fixes in the broker's developer portal.
  group('A broker rejection shows the reason, not just the code', () {
    final screen = _read(
      'lib/components/home/portfolio/Phase3SdkConnectScreen.dart',
    );

    test('the reason is mined from detail and then from upstream', () {
      expect(
        screen,
        contains('static String? _reasonFrom(SdkRequestError error)'),
      );
      final idx = screen.indexOf(
        'static String? _reasonFrom(SdkRequestError error)',
      );
      final block = screen.substring(idx, idx + 1800);
      expect(
        block,
        contains('clean(error.detail)'),
        reason: 'the backend detail wins when present',
      );
      expect(
        block,
        contains("raw['upstream']"),
        reason:
            'older backends only sent upstream — do not require a paired deploy',
      );
      expect(block, contains("'error_message'"));
      expect(block, contains("'message'"));
    });

    test('the code is a separate secondary line, never the whole message', () {
      expect(screen, contains('String? _lastErrorCode;'));
      final idx = screen.indexOf('void _onError(SdkRequestError error)');
      final block = screen.substring(idx, idx + 900);
      expect(block, contains('final reason = _reasonFrom(error);'));
      expect(
        block,
        contains('_lastError =\n          reason ??'),
        reason: 'the human sentence leads; the code never stands alone',
      );
      expect(block, contains('_lastErrorCode ='));
    });

    test('the fallback names the credentials, not the IP whitelist', () {
      final idx = screen.indexOf('void _onError(SdkRequestError error)');
      final block = screen.substring(idx, idx + 900);
      // The "Dedicated IP required" panel is correctly scoped to
      // whitelist brokers and stays — but it must not be the only
      // actionable-looking thing when the failure is a credential or
      // redirect-URL mismatch.
      expect(block, contains('Redirect URL'));
      expect(block, contains('developer portal'));
    });
  });

  // ── 2026-09-19, Upstox tenant redirect mismatch ───────────────────
  group('OAuth token exchange preserves the authorize redirect URL', () {
    final sdkFlow = _read(
      '../../alphaquark-mobile-sdk/packages/flutter/lib/src/widgets/'
      'webview_auth_flow.dart',
    );

    test('the WebView sends its exact redirect URL to exchange-token', () {
      final idx = sdkFlow.indexOf('final body = {');
      expect(idx, greaterThan(-1));
      final block = sdkFlow.substring(idx, idx + 700);
      expect(block, contains("'redirectUrl': widget.redirectUrl"));
      expect(
        block.indexOf("'redirectUrl': widget.redirectUrl"),
        lessThan(block.indexOf('...transformed')),
        reason: 'callback params may deliberately override only when supplied',
      );
    });
  });
}
