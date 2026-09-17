/// Legacy-lane post-connect persistence verification.
///
/// The SDK lane (`Phase3SdkConnectScreen`) verifies through
/// `AqSdkClient.verifyPersistedBrokerConnection` (`GET /sdk/v1/user/status`).
/// The legacy lane (`BrokerAuthPage` / `BrokerCredentialPage`, reachable
/// when `USE_SDK_BROKER_FLOW=false`) has no SDK session, so it applies the
/// SAME policy to the legacy `api/user/getUser` document:
///
///   - contradiction (record read; `primary_broker || user_broker` names
///     another broker, or `connect_broker_status != "connected"`, or the
///     `connected_brokers[]` slot for this broker is not connected)
///       → [BrokerPersistenceCheck.contradicted] — fail CLOSED
///   - unreadable (network / 5xx / bad body — no evidence either way)
///       → [BrokerPersistenceCheck.unreadable] — fail OPEN
///   - verified → [BrokerPersistenceCheck.verified]
///
/// Port of Alphab2bapp `brokerConnectionVerification.js` (2026-09-17). The
/// RN legacy lane could only be partially guarded because its modals
/// dismiss before the callback runs; tidi's legacy pages own their own
/// route, so they can hold the sheet open on a contradiction.
///
/// The bounded retry covers only the idempotent read, never a broker's
/// single-use OAuth request token.
library;

import 'package:aq_mobile_sdk/aq_mobile_sdk.dart' show brokerNamesMatch;
import 'package:flutter/foundation.dart';

import '../service/AqApiService.dart';

enum BrokerPersistenceOutcome { verified, unreadable, contradicted }

class BrokerPersistenceCheck {
  final BrokerPersistenceOutcome outcome;
  final Map<String, dynamic>? user;
  final String? detail;

  const BrokerPersistenceCheck._(this.outcome, {this.user, this.detail});

  bool get verified => outcome == BrokerPersistenceOutcome.verified;
  bool get contradicted => outcome == BrokerPersistenceOutcome.contradicted;
  bool get unreadable => outcome == BrokerPersistenceOutcome.unreadable;

  /// True when the connect may proceed (verified OR unreadable).
  bool get mayProceed => !contradicted;
}

/// Pure policy on the legacy user document. Exposed for tests.
bool legacyUserNamesBroker(Map<String, dynamic>? user, String expected) {
  if (user == null) return false;
  if ((user['connect_broker_status'] ?? '').toString() != 'connected') {
    return false;
  }
  final canonical =
      (user['primary_broker'] ?? user['user_broker'] ?? '').toString();
  if (!brokerNamesMatch(canonical, expected)) return false;

  final slots = user['connected_brokers'];
  if (slots is List && slots.isNotEmpty) {
    Map? entry;
    for (final item in slots) {
      if (item is Map &&
          brokerNamesMatch((item['broker'] ?? '').toString(), expected)) {
        entry = item;
        break;
      }
    }
    if (entry == null) return false;
    final slotStatus = (entry['status'] ?? '').toString();
    if (slotStatus.isNotEmpty &&
        slotStatus != 'unknown' &&
        slotStatus != 'connected') {
      return false;
    }
  }
  return true;
}

Future<BrokerPersistenceCheck> verifyLegacyPersistedBrokerConnection({
  required String email,
  required String broker,
  int attempts = 2,
  Duration retryDelay = const Duration(milliseconds: 450),
}) async {
  var contradicted = false;
  String? lastDetail;
  Map<String, dynamic>? lastUser;

  for (var attempt = 0; attempt < attempts; attempt += 1) {
    AqApiService.instance.invalidateUserCache();
    final read = await AqApiService.instance.readUserDetails(email);
    if (read.failed) {
      lastDetail = read.error;
    } else if (legacyUserNamesBroker(read.user, broker)) {
      return BrokerPersistenceCheck._(
        BrokerPersistenceOutcome.verified,
        user: read.user,
      );
    } else if (read.user != null) {
      // Positively READ and it contradicts — the real failed-save signal.
      contradicted = true;
      lastUser = read.user;
      lastDetail =
          'canonical=${read.user!['primary_broker'] ?? read.user!['user_broker']} '
          'status=${read.user!['connect_broker_status']}';
    } else {
      lastDetail = 'no account record';
    }
    if (attempt + 1 < attempts) {
      await Future<void>.delayed(retryDelay);
    }
  }

  if (contradicted) {
    debugPrint(
      '[brokerPersistenceCheck] $broker CONTRADICTED by canonical record: $lastDetail',
    );
    return BrokerPersistenceCheck._(
      BrokerPersistenceOutcome.contradicted,
      user: lastUser,
      detail: lastDetail,
    );
  }
  debugPrint(
    '[brokerPersistenceCheck] could not read the account to verify $broker '
    '(fail open): $lastDetail',
  );
  return BrokerPersistenceCheck._(
    BrokerPersistenceOutcome.unreadable,
    detail: lastDetail,
  );
}
