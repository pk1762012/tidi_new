// ============================================================================
// AuthTokenHttpClient — session-token migration Phase 1 (client side)
// ============================================================================
//
// Dart/Flutter port of the React Native `authTokenInterceptor.js`
// (markup_app/src/utils/authTokenInterceptor.js). Attaches
// `Authorization: Bearer <firebase-id-token>` to requests targeting our own
// AlphaQuark API bases so the backend's Phase 1 OBSERVE MODE telemetry
// (aq_backend_github middlewares/authObserve.js /
// ccxt-india common/auth_observe.py) can measure per-user-token coverage.
// Before this, the tidi Flutter app authenticated exclusively with the shared
// static `aq-encrypted-key` that every install carries, so tidi reported 0%
// per-user-token coverage and could never be moved to enforcement.
//
// This phase does NOT enforce anything server-side — attaching the header is
// purely additive telemetry.
//
// PRIME DIRECTIVE: totally fail-open. No signed-in user, no token, a
// getIdToken() failure, Firebase not initialised — any of these must leave
// the request completely unchanged, never throw, never delay the request
// waiting on a token network round-trip.
//
// Design
// ------
//   * This app has NO Dio and NO shared `http.Client` instance — every call
//     site (~140 of them, mostly in service/AqApiService.dart and
//     service/ApiService.dart) uses the top-level `http.get/post/put/...`
//     convenience functions directly. package:http routes BOTH those
//     convenience functions and the bare `Client()` constructor through
//     `Zone.current[#_clientToken]`, so installing this wrapper via
//     `runWithClient()` at bootstrap covers every one of them without
//     touching a single call site.
//   * `send()` NEVER awaits a token fetch. It reads a static cached token
//     string and attaches it immediately, then kicks off a fire-and-forget
//     background refresh that only updates the cache for SUBSEQUENT
//     requests. Zero added latency on the request path.
//   * `getIdToken()` is called at most once every 5 minutes
//     (`_refreshInterval`). Firebase's own getIdToken() already caches
//     internally and only hits the network near expiry, but we additionally
//     rate-limit our OWN calls into it to guarantee no per-request await.
//   * Only attaches to requests whose URL starts with `AQ_BACKEND_URL`
//     (Node) or `AQ_CCXT_URL` (ccxt-india) — our own backends, and the only
//     two that run the auth-observe middleware. Deliberately NOT attached to
//     `API_URL` / `MARKET_DATA_URL` (the separate growscan.in TidiStock
//     services), Firebase internals, broker OAuth endpoints, image/CDN
//     fetches, or anything else third-party.
//   * NEVER overwrites an existing Authorization header — some call sites
//     set their own.
//
// Zone caveat: Flutter does not formally guarantee which Zone a callback runs
// in. In practice the zone established around `WidgetsFlutterBinding
// .ensureInitialized()` + `runApp()` propagates through the framework, so all
// widget- and service-originated requests are covered. Work that runs in a
// separate isolate (e.g. the FCM background message handler) falls outside
// the zone and simply gets the unmodified default client — fail-open by
// construction.
// ============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

import 'AppSessionTokenService.dart';

/// Refresh our cached Firebase ID token at most this often.
const Duration _refreshInterval = Duration(minutes: 5);

String? _cachedToken;
DateTime? _cachedAt;
bool _refreshInFlight = false;

/// Returns the base URLs we attach the token to, or an empty list if dotenv
/// isn't loaded / the keys are absent. Never throws.
List<String> _trackedBases() {
  try {
    final bases = <String>[];
    for (final key in const ['AQ_BACKEND_URL', 'AQ_CCXT_URL']) {
      final value = dotenv.env[key];
      if (value != null && value.isNotEmpty) bases.add(value);
    }
    return bases;
  } catch (_) {
    // dotenv not initialised — fail-open, attach to nothing.
    return const [];
  }
}

bool _isTrackedApiUrl(Uri url) {
  try {
    final asString = url.toString();
    for (final base in _trackedBases()) {
      if (asString.startsWith(base)) return true;
    }
  } catch (_) {
    // fall through
  }
  return false;
}

bool _hasExistingAuthHeader(http.BaseRequest request) {
  try {
    // http.BaseRequest.headers is a case-insensitive map, so a single
    // lookup covers `Authorization` and `authorization`.
    return request.headers.containsKey('Authorization');
  } catch (_) {
    return false;
  }
}

/// Forget the cached token at once (after a Firebase sign-out), so the next
/// request goes without one instead of waiting for the 5-minute refresh.
void clearCachedAuthToken() {
  _cachedToken = null;
  _cachedAt = null;
}

/// Fire-and-forget background refresh. Never awaited by [send] — it updates
/// the cache for the NEXT request and never delays the current one.
void _maybeRefreshInBackground() {
  try {
    if (_refreshInFlight) return;
    final cachedAt = _cachedAt;
    if (_cachedToken != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _refreshInterval) {
      return;
    }

    _refreshInFlight = true;
    unawaited(() async {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          // No signed-in user — drop the cache so we stop attaching a stale
          // token. Not an error.
          _cachedToken = null;
          _cachedAt = DateTime.now();
          return;
        }
        final token = await user.getIdToken();
        if (token != null && token.isNotEmpty) {
          _cachedToken = token;
          _cachedAt = DateTime.now();
        }
      } catch (_) {
        // Fail-open: keep whatever was cached before (possibly stale or
        // null). Never rethrow — this runs detached from any request.
      } finally {
        _refreshInFlight = false;
      }
    }());
  } catch (_) {
    _refreshInFlight = false;
  }
}


// ============================================================================
// 403 MF_CUSTOMER_IDENTITY_MISMATCH recovery (2026-09-18)
// ============================================================================
//
// Phase 1 above is no longer "purely additive telemetry": once the token is
// attached, the Node backend's `verifyCustomerIdentity` takes its STRICT
// branch and binds the customer to the email the token proves, rejecting the
// email in the URL as a mere echo. For an account whose app-level identity
// differs from its Firebase identity, every protected call then returns 403.
//
// On 2026-09-18 that was 813 of 818 rejections fleet-wide — this app — and it
// had no way out: the request simply failed and any retry re-issued it
// byte-identically. A live example, from the backend's own log:
//
//   path=.../subscribed-strategies/phone_919902693696@tidi.noemail.alphaquark.in
//   verified=nageshstrades@gmail.com
//
// i.e. the customer signed in with Google while the app still asks for the
// phone-login synthetic address their account was created under.
//
// What this does: replay the rejected request ONCE with a force-refreshed
// token. That fixes the genuinely recoverable case — a cached token predating
// an identity change. If the mismatch survives the replay the two identities
// really do differ and no retry can help, so announce once and stop.
//
// Replaying is safe: this 403 comes from middleware that runs BEFORE the route
// handler, so the rejected request executed nothing. We still only replay when
// the body carries our exact code, which is what proves it came from there.
const String kCustomerIdentityMismatchCode = 'MF_CUSTOMER_IDENTITY_MISMATCH';

final StreamController<void> _identityMismatchController =
    StreamController<void>.broadcast();

/// Emits when a force-refreshed token still could not satisfy the identity
/// boundary — i.e. this install is signed in as a different account than the
/// one it is asking about. Fires at most once per app run.
Stream<void> get onCustomerIdentityMismatch =>
    _identityMismatchController.stream;

bool _identityMismatchAnnounced = false;

/// Test seam.
void resetIdentityMismatchAnnouncement() =>
    _identityMismatchAnnounced = false;

void _announceIdentityMismatch() {
  if (_identityMismatchAnnounced) return;
  _identityMismatchAnnounced = true;
  try {
    _identityMismatchController.add(null);
  } catch (_) {
    // A listener throwing must never surface as a failed request.
  }
}

/// Only the Node backend enforces the customer-identity boundary. A 403 from
/// ccxt-india means something else entirely and must never be replayed.
bool _isCustomerApiUrl(Uri url) {
  try {
    final base = dotenv.env['AQ_BACKEND_URL'];
    if (base == null || base.isEmpty) return false;
    return url.toString().startsWith(base);
  } catch (_) {
    return false;
  }
}

/// The request path above is deliberately fail-open and never awaits a token.
/// This is the one place we DO await one: the request has already failed, so
/// there is no latency left to protect, and a force-refreshed token is the
/// only thing that can change the outcome.
Future<String?> _forceRefreshToken() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final token = await user.getIdToken(true);
    if (token != null && token.isNotEmpty) {
      _cachedToken = token;
      _cachedAt = DateTime.now();
      return token;
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Rebuild a consumed [http.StreamedResponse] so the caller still sees a
/// normal, readable response.
http.StreamedResponse _rebuild(http.StreamedResponse r, List<int> bytes) =>
    http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      r.statusCode,
      contentLength: bytes.length,
      request: r.request,
      headers: r.headers,
      isRedirect: r.isRedirect,
      persistentConnection: r.persistentConnection,
      reasonPhrase: r.reasonPhrase,
    );

/// A finalized [http.BaseRequest] cannot be sent twice. Only a plain
/// [http.Request] can be safely rebuilt: a streamed or multipart body may
/// already be drained, and replaying one could truncate or duplicate an
/// upload. Anything else returns null and is simply not replayed.
http.Request? _cloneRequest(http.BaseRequest request) {
  if (request is! http.Request) return null;
  try {
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection
      ..bodyBytes = request.bodyBytes;
    return copy;
  } catch (_) {
    return null;
  }
}

/// A transparent [http.BaseClient] wrapper that adds the observe-mode
/// `Authorization` header. Delegates everything else, unchanged, to [_inner].
class AuthTokenHttpClient extends http.BaseClient {
  AuthTokenHttpClient(this._inner, {AppSessionTokenService? appSession})
      : _appSession = appSession ?? AppSessionTokenService.instance;

  final http.Client _inner;
  final AppSessionTokenService _appSession;

  /// Signed-in requests to Node/ccxt carry the server-issued app token instead
  /// of the app's own static `aq-encrypted-key` (AppSessionTokenService.dart).
  /// An [AppSessionRequiredException] is deliberately NOT swallowed: sending
  /// the static token there would only be refused, and silently.
  Future<void> _upgradeAqKey(http.BaseRequest request) async {
    String? issued;
    try {
      issued = await _appSession.upgradeTokenFor(
        request.method,
        request.url,
        request.headers['aq-encrypted-key'],
      );
    } on AppSessionRequiredException {
      rethrow;
    } catch (_) {
      return;
    }
    if (issued != null) request.headers['aq-encrypted-key'] = issued;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await _upgradeAqKey(request);

    try {
      if (_isTrackedApiUrl(request.url) && !_hasExistingAuthHeader(request)) {
        // Kick off a background refresh if the cache is stale/empty. Never
        // awaited here — this call returns immediately.
        _maybeRefreshInBackground();

        final token = _cachedToken;
        if (token != null && token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }
      }
    } catch (_) {
      // Total fail-open — never let this wrapper break a request.
    }

    final response = await _inner.send(request);

    // Fast path: anything that is not a 403 from our own Node backend is
    // returned untouched, with its stream unread.
    if (response.statusCode != 403 || !_isCustomerApiUrl(request.url)) {
      return response;
    }

    // A streamed body can only be read once. `bytes` is declared out here so
    // that if anything below throws AFTER the drain, the caller still gets a
    // readable response instead of a consumed stream.
    List<int>? bytes;
    try {
      bytes = await response.stream.toBytes();
      final body = utf8.decode(bytes, allowMalformed: true);
      if (!body.contains(kCustomerIdentityMismatchCode)) {
        return _rebuild(response, bytes);
      }

      final retry = _cloneRequest(request);
      if (retry == null) {
        _announceIdentityMismatch();
        return _rebuild(response, bytes);
      }

      final token = await _forceRefreshToken();
      if (token == null) {
        _announceIdentityMismatch();
        return _rebuild(response, bytes);
      }
      retry.headers['Authorization'] = 'Bearer $token';

      // Sent through _inner, not through this wrapper, so a replay can never
      // recurse into another replay.
      final replayed = await _inner.send(retry);
      if (replayed.statusCode == 403) {
        final replayBytes = await replayed.stream.toBytes();
        if (utf8
            .decode(replayBytes, allowMalformed: true)
            .contains(kCustomerIdentityMismatchCode)) {
          _announceIdentityMismatch();
        }
        return _rebuild(replayed, replayBytes);
      }
      return replayed;
    } catch (_) {
      // Recovery is best-effort. If anything here fails the caller must still
      // get a usable response rather than an exception from the wrapper.
      final drained = bytes;
      return drained == null ? response : _rebuild(response, drained);
    }
  }

  @override
  void close() => _inner.close();
}

/// Runs [body] in a Zone where every `package:http` convenience call
/// (`http.get`, `http.post`, …) and every bare `http.Client()` is transparently
/// wrapped by [AuthTokenHttpClient].
///
/// A fresh wrapper (and fresh inner client) is built per request because the
/// `package:http` convenience functions close the client after each call. The
/// factory is bound to the OUTER zone, so `http.Client()` inside it resolves
/// to the real platform default rather than recursing into this wrapper.
///
/// Call this once at app bootstrap, wrapping BOTH
/// `WidgetsFlutterBinding.ensureInitialized()` and `runApp()` so the binding
/// and the widget tree share one zone.
R runWithAuthTokenClient<R>(R Function() body) =>
    http.runWithClient(body, () => AuthTokenHttpClient(http.Client()));
