// ============================================================================
// AppSessionTokenService — server-issued per-user `aq-encrypted-key`
// ============================================================================
//
// Dart port of Alphab2bapp src/utils/appSessionToken.js, adapted to how this
// app signs in. Contract: aq_backend_github docs/APP_SESSION_TOKENS.md §2.9.
//
// Why: the app used to sign every AlphaQuark request with the full-access
// static key pair bundled in .env.production, which anyone can extract from
// the binary. A build now carries only the route-limited PUBLIC pair
// (AQ_KEYS_PUBLIC=true); a signed-in request instead carries a 15-minute
// token the server issues for this customer.
//
// How the token is obtained: this app's sign-in (phone OTP, Google, Apple) is
// handled by the TidiStock backend, which stores an `access_token` in secure
// storage. Nearly half of tidi accounts have no Firebase session, so we use
// POST {AQ_BACKEND_URL}api/app-session/exchange with that access_token; Node
// checks it with TidiStock and issues the token. No secret is in the app.
//
// The swap itself happens in AuthTokenHttpClient.send(): a request to our
// Node/ccxt bases whose `aq-encrypted-key` is the app's own static token gets
// the issued token instead. Signed out, requests are left alone (the public
// pair opens the pre-login routes only).
//
// Failure rules (same as AlphaB2B):
//   * Never send the static token on a signed-in request to a route the
//     public pair cannot open: throw AppSessionRequiredException instead, so
//     the failure is visible and never looks like a server 401.
//   * Except when the server answered 404/503 for the exchange (feature off
//     there) or the build still carries a non-public pair — then the request
//     goes out unchanged, exactly as before this change.
//   * Kill switch: AQ_APP_SESSION_TOKENS=false in the env.
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'publicPreloginRoutes.dart';

const String kAppSessionExchangePath = 'api/app-session/exchange';
const String kAppSessionRequiredCode = 'APP_SESSION_REQUIRED';
const String kAppSessionRequiredMessage =
    'We could not verify your session. Check your connection and try again.';

/// A signed-in request had no issued token and is not on the public list.
/// Extends ClientException so existing network-error handling (and the
/// non-fatal Crashlytics path in main.dart) treats it like a failed request.
class AppSessionRequiredException extends http.ClientException {
  AppSessionRequiredException(String requestMethod, Uri url)
      : method = requestMethod.toUpperCase(),
        super(kAppSessionRequiredMessage, url);

  final String code = kAppSessionRequiredCode;
  final String method;
}

class AppSessionTokenService {
  AppSessionTokenService({
    Future<String?> Function()? readSession,
    Future<http.Response> Function(Uri url, Map<String, String> headers)? post,
    DateTime Function()? now,
    Map<String, String> Function()? env,
  })  : _readSession = readSession ?? _readAccessToken,
        _post = post ?? _defaultPost,
        _now = now ?? DateTime.now,
        _env = env ?? _dotenv;

  static final AppSessionTokenService instance = AppSessionTokenService();

  static const Duration minUsable = Duration(seconds: 120);
  static const Duration refreshAhead = Duration(seconds: 180);
  static const Duration disabledBackoff = Duration(minutes: 30);
  static const Duration baseBackoff = Duration(seconds: 15);
  static const Duration maxBackoff = Duration(minutes: 10);
  static const Duration ensureTimeout = Duration(seconds: 8);
  static const Duration forcedRetryMinGap = Duration(seconds: 15);
  static const Duration sessionCacheTtl = Duration(seconds: 15);
  static const Duration _fetchTimeout = Duration(seconds: 15);

  final Future<String?> Function() _readSession;
  final Future<http.Response> Function(Uri, Map<String, String>) _post;
  final DateTime Function() _now;
  final Map<String, String> Function() _env;

  // Issued token, bound to the session and tenant it was minted for.
  String? _token;
  String? _tokenSession;
  String? _tokenTenant;
  DateTime? _receivedAt;
  Duration _lifetime = Duration.zero;
  final List<String> _issued = [];

  Future<String?>? _inflight;
  DateTime _nextAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _disabledUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastForcedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _failures = 0;

  // Secure-storage read cache, so a burst of requests does not decrypt the
  // session from the keystore once per request.
  String? _session;
  DateTime? _sessionReadAt;

  // ---------------------------------------------------------------- config

  static Map<String, String> _dotenv() {
    try {
      return dotenv.env;
    } catch (_) {
      return const {};
    }
  }

  String _envValue(String key) => (_env()[key] ?? '').trim();

  bool get enabled => _envValue('AQ_APP_SESSION_TOKENS').toLowerCase() != 'false';

  /// The bundled pair is the route-limited public pre-login pair.
  bool get embeddedKeyIsPublic =>
      _envValue('AQ_KEYS_PUBLIC').toLowerCase() == 'true';

  String get _tenant => _envValue('AQ_ADVISOR_SUBDOMAIN');
  String get _nodeBase => _envValue('AQ_BACKEND_URL');
  String get _ccxtBase => _envValue('AQ_CCXT_URL');

  bool get serverDisabled => _now().isBefore(_disabledUntil);

  bool isAppSessionUrl(Uri url) {
    final s = url.toString();
    final n = _nodeBase, c = _ccxtBase;
    if (n.isNotEmpty && s.startsWith(n)) {
      // The exchange call itself is never upgraded.
      return !s.startsWith('$n$kAppSessionExchangePath');
    }
    return c.isNotEmpty && s.startsWith(c);
  }

  bool isPublicRoute(String method, Uri url) => isPublicPreloginRoute(
        method,
        url.toString(),
        nodeBase: _nodeBase,
        ccxtBase: _ccxtBase,
      );

  bool isIssuedToken(String? value) => value != null && _issued.contains(value);

  /// Is [value] a token this app signed itself with its bundled key?
  bool isOwnStaticToken(String? value) {
    final apiKey = _envValue('AQ_API_KEY');
    if (value == null || value.isEmpty || apiKey.isEmpty) return false;
    if (isIssuedToken(value)) return false;
    try {
      final parts = value.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return payload is Map && payload['apiKey'] == apiKey;
    } catch (_) {
      return false;
    }
  }

  // --------------------------------------------------------------- session

  static Future<String?> _readAccessToken() async {
    try {
      return await const FlutterSecureStorage().read(key: 'access_token');
    } catch (_) {
      return null;
    }
  }

  Future<String?> currentSession() async {
    final readAt = _sessionReadAt;
    if (readAt != null && _now().difference(readAt) < sessionCacheTtl) {
      return _session;
    }
    String? s;
    try {
      s = await _readSession();
    } catch (_) {
      s = null;
    }
    _session = (s != null && s.isNotEmpty) ? s : null;
    _sessionReadAt = _now();
    return _session;
  }

  /// Drop everything (sign-out, account switch, tests).
  void clear() {
    _token = null;
    _tokenSession = null;
    _tokenTenant = null;
    _receivedAt = null;
    _session = null;
    _sessionReadAt = null;
  }

  // ----------------------------------------------------------------- fetch

  static Future<http.Response> _defaultPost(
    Uri url,
    Map<String, String> headers,
  ) =>
      http.post(url, headers: headers, body: '{}');

  void _backoff({bool disabled = false}) {
    if (disabled) {
      _nextAttemptAt = _now().add(disabledBackoff);
      _disabledUntil = _nextAttemptAt;
      return;
    }
    _failures += 1;
    final ms = math.min(
      maxBackoff.inMilliseconds,
      baseBackoff.inMilliseconds * math.pow(2, math.max(0, _failures - 1)).toInt(),
    );
    _nextAttemptAt = _now().add(Duration(milliseconds: ms));
  }

  Future<String?> _fetch(String session) async {
    final base = _nodeBase;
    final tenant = _tenant;
    if (base.isEmpty || tenant.isEmpty) return null;
    http.Response res;
    try {
      res = await _post(Uri.parse('$base$kAppSessionExchangePath'), {
        'Authorization': 'Bearer $session',
        'Content-Type': 'application/json',
        'X-Advisor-Subdomain': tenant,
      }).timeout(_fetchTimeout);
    } catch (_) {
      _backoff();
      return null;
    }
    if (res.statusCode == 404 || res.statusCode == 503) {
      _backoff(disabled: true);
      return null;
    }
    if (res.statusCode != 200) {
      _backoff();
      return null;
    }
    String? token;
    num? expiresIn;
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['success'] == true && body['token'] is String) {
        token = body['token'] as String;
        expiresIn = body['expiresIn'] is num ? body['expiresIn'] as num : null;
      }
    } catch (_) {}
    if (token == null ||
        expiresIn == null ||
        expiresIn * 1000 <= minUsable.inMilliseconds) {
      _backoff();
      return null;
    }
    // Signed out or switched account while we were waiting: discard.
    _sessionReadAt = null;
    if (await currentSession() != session || _tenant != tenant) return null;

    _failures = 0;
    _nextAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);
    _disabledUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _token = token;
    _tokenSession = session;
    _tokenTenant = tenant;
    _receivedAt = _now();
    _lifetime = Duration(milliseconds: (expiresIn * 1000).toInt());
    _issued.remove(token);
    _issued.insert(0, token);
    if (_issued.length > 8) _issued.removeRange(8, _issued.length);
    return token;
  }

  Future<String?> refresh({bool force = false}) {
    if (!enabled) return Future.value(null);
    final pending = _inflight;
    if (pending != null) return pending;
    if (!force && _now().isBefore(_nextAttemptAt)) return Future.value(null);
    late final Future<String?> p;
    p = () async {
      try {
        final session = await currentSession();
        if (session == null) return null;
        return await _fetch(session);
      } catch (_) {
        _backoff();
        return null;
      } finally {
        if (identical(_inflight, p)) _inflight = null;
      }
    }();
    _inflight = p;
    return p;
  }

  /// The cached issued token if it is still usable for the current session,
  /// or null (kicking off a refresh when one is due).
  Future<String?> issuedToken() async {
    if (!enabled) return null;
    final session = await currentSession();
    if (session == null) {
      if (_token != null) clear();
      return null;
    }
    final token = _token, at = _receivedAt;
    if (token == null || at == null || _tokenSession != session || _tokenTenant != _tenant) {
      unawaited(refresh());
      return null;
    }
    final now = _now();
    if (now.isBefore(at)) {
      _token = null;
      unawaited(refresh());
      return null;
    }
    final left = at.add(_lifetime).difference(now);
    if (left <= refreshAhead) unawaited(refresh());
    return left > minUsable ? token : null;
  }

  Future<String?> ensureIssuedToken({bool retry = false}) async {
    try {
      final ready = await issuedToken();
      if (ready != null) return ready;
      if (!enabled || await currentSession() == null) return null;
      await _waitFor(_inflight ?? refresh());
      final got = await issuedToken();
      if (got != null || !retry) return got;
      final pending = _inflight;
      if (pending != null) {
        await _waitFor(pending);
        return issuedToken();
      }
      if (serverDisabled) return null;
      if (_now().difference(_lastForcedAt) < forcedRetryMinGap) return null;
      _lastForcedAt = _now();
      await _waitFor(refresh(force: true));
      return issuedToken();
    } catch (_) {
      return null;
    }
  }

  Future<void> _waitFor(Future<String?> pending) async {
    try {
      await pending.timeout(ensureTimeout);
    } catch (_) {}
  }

  /// For a request about to leave with [currentKey] as `aq-encrypted-key`:
  /// the issued token to send instead, or null to send it unchanged.
  /// Throws [AppSessionRequiredException] rather than let a signed-in request
  /// leave with the static token on a route the public pair cannot open.
  Future<String?> upgradeTokenFor(
    String method,
    Uri url,
    String? currentKey,
  ) async {
    if (!enabled || !isAppSessionUrl(url) || !isOwnStaticToken(currentKey)) {
      return null;
    }
    if (await currentSession() == null) return null;
    final issued = await ensureIssuedToken(retry: true);
    if (issued != null) return issued;
    if (isPublicRoute(method, url)) return null;
    if (serverDisabled) return null;
    if (!embeddedKeyIsPublic) return null;
    throw AppSessionRequiredException(method, url);
  }
}
