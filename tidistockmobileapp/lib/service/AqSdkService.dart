library;

import 'dart:async';
import 'dart:convert';

import 'package:aq_mobile_sdk/aq_mobile_sdk.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

import 'AqApiService.dart';

/// Owns the single SDK client used by broker connection and guarded execution.
///
/// The advisor secret never ships in the app. The app authenticates to the
/// tenant mint service with the current Firebase ID token; the mint service
/// creates the short-lived, user-bound SDK session.
class AqSdkService {
  AqSdkService._();

  static final AqSdkService instance = AqSdkService._();

  AqSdkClient? _client;

  String _env(String key, [String fallback = '']) {
    try {
      return (dotenv.env[key] ?? fallback).trim();
    } catch (_) {
      // Widget tests can mount MyApp without running main()/dotenv.load().
      return fallback;
    }
  }

  String get _baseUrl => _env('AQ_BACKEND_URL');
  String get _mintUrl => _env('AQ_SDK_MINT_URL');
  String get _advisorSubdomain => _env('AQ_ADVISOR_SUBDOMAIN');
  String get _zerodhaApiKey =>
      _env('ZERODHA_API_KEY', _env('REACT_APP_ZERODHA_API_KEY'));
  String get _publisherRedirectBaseUrl =>
      _env('AQ_PUBLISHER_REDIRECT_BASE_URL', 'https://prod.alphaquark.in');

  bool get configured => _baseUrl.isNotEmpty && _mintUrl.isNotEmpty;

  AqSdkClient? get client {
    if (_client != null) return _client;
    if (!configured) {
      if (kDebugMode) {
        debugPrint(
          '[AqSdkService] disabled: AQ_BACKEND_URL or AQ_SDK_MINT_URL missing',
        );
      }
      return null;
    }

    // Kite's per-item basket results live only on its own page, inside the
    // SDK's WebView. Without this sink a leg Kite declines leaves no order
    // id, nothing in the order book, and no reason anywhere — which is how
    // the 2026-09-18 TAPARIA rejection ("higher than the current upper
    // circuit limit of 14.03") was lost. Registered once; fire-and-forget,
    // and never awaited by the execution path.
    kiteBasketEvidenceSink ??= _recordBasketEvidence;

    _client = AqSdkClient(
      baseUrl: _baseUrl,
      mintSession: _mintSession,
      zerodhaApiKey: _zerodhaApiKey,
      publisherRedirectBaseUrl: _publisherRedirectBaseUrl,
      publisherQuoteLookup: AqApiService.instance.fetchSafeZerodhaPublisherPrices,
    );
    return _client;
  }

  /// Ship one basket-evidence snapshot to the backend.
  ///
  /// Deliberately not awaited and never rethrown: this runs while the
  /// customer's orders are already at the broker, and losing the evidence
  /// must not surface as an execution error.
  void _recordBasketEvidence(KiteBasketEvidence evidence) {
    unawaited(
      AqApiService.instance
          .recordPublisherBasketEvidence(evidence: evidence.toJson())
          .catchError((Object error) {
        debugPrint('[AqSdk] basket evidence not recorded: $error');
      }),
    );
  }

  Future<SessionToken> _mintSession(String userRef) async {
    // A revoked/expired Firebase login ("credential is no longer valid") or a
    // dropped connection makes getIdToken throw. Mint without the token: the
    // server answers with a handled SdkRequestError, and the user re-signs in
    // through the normal app flow (Crashlytics 3.0.58/3.0.60, 2026-10-17).
    String? firebaseToken;
    try {
      firebaseToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    } on FirebaseAuthException catch (e) {
      debugPrint('[AqSdk] Firebase token unavailable (${e.code}); minting without it');
    }

    // The TidiStock session proves who the user is when Firebase cannot:
    // phone (OTP) logins never sign in to Firebase. AlphaQuark checks it with
    // the TidiStock backend (same check as app-session exchange).
    String? appSession;
    try {
      appSession = await const FlutterSecureStorage()
          .read(key: 'access_token')
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[AqSdk] app session unavailable; minting without it');
    }

    final response = await http
        .post(
          Uri.parse(_mintUrl),
          headers: {
            'Content-Type': 'application/json',
            if (_advisorSubdomain.isNotEmpty)
              'X-Advisor-Subdomain': _advisorSubdomain,
            if (firebaseToken != null && firebaseToken.isNotEmpty)
              'Authorization': 'Bearer $firebaseToken',
            if (appSession != null && appSession.isNotEmpty)
              'X-App-Session': appSession,
          },
          body: jsonEncode({
            'user_ref': userRef,
            // Include the complete broker + execution contract. The backend
            // scope is `portfolio:read`; the old `portfolios:read` spelling
            // was never granted (dropped 2026-10-01 with SDK d05d541).
            'scopes': const [
              'connections:read',
              'connections:write',
              'portfolio:read',
              'orders:read',
              'orders:write',
              'gtt:read',
              'gtt:write',
              'sell_auth:read',
              'sell_auth:write',
              'funds:read',
            ],
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SdkRequestError(
        'mint_failed',
        response.statusCode,
        'SDK session could not be created: ${response.body}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('SDK mint response is not an object');
    }
    return SessionToken.fromJson(decoded);
  }

  Future<bool> bindUser(String userRef) async {
    final sdkClient = client;
    if (sdkClient == null || userRef.trim().isEmpty) return false;
    await sdkClient.setUser(userRef.trim());
    return true;
  }

  Future<void> reset() async {
    final sdkClient = _client;
    _client = null;
    await sdkClient?.logout();
  }
}
