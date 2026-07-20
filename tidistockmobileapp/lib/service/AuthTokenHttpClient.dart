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

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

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

/// A transparent [http.BaseClient] wrapper that adds the observe-mode
/// `Authorization` header. Delegates everything else, unchanged, to [_inner].
class AuthTokenHttpClient extends http.BaseClient {
  AuthTokenHttpClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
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
    return _inner.send(request);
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
