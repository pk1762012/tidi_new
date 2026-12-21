import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:aq_mobile_sdk/aq_mobile_sdk.dart' show PublisherQuote;
import 'package:http/http.dart' as http;

import '../components/home/portfolio/fund_pending_gap.dart';
import '../models/broker_connection.dart';
import '../utils/broker_payload_fields.dart';
import 'AdvisorConfigService.dart';
import 'AqCryptoService.dart';
import 'BrokerCryptoService.dart';
import 'CacheService.dart';
import 'UserIdentityService.dart';

/// Result of [AqApiService.readUserDetails].
///
/// [failed] is true only when the read itself could not complete (network,
/// timeout, 5xx, bad body). A successful read with no record is
/// `failed == false && user == null`.
class UserDetailsRead {
  final Map<String, dynamic>? user;
  final bool failed;
  final String? error;

  const UserDetailsRead.ok(this.user) : failed = false, error = null;

  const UserDetailsRead.failed(this.error) : user = null, failed = true;
}

/// Outcome of [AqApiService.disconnectBroker]. `ok` reflects the
/// authoritative removal only; `partial` means some follow-up succeeded while
/// the authoritative call did not, so the account may be in a mixed state.
class BrokerDisconnectResult {
  const BrokerDisconnectResult({
    required this.ok,
    this.partial = false,
    this.statusCode,
  });

  final bool ok;
  final bool partial;
  final int? statusCode;
}

class AqApiService {
  AqApiService._();
  static final AqApiService instance = AqApiService._();

  final String baseUrl = dotenv.env['AQ_BACKEND_URL'] ?? '';
  final String ccxtUrl = dotenv.env['AQ_CCXT_URL'] ?? '';
  final String advisorSubdomain = dotenv.env['AQ_ADVISOR_SUBDOMAIN'] ?? '';
  final String advisorName = dotenv.env['AQ_ADVISOR_NAME'] ?? '';
  final String _apiKey = dotenv.env['AQ_API_KEY'] ?? '';
  final String _apiSecret = dotenv.env['AQ_API_SECRET'] ?? '';

  /// Cached user email — set from outside (e.g., splash screen) for WS subscribe_me.
  String userEmail = '';

  /// Configurable broker redirect URL matching RGX REACT_APP_BROKER_CONNECT_REDIRECT_URL.
  /// Derived from advisor subdomain (e.g., "https://prod.alphaquark.in/stock-recommendation").
  String get brokerRedirectUrl =>
      'https://$advisorSubdomain.alphaquark.in/stock-recommendation';

  /// Generates request headers matching prod-alphaquark's pattern:
  ///   Content-Type: application/json
  ///   X-Advisor-Subdomain: <subdomain>
  ///   aq-encrypted-key: <JWT signed with HMAC-SHA256>
  Map<String, String> _headers() {
    final encryptedKey = AqCryptoService.instance.encryptApiKey(
      _apiKey,
      _apiSecret,
    );
    return {
      'Content-Type': 'application/json',
      'X-Advisor-Subdomain': advisorSubdomain,
      'aq-encrypted-key': encryptedKey,
    };
  }

  // ---------------------------------------------------------------------------
  // Model Portfolio APIs
  // ---------------------------------------------------------------------------

  /// Fetch all model portfolios via the Plans API (same as web frontend)
  Future<http.Response> getPortfolios({required String email}) async {
    final safeEmail = email.isNotEmpty ? email : 'guest';
    final uri = Uri.parse(
      '${baseUrl}api/admin/plan/$advisorName/model%20portfolio/${Uri.encodeComponent(safeEmail)}',
    );
    return CacheService.instance.cachedGet(
      key: 'aq/admin/plan/portfolios',
      fetcher: () => http.get(uri, headers: _headers()),
    );
  }

  /// Cached portfolios via Plans API with stale-while-revalidate
  Future<void> getCachedPortfolios({
    required String email,
    required void Function(dynamic data, {required bool fromCache}) onData,
  }) {
    final safeEmail = email.isNotEmpty ? email : 'guest';
    final uri = Uri.parse(
      '${baseUrl}api/admin/plan/$advisorName/model%20portfolio/${Uri.encodeComponent(safeEmail)}',
    );
    final hdrs = _headers();
    debugPrint('[AqApiService] getCachedPortfolios url=$uri');
    debugPrint(
      '[AqApiService] headers: subdomain=${hdrs['X-Advisor-Subdomain']}, key=${hdrs['aq-encrypted-key']?.substring(0, 20.clamp(0, hdrs['aq-encrypted-key']?.length ?? 0))}...',
    );
    return CacheService.instance.fetchWithCache(
      key: 'aq/admin/plan/portfolios',
      fetcher: () => http.get(uri, headers: hdrs),
      onData: onData,
    );
  }

  /// Quick health check — GET portfolios with 'guest', 5s timeout.
  /// Returns HTTP status code, or -1 on timeout/error.
  Future<int> healthCheck() async {
    try {
      final uri = Uri.parse(
        '${baseUrl}api/admin/plan/$advisorName/model%20portfolio/guest',
      );
      final response = await http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 5));
      debugPrint('[AqApiService] healthCheck status=${response.statusCode}');
      return response.statusCode;
    } catch (e) {
      debugPrint('[AqApiService] healthCheck error: $e');
      return -1;
    }
  }

  /// Dedicated egress-IP status for broker developer-portal whitelisting.
  Future<http.Response> egressMe({required String email}) {
    final uri = Uri.parse(
      '${ccxtUrl}egress/me',
    ).replace(queryParameters: {if (email.isNotEmpty) 'email': email});
    return http
        .get(uri, headers: _headers())
        .timeout(const Duration(seconds: 10));
  }

  /// Claims a per-customer static IP for one broker.
  Future<http.Response> egressClaim({
    required String brokerKey,
    required String email,
  }) {
    return http
        .post(
          Uri.parse('${ccxtUrl}egress/claim'),
          headers: _headers(),
          body: jsonEncode({
            'broker': brokerKey,
            if (email.isNotEmpty) 'email': email,
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// The customer added their second whitelisted IP (OVH) for [brokerKey] in
  /// the broker portal. The server marks it `requested` and confirms it on
  /// the next order (ccxt-india docs/EGRESS_OVH_PRIMARY_DESIGN.md).
  Future<http.Response> egressOvhAdded({
    required String brokerKey,
    required String email,
  }) {
    return http
        .post(
          Uri.parse('${ccxtUrl}egress/ovh/added'),
          headers: _headers(),
          body: jsonEncode({
            'broker': brokerKey,
            if (email.isNotEmpty) 'email': email,
          }),
        )
        .timeout(const Duration(seconds: 10));
  }

  /// Fetch strategy details for a specific model portfolio
  Future<http.Response> getStrategyDetails(String modelName) async {
    final encoded = Uri.encodeComponent(modelName);
    return CacheService.instance.cachedGet(
      key: 'aq/model-portfolio/strategy:$modelName',
      fetcher: () => http.get(
        Uri.parse('${baseUrl}api/model-portfolio/portfolios/strategy/$encoded'),
        headers: _headers(),
      ),
    );
  }

  /// Cached strategy details
  Future<void> getCachedStrategyDetails({
    required String modelName,
    required void Function(dynamic data, {required bool fromCache}) onData,
  }) {
    final encoded = Uri.encodeComponent(modelName);
    return CacheService.instance.fetchWithCache(
      key: 'aq/model-portfolio/strategy:$modelName',
      fetcher: () => http.get(
        Uri.parse('${baseUrl}api/model-portfolio/portfolios/strategy/$encoded'),
        headers: _headers(),
      ),
      onData: onData,
    );
  }

  /// Get all strategies the user has subscribed to
  Future<http.Response> getSubscribedStrategies(String email) async {
    final encoded = Uri.encodeComponent(email);
    return CacheService.instance.cachedGet(
      key: 'aq/model-portfolio/subscribed:$email',
      fetcher: () => http.get(
        Uri.parse(
          '${baseUrl}api/model-portfolio/subscribed-strategies/$encoded',
        ),
        headers: _headers(),
      ),
    );
  }

  /// Cached subscribed strategies
  Future<void> getCachedSubscribedStrategies({
    required String email,
    required void Function(dynamic data, {required bool fromCache}) onData,
  }) {
    final encoded = Uri.encodeComponent(email);
    return CacheService.instance.fetchWithCache(
      key: 'aq/model-portfolio/subscribed:$email',
      fetcher: () => http.get(
        Uri.parse(
          '${baseUrl}api/model-portfolio/subscribed-strategies/$encoded',
        ),
        headers: _headers(),
      ),
      onData: onData,
    );
  }

  /// Subscribe or unsubscribe from a strategy
  Future<http.Response> subscribeStrategy({
    required String strategyId,
    required String email,
    required String action, // 'subscribe' or 'unsubscribe'
  }) async {
    return http.put(
      Uri.parse('${baseUrl}api/model-portfolio/subscribe-strategy/$strategyId'),
      headers: _headers(),
      body: jsonEncode({'email': email, 'action': action}),
    );
  }

  // ---------------------------------------------------------------------------
  // CCXT Rebalance APIs
  // ---------------------------------------------------------------------------

  /// Server-side rebalance calculation (same as rgx_app POST /rebalance/calculate).
  /// Returns { buy: [{symbol, quantity, exchange, price}], sell: [...] }.
  /// Passes broker credentials so CCXT can fetch live holdings from broker.
  ///
  /// Uses [buildBrokerPayloadFields] (matching web's rebalanceHelpers.js)
  /// to map broker-specific credential field names.
  Future<http.Response> rebalanceCalculate({
    required String userEmail,
    required String modelName,
    required String advisor,
    required String modelId,
    String userBroker = 'DummyBroker',
    String userFund = '0',
    int flag = 0,
    BrokerConnection? brokerCredentials,
    bool continueWithAvailableFunds = false,
    bool attemptWithInsufficientFunds = false,
    bool forceRefresh = false,
  }) async {
    final body = <String, dynamic>{
      'userEmail': userEmail,
      'userBroker': userBroker,
      'modelName': modelName,
      'advisor': advisor,
      'model_id': modelId,
      'userFund': userFund,
      'flag': flag,
      if (continueWithAvailableFunds) 'continueWithAvailableFunds': true,
      if (attemptWithInsufficientFunds) 'attemptWithInsufficientFunds': true,
      if (forceRefresh) 'forceRefresh': true,
    };

    // Pass broker-specific credentials using the same mapping as
    // web's buildBrokerPayloadFields() in rebalanceHelpers.js.
    if (brokerCredentials != null) {
      body.addAll(
        buildBrokerPayloadFields(
          broker: userBroker,
          credentials: brokerCredentials,
        ),
      );
    }

    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/calculate'),
          headers: _headers(),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
  }

  /// POST /rebalance/investment-preview — the customer's current investment
  /// base for a model (the same preview Modify Investment reads). Response
  /// `{ status: 0, baseInvestmentAmount, ... }`.
  Future<http.Response> getInvestmentPreview({
    required String userEmail,
    required String modelName,
    required String advisor,
    String userBroker = 'DummyBroker',
    String? modelId,
  }) {
    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/investment-preview'),
          headers: _headers(),
          body: jsonEncode({
            'userEmail': userEmail,
            'userBroker': userBroker,
            'modelName': modelName,
            'advisor': advisor,
            'model_id': modelId ?? '',
          }),
        )
        .timeout(const Duration(seconds: 20));
  }

  /// Record a `fund_pending` capital instruction (Phase 2, 2026-09-20): the
  /// customer agreed to add exactly the recorded allocation gap of the
  /// FUNDING_PENDING Repair legs. Refreshing Repair mints those same frozen
  /// legs linked to the new funding authority; a later Calculate is only a
  /// buy-only fallback for a still-unresolved gap. Ordinary Top up / Full
  /// amount are untouched — this row never routes to a full reallocation.
  ///
  /// Reads `/rebalance/investment-preview` for the base, builds the row with
  /// [fundPendingEntry], and writes it through `/rebalance/insert-user-doc`.
  /// Throws with a customer-readable message on any refusal; never writes a
  /// guessed base. Mirrors Alphab2bapp
  /// `ModelPortfolioService.recordFundPendingInstruction`.
  Future<Map<String, dynamic>> recordFundPendingInstruction({
    required String userEmail,
    required String modelName,
    required String advisor,
    required double gapAmount,
    String userBroker = 'DummyBroker',
    String? modelId,
  }) async {
    final previewResp = await getInvestmentPreview(
      userEmail: userEmail,
      modelName: modelName,
      advisor: advisor,
      userBroker: userBroker,
      modelId: modelId,
    );
    final preview = previewResp.statusCode == 200 && previewResp.body.isNotEmpty
        ? jsonDecode(previewResp.body)
        : null;
    final entry = fundPendingEntry(
      preview: preview is Map ? Map<String, dynamic>.from(preview) : null,
      gapAmount: gapAmount,
      dateTime: DateTime.now().toUtc().toIso8601String(),
    );
    final resp = await insertUserDoc(
      email: userEmail,
      model: modelName,
      advisor: advisor,
      broker: userBroker,
      modelId: modelId,
      subscriptionAmountRaw: [entry],
    );
    final data = resp.body.isNotEmpty ? jsonDecode(resp.body) : null;
    final status = data is Map ? data['status'] : null;
    if (resp.statusCode >= 400 ||
        status == 1 ||
        status == 2 ||
        (data is Map && data['success'] == false)) {
      throw StateError(
        (data is Map ? data['message']?.toString() : null) ??
            'The funding instruction was not saved.',
      );
    }
    return entry;
  }

  // ---------------------------------------------------------------------------
  // Advisor Config APIs (feature flags + app-version gate)
  // ---------------------------------------------------------------------------

  /// GET /api/admin/frontend-config — per-advisor feature flags (mirrors
  /// web's AppConfigContext / Alphab2bapp's ConfigContext). Response shape:
  /// `{ success: true, data: { rebalanceFreezePlan, repairFreezePlan, ... } }`.
  /// Cached briefly on disk (see CacheService `aq/admin/frontend-config`
  /// tier) — callers MUST still treat a non-200 / parse failure as
  /// "flags unknown" and fail open (see AdvisorConfigService).
  Future<http.Response> getFrontendConfig() async {
    final uri = Uri.parse('${baseUrl}api/admin/frontend-config');
    return CacheService.instance.cachedGet(
      key: 'aq/admin/frontend-config',
      fetcher: () => http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 10)),
    );
  }

  /// PUT /api/sell-auth/ddpi-declaration — the customer's own answer to
  /// "Do you have DDPI with this broker?" (plan item 4, 2026-10-01). Display
  /// hint only; never an authorization flag.
  Future<http.Response> saveDdpiDeclaration({
    required String uid,
    required String broker,
    required String answer,
  }) {
    return http
        .put(
          Uri.parse('${baseUrl}api/sell-auth/ddpi-declaration'),
          headers: _headers(),
          body: jsonEncode({'uid': uid, 'broker': broker, 'answer': answer}),
        )
        .timeout(const Duration(seconds: 10));
  }

  /// GET /api/sell-auth/guides/:broker — the single source of
  /// sell-authorization instructions (aq_backend_github
  /// utilities/sellAuthGuides.js). Callers fall back to built-in copy on any
  /// failure; this is display content, never a gate.
  Future<http.Response> getSellAuthGuide(String broker) {
    final uri = Uri.parse(
      '${baseUrl}api/sell-auth/guides/${Uri.encodeComponent(broker)}',
    );
    return http.get(uri, headers: _headers()).timeout(const Duration(seconds: 8));
  }

  /// GET /api/app-advisor/get?appSubdomain=<subdomain> — per-advisor app
  /// config, including the backend-driven update-gate fields
  /// (latestAppVersion*/minAppVersion*/forceUpdate/iosAppStoreId).
  /// Response shape: `{ data: { ...appAdvisorFields } }`.
  Future<http.Response> getAppAdvisorConfig() async {
    final uri = Uri.parse(
      '${baseUrl}api/app-advisor/get',
    ).replace(queryParameters: {'appSubdomain': advisorSubdomain});
    return CacheService.instance.cachedGet(
      key: 'aq/app-advisor/get',
      fetcher: () => http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 10)),
    );
  }

  // ---------------------------------------------------------------------------
  // CCXT Performance APIs
  // ---------------------------------------------------------------------------

  /// Fetch portfolio performance time series data
  Future<http.Response> getPortfolioPerformance({
    required String advisor,
    required String modelName,
  }) async {
    return CacheService.instance.cachedGet(
      key: 'aq/ccxt/performance:$advisor:$modelName',
      fetcher: () => http
          .post(
            Uri.parse('${ccxtUrl}rebalance/v2/get-portfolio-performance'),
            headers: _headers(),
            body: jsonEncode({'advisor': advisor, 'modelName': modelName}),
          )
          .timeout(const Duration(seconds: 10)),
    );
  }

  /// Fetch index data for comparison (e.g., ^NSEI, NIFTY_MID_SELECT.NS, ^CRSLDX)
  Future<http.Response> getIndexData({
    required String symbol,
    required String startDate,
    required String endDate,
  }) async {
    final uri = Uri.parse('${ccxtUrl}misc/data-fetcher').replace(
      queryParameters: {
        'symbol': symbol,
        'start_date': startDate,
        'end_date': endDate,
      },
    );
    return CacheService.instance.cachedGet(
      key: 'aq/ccxt/index-data:$symbol:$startDate:$endDate',
      fetcher: () => http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 10)),
    );
  }

  // ---------------------------------------------------------------------------
  // Broker APIs
  // ---------------------------------------------------------------------------

  /// Register a nonce with the centralized OAuth callback server.
  /// Matching web's brokerAuth.js registerCallback() — used for brokers
  /// that don't pass state back in OAuth redirect (Angel One, AliceBlue).
  Future<String?> registerBrokerCallback({
    required String broker,
    required String nonce,
    String returnPath = '/stock-recommendation',
  }) async {
    try {
      final resp = await http
          .post(
            Uri.parse('https://alphaquark.in/api/deploy/broker/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'origin': 'https://$advisorSubdomain.alphaquark.in',
              'broker': broker,
              'returnPath': returnPath,
              'nonce': nonce,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        return data['nonce']?.toString() ?? nonce;
      }
    } catch (e) {
      debugPrint('[AqApi] registerBrokerCallback failed: $e');
    }
    return null;
  }

  /// Get available brokers for a user + model combo
  Future<http.Response> getAvailableBrokers({
    required String email,
    String? modelName,
  }) async {
    final params = {'email': email};
    if (modelName != null) params['modelName'] = modelName;
    final uri = Uri.parse(
      '${baseUrl}api/model-portfolio-db-update/available-brokers',
    ).replace(queryParameters: params);
    return http.get(uri, headers: _headers());
  }

  /// Get all connected brokers for a user
  Future<http.Response> getConnectedBrokers(String email) async {
    final uri = Uri.parse(
      '${baseUrl}api/user/brokers',
    ).replace(queryParameters: {'email': email});
    return CacheService.instance.cachedGet(
      key: 'aq/user/brokers:$email',
      fetcher: () => http.get(uri, headers: _headers()),
    );
  }

  // ── User lookup ─────────────────────────────────────────────────────
  String? _cachedObjectId;
  Map<String, dynamic>? _cachedUserDetails;

  /// Get the user's AQ MongoDB ObjectId from their email.
  /// Required by broker-specific endpoints (update-key, connect-broker).
  Future<String?> getUserObjectId(String email) async {
    if (_cachedObjectId != null) return _cachedObjectId;
    final details = await getUserDetails(email);
    return details?['_id'] as String?;
  }

  /// Get full user details from AQ backend.
  /// Matches RGX getUserDeatils(): GET api/user/getUser/{email}.
  /// Returns user object with fields like _id, ddpi_status, apiKey, secretKey, etc.
  ///
  /// Returns null BOTH when the account genuinely has no record AND when
  /// the read itself failed. Money-path guards must not treat that null as
  /// "brokerless" — use [readUserDetails], which keeps the two apart.
  Future<Map<String, dynamic>?> getUserDetails(String email) async {
    final read = await readUserDetails(email);
    return read.user;
  }

  /// Canonical-user read that distinguishes "could not read" from "read and
  /// empty". Mirrors Alphab2bapp `useRefreshBrokerStatus` `refreshFailed`
  /// (2026-09-17): a transient network error, a 5xx, or an unparseable
  /// body is NOT evidence that the account is brokerless, and a caller
  /// that opens the all-broker picker on it silently discards the
  /// customer's saved selection. Serves the in-memory cache when warm;
  /// call [invalidateUserCache] first for a fresh read.
  Future<UserDetailsRead> readUserDetails(String email) async {
    if (_cachedUserDetails != null) {
      return UserDetailsRead.ok(_cachedUserDetails!);
    }
    try {
      final encodedEmail = Uri.encodeComponent(email);
      final resp = await http
          .get(
            Uri.parse('${baseUrl}api/user/getUser/$encodedEmail'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        // Backend may return { User: {...} } or the user object directly
        final user = data is Map && data.containsKey('User')
            ? (data['User'] is Map
                  ? Map<String, dynamic>.from(data['User'])
                  : null)
            : (data is Map ? Map<String, dynamic>.from(data) : null);
        if (user != null) {
          _cachedUserDetails = user;
          _cachedObjectId = user['_id'] as String?;
          debugPrint('[AqApiService] getUserDetails: id=$_cachedObjectId');
          return UserDetailsRead.ok(user);
        }
        // 200 with no user object: the record was read and is empty.
        return const UserDetailsRead.ok(null);
      }
      if (resp.statusCode == 404) {
        // A positive "no such account" — read succeeded, nothing there.
        return const UserDetailsRead.ok(null);
      }
      debugPrint(
        '[AqApiService] getUserDetails: HTTP ${resp.statusCode} — unreadable',
      );
      return UserDetailsRead.failed('HTTP ${resp.statusCode}');
    } catch (e) {
      debugPrint('[AqApiService] getUserDetails error: $e');
      return UserDetailsRead.failed(e.toString());
    }
  }

  /// Clear cached user details (call after broker reconnect).
  void invalidateUserCache() {
    _cachedUserDetails = null;
    _cachedObjectId = null;
  }

  // ── Multi-broker connect (email-based fallback) ───────────────────
  /// Fallback: connect via multi-broker endpoint using email.
  /// This stores credentials without server-side validation.
  Future<http.Response> connectBrokerByEmail({
    required String email,
    required String broker,
    required Map<String, dynamic> brokerData,
  }) async {
    return http.post(
      Uri.parse('${baseUrl}api/user/brokers/connect'),
      headers: _headers(),
      body: jsonEncode({'email': email, 'broker': broker, ...brokerData}),
    );
  }

  // ── Credential broker connect (uid-based, validates via CCXT) ─────
  /// PUT api/user/connect-broker — validates credentials via CCXT.
  /// Used by: Dhan, AliceBlue, Groww, Angel One callback.
  Future<http.Response> connectCredentialBroker({
    required String uid,
    required String userBroker,
    required Map<String, dynamic> credentials,
  }) async {
    return http.put(
      Uri.parse('${baseUrl}api/user/connect-broker'),
      headers: _headers(),
      body: jsonEncode({'uid': uid, 'user_broker': userBroker, ...credentials}),
    );
  }

  // ── Zerodha (Publisher Login / OAuth) ─────────────────────────────
  /// POST ccxt/zerodha/login-url — gets Kite login URL using company API key.
  /// Matches RGX: sends { apiKey, site } to CCXT.
  Future<http.Response> getZerodhaLoginUrl() async {
    final zerodhaApiKey = dotenv.env['ZERODHA_API_KEY'] ?? '';
    return http.post(
      Uri.parse('${ccxtUrl}zerodha/login-url'),
      headers: _headers(),
      body: jsonEncode({'apiKey': zerodhaApiKey, 'site': advisorSubdomain}),
    );
  }

  /// POST ccxt/zerodha/gen-access-token — exchanges request_token for access_token.
  /// Matches RGX: sends { apiKey, requestToken } to CCXT.
  Future<http.Response> exchangeZerodhaToken({
    required String requestToken,
  }) async {
    final zerodhaApiKey = dotenv.env['ZERODHA_API_KEY'] ?? '';
    return http.post(
      Uri.parse('${ccxtUrl}zerodha/gen-access-token'),
      headers: _headers(),
      body: jsonEncode({'apiKey': zerodhaApiKey, 'requestToken': requestToken}),
    );
  }

  /// PUT api/zerodha/update-key — sends encrypted credentials, returns OAuth URL.
  /// (Used for non-publisher/personal API key flow.)
  Future<http.Response> connectZerodha({
    required String uid,
    required String apiKey,
    required String secretKey,
    required String redirectUrl,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.put(
      Uri.parse('${baseUrl}api/zerodha/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'secretKey': crypto.encryptCredential(secretKey),
        'user_broker': 'Zerodha',
        'redirect_url': redirectUrl,
      }),
    );
  }

  // ── Upstox ────────────────────────────────────────────────────────
  /// POST api/upstox/update-key — sends encrypted credentials, returns OAuth URL.
  Future<http.Response> connectUpstox({
    required String uid,
    required String apiKey,
    required String secretKey,
    required String redirectUri,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.post(
      Uri.parse('${baseUrl}api/upstox/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'secretKey': crypto.encryptCredential(secretKey),
        'redirect_uri': redirectUri,
      }),
    );
  }

  /// POST ccxt/upstox/gen-access-token — exchanges OAuth code for access_token.
  /// Matches RGX upstoxModal.js connectUpstox() flow.
  Future<http.Response> exchangeUpstoxToken({
    required String apiKey,
    required String apiSecret,
    required String code,
    required String redirectUri,
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}upstox/gen-access-token'),
          headers: _headers(),
          body: jsonEncode({
            'apiKey': apiKey,
            'apiSecret': apiSecret,
            'code': code,
            'redirectUri': redirectUri,
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ── Fyers ─────────────────────────────────────────────────────────
  /// POST api/fyers/update-key — sends credentials, returns OAuth URL.
  Future<http.Response> connectFyers({
    required String uid,
    required String clientCode,
    required String secretKey,
    required String redirectUrl,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.post(
      Uri.parse('${baseUrl}api/fyers/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'redirect_url': redirectUrl,
        'clientCode': clientCode,
        'secretKey': crypto.encryptCredential(secretKey),
      }),
    );
  }

  /// POST ccxt/fyers/gen-access-token — exchanges auth_code for access_token.
  /// Matches RGX FyersConnect.js connectFyers() flow.
  Future<http.Response> exchangeFyersToken({
    required String clientId,
    required String clientSecret,
    required String authCode,
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}fyers/gen-access-token'),
          headers: _headers(),
          body: jsonEncode({
            'clientId': clientId,
            'clientSecret': clientSecret,
            'authCode': authCode,
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ── HDFC Securities ───────────────────────────────────────────────
  /// POST api/hdfc/update-key — sends encrypted credentials, returns OAuth URL.
  Future<http.Response> connectHdfc({
    required String uid,
    required String apiKey,
    required String secretKey,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.post(
      Uri.parse('${baseUrl}api/hdfc/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'secretKey': crypto.encryptCredential(secretKey),
      }),
    );
  }

  /// POST ccxt/hdfc/access-token — exchanges requestToken for accessToken.
  /// Matches RGX HDFCconnectModal.js connectHdfc() flow.
  Future<http.Response> exchangeHdfcToken({
    required String apiKey,
    required String apiSecret,
    required String requestToken,
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}hdfc/access-token'),
          headers: _headers(),
          body: jsonEncode({
            'apiKey': apiKey,
            'apiSecret': apiSecret,
            'requestToken': requestToken,
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ── ICICI Direct ──────────────────────────────────────────────────
  /// PUT api/icici/update-key — sends encrypted credentials.
  /// After success, redirects to ICICI login page.
  /// Matches RGX icicimodal.js initiateAuth(): no user_broker in payload.
  Future<http.Response> connectIcici({
    required String uid,
    required String apiKey,
    required String secretKey,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.put(
      Uri.parse('${baseUrl}api/icici/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'secretKey': crypto.encryptCredential(secretKey),
      }),
    );
  }

  /// POST ccxt/icici/customer-details — exchanges apisession for session_token.
  /// Matches RGX icicimodal.js customer-details flow.
  Future<http.Response> exchangeIciciToken({
    required String apiKey,
    required String accessToken,
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}icici/customer-details'),
          headers: _headers(),
          body: jsonEncode({'apiKey': apiKey, 'accessToken': accessToken}),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ── Motilal Oswal ─────────────────────────────────────────────────
  /// PUT api/motilal-oswal/update-key — sends encrypted credentials, returns OAuth URL.
  /// Matches RGX MotilalModal.js initiateAuth(): no user_broker, redirect_url without https://.
  Future<http.Response> connectMotilal({
    required String uid,
    required String apiKey,
    required String clientCode,
    required String redirectUrl,
  }) async {
    final crypto = BrokerCryptoService.instance;
    // RGX strips 'https://' from redirect_url before sending
    final strippedUrl = redirectUrl.replaceFirst('https://', '');
    return http.put(
      Uri.parse('${baseUrl}api/motilal-oswal/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'clientCode': clientCode,
        'redirect_url': strippedUrl,
      }),
    );
  }

  // ── Kotak ─────────────────────────────────────────────────────────
  /// PUT api/kotak/connect-broker — full credential auth with TOTP.
  Future<http.Response> connectKotak({
    required String uid,
    required String apiKey,
    required String secretKey,
    required String mobileNumber,
    required String mpin,
    required String ucc,
    required String totp,
  }) async {
    final crypto = BrokerCryptoService.instance;
    return http.put(
      Uri.parse('${baseUrl}api/kotak/connect-broker'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': crypto.encryptCredential(apiKey),
        'secretKey': crypto.encryptCredential(secretKey),
        'mobileNumber': mobileNumber,
        'mpin': mpin,
        'ucc': ucc,
        'totp': totp,
      }),
    );
  }

  // ── Axis Securities (SSO OAuth) ─────────────────────────────────
  /// POST ccxt/axis/login-url — gets SSO redirect URL.
  /// Matches prod AxisConnection.js.
  Future<http.Response> axisGetLoginUrl({required String redirectUrl}) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}axis/login-url'),
          headers: _headers(),
          body: jsonEncode({'redirectUrl': redirectUrl}),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// POST ccxt/axis/callback — exchanges ssoId for auth tokens.
  /// Matches prod connectBroker.js Axis SSO callback.
  Future<http.Response> axisCallback({required String ssoId}) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}axis/callback'),
          headers: _headers(),
          body: jsonEncode({'ssoId': ssoId}),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ── Groww OAuth ───────────────────────────────────────────────────
  /// GET ccxt/groww/login/oauth — returns OAuth redirect URL.
  /// Matches RGX: uses brokerRedirectUrl with https:// stripped.
  Future<http.Response> getGrowwOAuthUrl() async {
    final redirectUri = brokerRedirectUrl.replaceFirst('https://', '');
    return http.get(
      Uri.parse('${ccxtUrl}groww/login/oauth?redirectUri=$redirectUri'),
      headers: _headers(),
    );
  }

  /// Generic connectBroker kept for backward compat (delegates to email fallback)
  Future<http.Response> connectBroker({
    required String email,
    required String broker,
    required Map<String, dynamic> brokerData,
  }) async {
    return connectBrokerByEmail(
      email: email,
      broker: broker,
      brokerData: brokerData,
    );
  }

  /// Generic getBrokerLoginUrl kept for backward compat
  Future<http.Response> getBrokerLoginUrl({
    required String broker,
    required String uid,
    required String apiKey,
    required String secretKey,
    required String redirectUrl,
  }) async {
    final brokerPath = broker.toLowerCase().replaceAll(' ', '');
    return http.post(
      Uri.parse('${baseUrl}api/$brokerPath/update-key'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'apiKey': apiKey,
        'secretKey': secretKey,
        'redirect_url': redirectUrl,
      }),
    );
  }

  /// Get broker funds
  Future<http.Response> getBrokerFunds({
    required String email,
    String? broker,
  }) async {
    final path = broker != null ? 'api/user/funds/$broker' : 'api/user/funds';
    final uri = Uri.parse(
      '$baseUrl$path',
    ).replace(queryParameters: {'email': email});
    return http.get(uri, headers: _headers());
  }

  /// Get broker holdings
  Future<http.Response> getBrokerHoldings({
    required String email,
    String? broker,
  }) async {
    final path = broker != null
        ? 'api/user/holdings/$broker'
        : 'api/user/holdings';
    final uri = Uri.parse(
      '$baseUrl$path',
    ).replace(queryParameters: {'email': email});
    return http.get(uri, headers: _headers());
  }

  /// Disconnect a specific broker.
  ///
  /// Every call here used to end in `.catchError((_) => Response('', 500))`
  /// and the result was discarded, so a disconnect that failed end-to-end was
  /// indistinguishable from one that worked — the UI cleared the row and
  /// showed a green toast either way, and the broker reappeared on the next
  /// fetch (2026-09-18: "direct disconnect did not work, I had to delete it").
  /// The calls stay parallel and individually fail-soft, but the AUTHORITATIVE
  /// one is now reported so the caller can tell the customer the truth.
  ///
  /// `api/user/brokers/disconnect` is the authoritative removal. The rest are
  /// best-effort follow-ups: if they fail the broker is still disconnected.
  ///
  /// NOT sent any more: `noBrokerRequired: true`. Disconnecting a broker does
  /// not mean the customer wants to trade without one — that claim belongs to
  /// the explicit "continue without connecting" choice, and conflating them is
  /// what suppressed the broker picker on the rebalance screen. It is also the
  /// field behind the 2026-09-17 AlphaPro incident.
  Future<BrokerDisconnectResult> disconnectBroker({
    required String email,
    required String broker,
  }) async {
    const timeout = Duration(seconds: 8);

    bool ok(http.Response r) => r.statusCode >= 200 && r.statusCode < 300;

    // Fire in parallel — don't wait for each sequentially.
    final results = await Future.wait([
      // [0] AUTHORITATIVE: remove from the multi-broker store.
      http
          .post(
            Uri.parse('${baseUrl}api/user/brokers/disconnect'),
            headers: _headers(),
            body: jsonEncode({'email': email, 'broker': broker}),
          )
          .timeout(timeout)
          .catchError((_) => http.Response('', 599)),

      // [1] Best effort: mark status disconnected via the connect endpoint.
      http
          .post(
            Uri.parse('${baseUrl}api/user/brokers/connect'),
            headers: _headers(),
            body: jsonEncode({
              'email': email,
              'broker': broker,
              'status': 'disconnected',
            }),
          )
          .timeout(timeout)
          .catchError((_) => http.Response('', 599)),

      // [2] Best effort: point the user document at DummyBroker.
      _disconnectUserBroker(email).catchError((_) => http.Response('', 599)),
    ]);

    // Model portfolios must not stay bound to a broker that is gone.
    final switched = await changeBrokerModelPortfolio(
      email: email,
      broker: 'DummyBroker',
    ).catchError((_) => http.Response('', 599));

    final authoritative = results[0];
    if (ok(authoritative)) {
      return const BrokerDisconnectResult(ok: true);
    }
    // The authoritative call failed. If a follow-up still took effect the
    // broker may be partly disconnected — say so rather than claim success.
    final partial = ok(results[1]) || ok(results[2]) || ok(switched);
    return BrokerDisconnectResult(
      ok: false,
      partial: partial,
      statusCode: authoritative.statusCode,
    );
  }

  /// Helper: update user document broker to DummyBroker via uid-based endpoint.
  Future<http.Response> _disconnectUserBroker(String email) async {
    final uid = await getUserObjectId(email);
    if (uid == null) return http.Response('', 404);
    return http
        .put(
          Uri.parse('${baseUrl}api/user/connect-broker'),
          headers: _headers(),
          body: jsonEncode({
            'uid': uid,
            'user_broker': 'DummyBroker',
            'connect_broker_status': 'Disconnected',
          }),
        )
        .timeout(const Duration(seconds: 8));
  }

  // ── Local broker preference (client-side gate) ──────────────────────
  // The backend disconnect APIs may not update connect_broker_status reliably,
  // so we persist a local "no broker" flag to gate rebalance on the client.

  static const _noBrokerKey = 'no_broker_required';

  /// Save local "no broker" preference.
  Future<void> setNoBrokerPreference(bool noBroker) async {
    const storage = FlutterSecureStorage();
    await storage.write(key: _noBrokerKey, value: noBroker ? 'true' : 'false');
  }

  /// Check local "no broker" preference.
  Future<bool> getNoBrokerPreference() async {
    const storage = FlutterSecureStorage();
    final val = await storage.read(key: _noBrokerKey);
    return val == 'true';
  }

  /// PUT comms/no-broker-required/save — marks user as not needing a broker.
  /// Matching prod connectBroker.js handleContinueWithoutBroker.
  Future<http.Response> saveNoBrokerRequired(String email) async {
    return http.put(
      Uri.parse('${ccxtUrl}comms/no-broker-required/save'),
      headers: _headers(),
      body: jsonEncode({'userEmail': email, 'noBrokerRequired': true}),
    );
  }

  /// Switch the primary (active) broker via CCXT change_broker_model_pf.
  Future<http.Response> switchPrimaryBroker({
    required String email,
    required String broker,
  }) async {
    return changeBrokerModelPortfolio(email: email, broker: broker);
  }

  /// Change broker for model portfolio — CCXT rebalance/change_broker_model_pf.
  Future<http.Response> changeBrokerModelPortfolio({
    required String email,
    required String broker,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}rebalance/change_broker_model_pf'),
      headers: _headers(),
      body: jsonEncode({'user_email': email, 'user_broker': broker}),
    );
  }

  // ── EDIS / DDPI / TPIN Sell Authorization ───────────────────────

  /// Zerodha: POST ccxt/zerodha/save-ddpi-status — refreshes DDPI/TPIN status
  /// from Zerodha API and saves the result to the DB.
  /// Returns updated { is_authorized_for_sell, ddpi_status } on success.
  Future<http.Response> zerodhaSaveDdpiStatus({
    required String email,
    required String apiKey,
    required String secretKey,
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}zerodha/save-ddpi-status'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': email,
        'apiKey': apiKey,
        'secretKey': secretKey,
        'accessToken': accessToken,
      }),
    );
  }

  /// Zerodha: POST ccxt/zerodha/auth-sell — initiates DDPI/TPIN sell authorization.
  /// Returns { status: 0, auth_url: "https://..." } on success.
  /// Matches prod DdpiModal.js: sends decrypted apiKey, secretKey, and accessToken.
  Future<http.Response> zerodhaAuthSell({
    required String accessToken,
    String? apiKey,
    String? secretKey,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}zerodha/auth-sell'),
      headers: _headers(),
      body: jsonEncode({
        if (apiKey != null) 'apiKey': apiKey,
        if (secretKey != null) 'secretKey': secretKey,
        'accessToken': accessToken,
      }),
    );
  }

  /// Dhan: POST ccxt/dhan/generate-tpin — generates TPIN for CDSL authorization.
  Future<http.Response> dhanGenerateTpin({
    required String clientId,
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}dhan/generate-tpin'),
      headers: _headers(),
      body: jsonEncode({'clientId': clientId, 'accessToken': accessToken}),
    );
  }

  /// Dhan: POST ccxt/dhan/enter-tpin — submits TPIN and gets EDIS HTML form.
  /// Returns { status: 0, data: { edisFormHtml: "..." } }
  Future<http.Response> dhanEnterTpin({
    required String clientId,
    required String accessToken,
    required String isin,
    required String symbol,
    required String exchange,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}dhan/enter-tpin'),
      headers: _headers(),
      body: jsonEncode({
        'clientId': clientId,
        'accessToken': accessToken,
        'isin': isin,
        'symbol': symbol,
        'exchange': exchange,
      }),
    );
  }

  /// Fyers: POST ccxt/fyers/tpin — generates TPIN for CDSL authorization.
  Future<http.Response> fyersGenerateTpin({
    required String clientId,
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}fyers/tpin'),
      // ccxt guards this route with @validate_token; without the signed
      // headers every call was a 401 (Tidi QA 2026-10-09, "Failed to get
      // holdings form (401)" for a Fyers customer with eDIS enabled).
      headers: _headers(),
      body: jsonEncode({'clientId': clientId, 'accessToken': accessToken}),
    );
  }

  /// Fyers: POST ccxt/fyers/submit-holdings — submits holdings for CDSL authorization.
  /// Returns { status: 0, data: "<html>...</html>" }
  Future<http.Response> fyersSubmitHoldings({
    required String clientId,
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}fyers/submit-holdings'),
      headers: _headers(),
      body: jsonEncode({'clientId': clientId, 'accessToken': accessToken}),
    );
  }

  /// Fyers: POST ccxt/fyers/ddpi-status — live standing-DDPI read from the
  /// Fyers profile. Returns { status: 0, ddpi_enabled: true|false|null }.
  Future<http.Response> fyersDdpiStatus({
    required String clientId,
    required String accessToken,
    String? email,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}fyers/ddpi-status'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': (email != null && email.isNotEmpty) ? email : userEmail,
        'clientId': clientId,
        'accessToken': accessToken,
      }),
    );
  }

  /// Angel One: POST ccxt/angelone/verify-dis — checks EDIS status and gets CDSL form data.
  /// Returns { status: 0, edis: true/false, data: { DPId, ReqId, TransDtls } }
  Future<http.Response> angelOneVerifyDis({
    required String clientId,
    required String jwtToken,
    String? email,
  }) async {
    // The ccxt route is /angelone/verify-edis (@validate_token +
    // userEmail). The former /angelone/verify-dis path does not exist and
    // was sent unsigned, so every check 404'd and fell back to "unknown".
    return http.post(
      Uri.parse('${ccxtUrl}angelone/verify-edis'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': (email != null && email.isNotEmpty) ? email : userEmail,
        'clientId': clientId,
        'accessToken': jwtToken,
        'jwtToken': jwtToken,
      }),
    );
  }

  /// PUT /api/update-edis-status — persist is_authorized_for_sell after DDPI/TPIN auth.
  /// Matching prod UpdateRebalanceModal.js / DdpiModal.js handleProceed().
  Future<http.Response> updateEdisStatus({
    required String uid,
    required bool isAuthorizedForSell,
    required String userBroker,
  }) async {
    return http.put(
      Uri.parse('${baseUrl}api/update-edis-status'),
      headers: _headers(),
      body: jsonEncode({
        'uid': uid,
        'is_authorized_for_sell': isAuthorizedForSell,
        'user_broker': userBroker,
      }),
    );
  }

  /// GET Dhan EDIS status — live check whether holdings are authorized for sell.
  /// Matching prod UpdateRebalanceModal.js dhanEdisStatus check.
  Future<http.Response> getDhanEdisStatus({
    required String clientId,
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}dhan/edis-status'),
      headers: _headers(),
      body: jsonEncode({'clientId': clientId, 'accessToken': accessToken}),
    );
  }

  // ---------------------------------------------------------------------------
  // Order APIs
  // ---------------------------------------------------------------------------

  /// Convert Angel One / generic symbols to Zerodha format via CCXT.
  /// Matching web's brokerPublisher.js convertSymbolsToZerodha().
  /// Returns a map of { originalSymbol: { zerodha_symbol, exchange, lot_size } }.
  Future<Map<String, Map<String, dynamic>>> convertSymbolsToZerodha(
    List<String> symbols,
  ) async {
    try {
      final resp = await http
          .post(
            Uri.parse('${ccxtUrl}zerodha/convert-symbol'),
            headers: _headers(),
            body: jsonEncode({'symbols': symbols}),
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map) {
          return data.map(
            (k, v) =>
                MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)),
          );
        }
      }
    } catch (e) {
      debugPrint('[AqApi] convertSymbolsToZerodha failed: $e');
    }
    return {};
  }

  /// Process trades via CCXT rebalance/process-trade — the correct endpoint
  /// used by the RGX web app for ALL broker order execution.
  ///
  /// Rebalance plan freeze (docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md
  /// "Rebalance Plan Freeze" / prod-alphaquark-github's
  /// REBALANCE_PLAN_FREEZE_PLAN.md §4.4-4.5): [planId]/[planVersion] are the
  /// additive fields captured off a prior `/rebalance/calculate` response.
  /// They are forwarded ONLY when both:
  ///   1. AdvisorConfigService.instance.rebalanceFreezePlan == true, AND
  ///   2. [planId] is non-null (a plan was actually minted for this call).
  /// Flag off or no plan_id ⇒ body is byte-identical to today (no new keys).
  Future<http.Response> processTrade({
    required String email,
    required String broker,
    required String modelName,
    required String modelId,
    required String advisor,
    required String uniqueId,
    required List<Map<String, dynamic>> trades,
    // Matching prod ProcessTrades.js: send both clientCode and accessToken.
    String? clientCode,
    String? accessToken,
    // Corporate action pending info (matching prod UpdateRebalanceModal.js)
    List<Map<String, dynamic>>? caPendingInfo,
    // Frozen-plan fields — see doc comment above.
    String? planId,
    Object? planVersion,
  }) async {
    final attachFrozenPlan =
        planId != null &&
        (AdvisorConfigService.instance.rebalanceFreezePlan ||
            AdvisorConfigService.instance.repairFreezePlan);
    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/process-trade'),
          headers: _headers(),
          body: jsonEncode({
            'user_broker': broker,
            'user_email': email,
            'trades': trades,
            'model_id': modelId,
            'modelName': modelName,
            'advisor': advisor,
            'unique_id': uniqueId,
            if (clientCode != null) 'clientCode': clientCode,
            if (accessToken != null) 'accessToken': accessToken,
            'caPendingInfo': caPendingInfo ?? [],
            if (attachFrozenPlan) 'plan_id': planId,
            if (attachFrozenPlan) 'plan_version': planVersion,
          }),
        )
        .timeout(const Duration(seconds: 120));
  }

  /// Zerodha publisher: update DB before WebView basket redirect.
  /// POST api/zerodha/model-portfolio/update-reco-with-zerodha-model-pf
  Future<http.Response> updateZerodhaRecoBeforeBasket({
    required List<Map<String, dynamic>> stockDetails,
    required String email,
    required String advisor,
  }) async {
    return http.post(
      Uri.parse(
        '${baseUrl}api/zerodha/model-portfolio/update-reco-with-zerodha-model-pf',
      ),
      headers: _headers(),
      body: jsonEncode({
        'stockDetails': stockDetails,
        'leaving_datetime': DateTime.now().toIso8601String(),
        'email': email,
        'trade_given_by': advisor,
      }),
    );
  }

  /// Zerodha publisher: record order results after basket redirect success.
  /// POST api/zerodha/publisher/record-orders
  Future<http.Response> recordZerodhaOrders({
    required List<Map<String, dynamic>> stockDetails,
    required String email,
    required String modelId,
    required String modelName,
    required String advisor,
    required String uniqueId,
  }) async {
    return http.post(
      Uri.parse('${baseUrl}api/zerodha/publisher/record-orders'),
      headers: _headers(),
      body: jsonEncode({
        'stockDetails': stockDetails,
        'publisherResults': [
          {'status': 'success', 'batchIndex': 0},
        ],
        'userEmail': email,
        'broker': 'Zerodha',
        'model_id': modelId,
        'modelName': modelName,
        'advisor': advisor,
        'unique_id': uniqueId,
      }),
    );
  }

  /// Sync Zerodha user portfolio after basket execution.
  /// POST ccxt/zerodha/user-portfolio
  Future<http.Response> syncZerodhaUserPortfolio({
    required String email,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}zerodha/user-portfolio'),
      headers: _headers(),
      body: jsonEncode({'user_email': email}),
    );
  }

  /// Record publisher execution results (for all brokers).
  /// POST ccxt/rebalance/record-publisher-results
  Future<http.Response> recordPublisherResults({
    required String modelName,
    required String modelId,
    required String uniqueId,
    required String advisor,
    required List<Map<String, dynamic>> orderResults,
    required String email,
    required String broker,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}rebalance/record-publisher-results'),
      headers: _headers(),
      body: jsonEncode({
        'modelName': modelName,
        'model_id': modelId,
        'unique_id': uniqueId,
        'advisor': advisor,
        'order_results': orderResults,
        'user_email': email,
        'user_broker': broker,
      }),
    );
  }

  /// Update portfolio after order execution
  Future<http.Response> updatePortfolioAfterExecution({
    required String modelId,
    required List<Map<String, dynamic>> orderResults,
    required String userEmail,
    required String userBroker,
  }) async {
    return http.post(
      Uri.parse('${baseUrl}api/model-portfolio-db-update/'),
      headers: _headers(),
      body: jsonEncode({
        'modelId': modelId,
        'orderResults': orderResults,
        'userEmail': userEmail,
        'user_broker': userBroker,
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Subscription & Holdings Data APIs
  // ---------------------------------------------------------------------------

  /// Get user subscription data for a specific model + broker
  Future<http.Response> getSubscriptionRawAmount({
    required String email,
    required String modelName,
    String? userBroker,
  }) async {
    final params = <String, String>{'email': email, 'modelName': modelName};
    if (userBroker != null) params['user_broker'] = userBroker;
    final uri = Uri.parse(
      '${baseUrl}api/model-portfolio-db-update/subscription-raw-amount',
    ).replace(queryParameters: params);
    return CacheService.instance.cachedGet(
      key: 'aq/subscription-raw:$email:$modelName:${userBroker ?? "all"}',
      fetcher: () => http.get(uri, headers: _headers()),
    );
  }

  /// Get all broker records with holdings for a user
  Future<http.Response> getUserBrokerRecords(String email) async {
    final uri = Uri.parse(
      '${baseUrl}api/model-portfolio-db-update/user-broker-records',
    ).replace(queryParameters: {'email': email});
    return http.get(uri, headers: _headers());
  }

  /// Handle broker migration
  Future<http.Response> handleBrokerMigration({
    required String userEmail,
    required String newBroker,
    required List<Map<String, dynamic>> migrations,
  }) async {
    return http.post(
      Uri.parse(
        '${baseUrl}api/model-portfolio-db-update/handle-broker-migration',
      ),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': userEmail,
        'newBroker': newBroker,
        'migrations': migrations,
      }),
    );
  }

  /// Migrate broker records — matching prod ReviewBrokerRecordsModal.js
  /// POST api/model-portfolio-db-update/migrate-broker-records
  Future<http.Response> migrateBrokerRecords({
    required String userEmail,
    required String newBroker,
    required List<String> recordIds,
  }) async {
    return http.post(
      Uri.parse(
        '${baseUrl}api/model-portfolio-db-update/migrate-broker-records',
      ),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': userEmail,
        'newBroker': newBroker,
        'recordIds': recordIds,
      }),
    );
  }

  /// Clean up duplicate subscription records in model_portfolio_user.
  /// POST ccxt/rebalance/cleanup-duplicate-subscriptions
  Future<http.Response> cleanupDuplicateSubscriptions(String email) async {
    return http.post(
      Uri.parse('${ccxtUrl}rebalance/cleanup-duplicate-subscriptions'),
      headers: _headers(),
      body: jsonEncode({'email': email}),
    );
  }

  // ---------------------------------------------------------------------------
  // Payment APIs (Razorpay via AQ backend)
  // ---------------------------------------------------------------------------

  /// Create a Razorpay order for a one-time model portfolio subscription
  Future<http.Response> createModelPortfolioOrder({
    required String planId,
    required String planName,
    required String userEmail,
    required String userName,
    required String phone,
    required String pricingTier,
    required int amount,
  }) async {
    return http.post(
      Uri.parse(
        '${baseUrl}api/admin/subscription/one-time-payment/subscription',
      ),
      headers: _headers(),
      body: jsonEncode({
        'plan_id': planId,
        'user_email': userEmail,
        'name': userName,
        'mobileNumber': phone,
        'advisor': advisorName,
        'amount': amount,
        'duration': _tierToDays(pricingTier),
      }),
    );
  }

  /// Complete a one-time payment after Razorpay checkout succeeds
  Future<http.Response> completeModelPortfolioPayment({
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    required String userEmail,
    required String planId,
    required int amount,
    required String endDate,
  }) async {
    return http.post(
      Uri.parse(
        '${baseUrl}api/admin/subscription/one-time-payment/subscription/complete-one-time-payment',
      ),
      headers: _headers(),
      body: jsonEncode({
        'razorpay_order_id': razorpayOrderId,
        'razorpay_payment_id': razorpayPaymentId,
        'razorpay_signature': razorpaySignature,
        'user_email': userEmail,
        'plan_id': planId,
        'amount': amount,
        'end_date': endDate,
      }),
    );
  }

  /// Submit lead user data (called before plan selection/payment)
  Future<http.Response> submitLeadUser(Map<String, dynamic> payload) async {
    return http.post(
      Uri.parse('${baseUrl}api/all-users/lead_user'),
      headers: _headers(),
      body: jsonEncode(payload),
    );
  }

  // ---------------------------------------------------------------------------
  // DummyBroker / ccxt Direct APIs
  // ---------------------------------------------------------------------------

  /// Process trades for DummyBroker — calls ccxt-india directly.
  /// Reference: prod_alphaquark_github DummyBrokerHoldingConfirmation.js
  Future<http.Response> processDummyBrokerTrade({
    required String email,
    required String modelName,
    required String modelId,
    required String advisor,
    required List<Map<String, dynamic>> trades,
  }) async {
    return processTrade(
      email: email,
      broker: 'DummyBroker',
      modelName: modelName,
      modelId: modelId,
      advisor: advisor,
      uniqueId: '${modelId}_${DateTime.now().millisecondsSinceEpoch}_$email',
      trades: trades,
    );
  }

  /// Update subscriber execution status (generic — works for all brokers).
  Future<http.Response> updateSubscriberExecution({
    required String email,
    required String modelName,
    required String advisor,
    required String broker,
    String executionStatus = 'executed',
  }) async {
    return http.put(
      Uri.parse('${ccxtUrl}rebalance/update/subscriber-execution'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': email,
        'user_broker': broker,
        'modelName': modelName,
        'advisor': advisor,
        'executionStatus': executionStatus,
      }),
    );
  }

  /// Cancel a specific order via CCXT.
  Future<http.Response> cancelOrder({
    required String email,
    required String orderId,
    required String broker,
    String? apiKey,
    String? secretKey,
    String? jwtToken,
    String? clientCode,
    String? accessToken,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}order/cancel'),
      headers: _headers(),
      body: jsonEncode({
        'user_email': email,
        'order_id': orderId,
        'user_broker': broker,
        if (apiKey != null) 'apiKey': apiKey,
        if (secretKey != null) 'secretKey': secretKey,
        if (jwtToken != null) 'jwtToken': jwtToken,
        if (clientCode != null) 'clientId': clientCode,
        if (accessToken != null) 'accessToken': accessToken,
      }),
    );
  }

  /// Fetch latest user portfolio for a model (order statuses).
  Future<http.Response> getLatestUserPortfolio({
    required String email,
    required String modelName,
    String? broker,
  }) async {
    final encodedEmail = Uri.encodeComponent(email);
    final encodedModel = Uri.encodeComponent(modelName);
    final uri = Uri.parse(
      '${ccxtUrl}rebalance/user-portfolio/latest/$encodedEmail/$encodedModel',
    ).replace(queryParameters: broker != null ? {'broker': broker} : null);
    return http.get(uri, headers: _headers());
  }

  /// Reset execution status to 'toExecute' for retry flow.
  Future<http.Response> resetExecutionToExecute({
    required String email,
    required String modelName,
    required String advisor,
    required String broker,
  }) async {
    return updateSubscriberExecution(
      email: email,
      modelName: modelName,
      advisor: advisor,
      broker: broker,
      executionStatus: 'toExecute',
    );
  }

  /// Add user to status-check queue (generic — works for all brokers).
  Future<http.Response> addToStatusCheckQueue({
    required String email,
    required String modelName,
    required String advisor,
    required String broker,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}rebalance/add-user/status-check-queue'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': email,
        'modelName': modelName,
        'advisor': advisor,
        'broker': broker,
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Order book polling (matching prod brokerPublisher.js + UpdateRebalanceModal)
  // ---------------------------------------------------------------------------

  /// Returns the CCXT order book endpoint for a given broker.
  /// Matching prod getOrderBookEndpoint() in brokerPublisher.js.
  String? getOrderBookEndpoint(String broker) {
    final slug = {'Zerodha': 'zerodha', 'Fyers': 'fyers'}[broker];
    if (slug != null) return '${ccxtUrl}$slug/order-book';
    return null;
  }

  /// Fetch broker order book for order-polling fallback.
  /// POST {ccxtBaseUrl}{broker}/order-book with userEmail.
  /// Returns list of orders (each with orderId, tradingsymbol, etc.).
  Future<List<Map<String, dynamic>>> fetchOrderBook(
    String broker,
    String email,
  ) async {
    final endpoint = getOrderBookEndpoint(broker);
    if (endpoint == null) return [];
    try {
      final response = await http
          .post(
            Uri.parse(endpoint),
            headers: _headers(),
            body: jsonEncode({'userEmail': email}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final orderBook = data['orderBook'];
        if (orderBook is List) {
          return orderBook.cast<Map<String, dynamic>>();
        }
      }
    } catch (e) {
      debugPrint('[AqApi] fetchOrderBook error: $e');
    }
    return [];
  }

  // ---------------------------------------------------------------------------
  // MPStatusModal helpers (matching prod MPStatusModal.js)
  // ---------------------------------------------------------------------------

  /// Update user portfolio latest holdings (edit mode save).
  /// Matches prod MPStatusModal.js updatePortfolio().
  Future<http.Response> updateUserPortfolioLatest({
    required String portfolioDocId,
    required String modelName,
    required String email,
    required List<Map<String, dynamic>> orderResults,
    required String userBroker,
  }) async {
    return http.put(
      Uri.parse('${ccxtUrl}rebalance/update/user-portfolio/latest'),
      headers: _headers(),
      body: jsonEncode({
        'data': {
          '_id': {'\$oid': portfolioDocId},
          'model_name': modelName,
          'user_email': email,
          'user_net_pf_model': {
            'order_results': orderResults,
            'user_broker': userBroker,
          },
        },
      }),
    );
  }

  /// Confirm manually placed orders after failed executions.
  /// Matches prod MPStatusModal.js confirmManualOrders().
  Future<http.Response> confirmManualOrders({
    required String email,
    required String portfolioDocId,
    required List<Map<String, dynamic>> updatedPortfolio,
    required String advisor,
    required String modelName,
    required String userBroker,
    bool allOrdersComplete = false,
  }) async {
    return http.put(
      Uri.parse('${ccxtUrl}rebalance/update/user-portfolio/latest/keys'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': email,
        'modelObjectId': portfolioDocId,
        'modelUserObjectId': portfolioDocId,
        'updatedPortfolio': updatedPortfolio,
        'advisor': advisor,
        'modelName': modelName,
        'userBroker': userBroker,
        if (allOrdersComplete) 'allOrdersComplete': true,
      }),
    );
  }

  /// Search for stock symbols (autocomplete for add-stock in edit mode).
  /// Matches prod MPStatusModal.js symbol search.
  Future<http.Response> searchSymbol(String query) async {
    return http.post(
      Uri.parse('${ccxtUrl}angelone/get-symbol-name-exchange'),
      headers: _headers(),
      body: jsonEncode({'symbol': query}),
    );
  }

  // ---------------------------------------------------------------------------
  // Angel One Surveillance Check (matching RGX ReviewTradeModal.js)
  // ---------------------------------------------------------------------------

  /// Check Angel One surveillance status for a list of stocks.
  /// Returns data with `surveillance` array containing { symbol, found, surveillance }.
  /// Stocks with surveillance != 'N' and found == true may be rejected via API.
  Future<http.Response> checkAngelOneSurveillance(
    List<Map<String, String>> symbols,
  ) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}angelone/equity/surveillance'),
          headers: _headers(),
          body: jsonEncode(symbols),
        )
        .timeout(const Duration(seconds: 15));
  }

  // ---------------------------------------------------------------------------
  // Broker Holdings & Corporate Action APIs (matching alphab2b)
  // ---------------------------------------------------------------------------

  /// Check broker holdings for CA (Corporate Action) pending repair.
  /// Verifies if shares have been credited at broker after splits/bonus.
  /// POST /rebalance/check-broker-holdings
  Future<http.Response> checkBrokerHoldings({
    required String userEmail,
    required String userBroker,
    required List<Map<String, String>> symbols,
    String? apiKey,
    String? secretKey,
    String? accessToken,
    String? clientCode,
  }) async {
    final body = <String, dynamic>{
      'userEmail': userEmail,
      'userBroker': userBroker,
      'symbols': symbols,
    };
    if (apiKey != null) body['apiKey'] = apiKey;
    if (secretKey != null) body['secretKey'] = secretKey;
    if (accessToken != null) body['accessToken'] = accessToken;
    if (clientCode != null) body['clientCode'] = clientCode;

    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/check-broker-holdings'),
          headers: _headers(),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
  }

  /// Fetch LTP (last traded price) for a list of symbols via REST fallback.
  /// Matching prod marketDataLTP.js: POST /market-data/ltp
  /// Uses the websocket server's REST endpoint (https://websocket.alphaquark.in).
  Future<Map<String, double>> fetchMarketDataLtp(
    List<Map<String, String>> orders,
  ) async {
    final result = <String, double>{};
    if (orders.isEmpty) return result;

    try {
      // The WS URL is wss://websocket.alphaquark.in/ltp
      // The REST equivalent is https://websocket.alphaquark.in/market-data/ltp
      final wsUrl = dotenv.env['AQ_CCXT_WS_URL'] ?? '';
      if (wsUrl.isEmpty) return result;

      // Convert wss:// to https:// and strip the /ltp path
      final baseUrl = wsUrl
          .replaceFirst('wss://', 'https://')
          .replaceFirst('ws://', 'http://')
          .replaceAll(RegExp(r'/ltp$'), '');

      final response = await http
          .post(
            Uri.parse('$baseUrl/market-data/ltp'),
            headers: _headers(),
            body: jsonEncode({
              'Orders': orders
                  .map(
                    (o) => {
                      'exchange': o['exchange'] ?? 'NSE',
                      'tradingSymbol': o['symbol'] ?? '',
                    },
                  )
                  .toList(),
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final fetched = data['data']?['fetched'];
        if (fetched is List) {
          for (final item in fetched) {
            if (item is Map) {
              final symbol = (item['tradingSymbol'] ?? '').toString();
              final ltp = item['ltp'];
              if (symbol.isNotEmpty && ltp is num && ltp > 0) {
                result[symbol] = ltp.toDouble();
              }
            }
          }
        }
      }
      debugPrint('[AqApi] fetchMarketDataLtp: ${result.length} prices fetched');
    } catch (e) {
      debugPrint('[AqApi] fetchMarketDataLtp error: $e');
    }
    return result;
  }

  /// Uncached Kite quote preflight for Publisher MARKET legs. A fresh REST LTP
  /// response can still contain a days-old last trade, so never use the generic
  /// market-data endpoint to set broker execution limits.
  Future<Map<String, PublisherQuote>> fetchSafeZerodhaPublisherPrices(
    List<Map<String, String>> orders,
  ) async {
    if (orders.isEmpty) return {};
    if (userEmail.isEmpty) {
      throw StateError('Sign in again before opening a Zerodha basket.');
    }
    final response = await http
        .post(
          Uri.parse('${ccxtUrl}zerodha/publisher-safe-quotes'),
          headers: _headers(),
          body: jsonEncode({'userEmail': userEmail, 'orders': orders}),
        )
        .timeout(const Duration(seconds: 15));
    final data = jsonDecode(response.body);
    if (response.statusCode != 200 || data is! Map || data['status'] != 0) {
      final blocked = data is Map && data['blocked'] is List
          ? (data['blocked'] as List)
                .map((entry) => '${entry['symbol']}: ${entry['reason']}')
                .join('; ')
          : '';
      throw StateError(
        'Zerodha basket blocked: ${blocked.isNotEmpty ? blocked : 'broker quote unavailable'}. No order was sent.',
      );
    }
    // `bands` carries each instrument's circuit limits. It is additive — a
    // backend that predates it simply yields no band and the orchestrator
    // falls back to the unclamped buffer, i.e. today's behaviour.
    final bands = data['bands'];
    double? bound(String instrument, String edge) {
      if (bands is! Map) return null;
      final band = bands[instrument];
      if (band is! Map) return null;
      final value = band[edge];
      return value is num && value > 0 ? value.toDouble() : null;
    }

    // `ticks` carries each instrument's exact exchange tick (NSE assigns
    // ticks per stock; YATHARTH at ~₹979 is ₹0.10, finer than its band).
    // Additive like `bands`: a backend without it yields null and the SDK
    // keeps its price-band rounding.
    final ticks = data['ticks'];
    double? tickFor(String instrument) {
      if (ticks is! Map) return null;
      final value = ticks[instrument];
      return value is num && value > 0 ? value.toDouble() : null;
    }

    final prices = <String, PublisherQuote>{};
    for (final entry in (data['prices'] as Map).entries) {
      if (entry.value is! num) continue;
      final instrument = entry.key.toString();
      prices[instrument.split(':').last] = PublisherQuote(
        (entry.value as num).toDouble(),
        lowerCircuit: bound(instrument, 'lower'),
        upperCircuit: bound(instrument, 'upper'),
        tickSize: tickFor(instrument),
      );
    }
    return prices;
  }

  /// Ship Kite's per-item basket results to the backend.
  ///
  /// The attempt is correlated server-side from the publisher tags inside
  /// the evidence, so nothing here has to know the intent id. Best-effort by
  /// construction: this runs after the orders are already at the broker, and
  /// the endpoint always answers 200 — a storage problem must never read as
  /// an execution failure.
  Future<void> recordPublisherBasketEvidence({
    required Map<String, dynamic> evidence,
  }) async {
    if (userEmail.isEmpty) return;
    final response = await http
        .post(
          Uri.parse('${ccxtUrl}rebalance/publisher/basket-evidence'),
          headers: _headers(),
          // The publisher routes take `user_email`; both spellings are
          // accepted server-side, send the canonical one.
          body: jsonEncode({
            'user_email': userEmail,
            'userEmail': userEmail,
            'evidence': evidence,
          }),
        )
        .timeout(const Duration(seconds: 10));
    debugPrint('[AqApi] basket evidence -> HTTP ${response.statusCode}');
  }

  /// Fetch index quote from tidistock-node backend.
  /// GET API_URL/index/quote/:symbol — returns cmp, prev_close, change, change_percent.
  /// This is the primary reliable source for index data (30s server cache, NSE API + Yahoo fallback).
  Future<Map<String, double>> fetchIndexQuote(String symbol) async {
    final result = <String, double>{};
    try {
      final apiUrl = dotenv.env['API_URL'] ?? '';
      if (apiUrl.isEmpty) return result;

      final response = await http
          .get(Uri.parse('${apiUrl}index/quote/${Uri.encodeComponent(symbol)}'))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        final data = body['data'] ?? body;
        if (data is Map) {
          final cmp = data['cmp'] ?? data['current_value'];
          final prevClose = data['prev_close'] ?? data['previous_close'];
          final change = data['change'];
          final changePct = data['change_percent'];
          if (cmp is num && cmp > 0) result['cmp'] = cmp.toDouble();
          if (prevClose is num && prevClose > 0)
            result['prev_close'] = prevClose.toDouble();
          if (change is num) result['change'] = change.toDouble();
          if (changePct is num) result['change_percent'] = changePct.toDouble();
        }
      }
    } catch (e) {
      debugPrint('[AqApi] fetchIndexQuote($symbol) error: $e');
    }
    return result;
  }

  /// Fetch all major index quotes in parallel from tidistock-node.
  /// Returns map of {displayKey: {cmp, prev_close, change, change_percent}}.
  Future<Map<String, Map<String, double>>> fetchAllIndicesQuotes() async {
    final indices = {
      'nifty50': '^NSEI',
      'sensex': '^BSESN',
      'bankNifty': '^NSEBANK',
    };

    final results = <String, Map<String, double>>{};
    final futures = indices.entries.map((entry) async {
      final quote = await fetchIndexQuote(entry.value);
      if (quote.isNotEmpty) results[entry.key] = quote;
    });
    await Future.wait(futures);
    return results;
  }

  /// Fetch previous close prices for market indices.
  /// POST ccxt/misc/indices-previous-close — matching rgx_app MarketIndices.js.
  Future<Map<String, double>> getIndicesPreviousClose(
    List<Map<String, String>> symbols,
  ) async {
    final result = <String, double>{};
    try {
      final response = await http
          .post(
            Uri.parse('${ccxtUrl}misc/indices-previous-close'),
            headers: _headers(),
            body: jsonEncode({'symbols': symbols}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['success'] == true && body['data'] is Map) {
          final data = body['data'] as Map<String, dynamic>;
          for (final entry in data.entries) {
            final val = entry.value;
            if (val is num && val > 0) {
              result[entry.key] = val.toDouble();
            }
          }
        }
      }
      debugPrint('[AqApi] getIndicesPreviousClose: ${result.length} prices');
    } catch (e) {
      debugPrint('[AqApi] getIndicesPreviousClose error: $e');
    }
    return result;
  }

  /// Get the WebSocket base URL (https) for subscribe-array calls.
  String get websocketBaseUrl {
    final wsUrl = dotenv.env['AQ_CCXT_WS_URL'] ?? '';
    return wsUrl
        .replaceFirst('wss://', 'https://')
        .replaceFirst('ws://', 'http://')
        .replaceAll(RegExp(r'/ltp$'), '');
  }

  /// Subscribe symbols for LTP updates via websocket server.
  /// POST websocket.alphaquark.in/subscribe-array — matching rgx_app WebSocketManager.js.
  Future<void> subscribeArrayForLtp(
    List<Map<String, String>> symbolExchange,
  ) async {
    try {
      final base = websocketBaseUrl;
      if (base.isEmpty) return;
      await http
          .post(
            Uri.parse('$base/subscribe-array'),
            headers: _headers(),
            body: jsonEncode({
              'symbolExchange': symbolExchange,
              'dbName': advisorSubdomain,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[AqApi] subscribeArrayForLtp error: $e');
    }
  }

  /// Check for upcoming corporate actions (splits, dividends) within N days.
  /// POST /rebalance/corporate-actions/upcoming
  Future<http.Response> getUpcomingCorporateActions({
    required List<String> symbols,
    int days = 7,
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/corporate-actions/upcoming'),
          headers: _headers(),
          body: jsonEncode({'symbols': symbols, 'days': days}),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// Update user portfolio order results after manual edit.
  /// PUT /rebalance/update/user-portfolio/latest
  Future<http.Response> updateLatestUserPortfolio({
    required String documentId,
    required String modelName,
    required String userEmail,
    required List<Map<String, dynamic>> orderResults,
    required String userBroker,
  }) async {
    return http
        .put(
          Uri.parse('${ccxtUrl}rebalance/update/user-portfolio/latest'),
          headers: _headers(),
          body: jsonEncode({
            'data': {
              '_id': {'\$oid': documentId},
              'model_name': modelName,
              'user_email': userEmail,
              'user_net_pf_model': {
                'order_results': orderResults,
                'user_broker': userBroker,
              },
            },
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// Confirm manually-handled failed orders.
  /// PUT /rebalance/update/user-portfolio/latest/keys
  Future<http.Response> confirmFailedOrders({
    required String userEmail,
    required String modelObjectId,
    required List<Map<String, dynamic>> updatedPortfolio,
    required String advisor,
    required String modelName,
    required String userBroker,
    required bool allOrdersComplete,
  }) async {
    return http
        .put(
          Uri.parse('${ccxtUrl}rebalance/update/user-portfolio/latest/keys'),
          headers: _headers(),
          body: jsonEncode({
            'userEmail': userEmail,
            'modelObjectId': modelObjectId,
            'modelUserObjectId': modelObjectId,
            'updatedPortfolio': updatedPortfolio,
            'advisor': advisor,
            'modelName': modelName,
            'userBroker': userBroker,
            'allOrdersComplete': allOrdersComplete,
          }),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// Fetch broker funds/balance through the same broker-specific routes used
  /// by AlphaB2B. There is no `/rebalance/fetch-funds` route in ccxt; calling
  /// it returned HTTP 405 and made a valid broker session look unavailable.
  Future<http.Response> fetchFunds({
    required String email,
    required String broker,
    String? apiKey,
    String? secretKey,
    String? jwtToken,
    String? clientCode,
    String? sid,
    String? serverId,
  }) async {
    final brokerKey = broker.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    const routes = <String, String>{
      'iifl': 'iifl/funds',
      'iiflsecurities': 'iifl/funds',
      'icici': 'icici/funds',
      'icicidirect': 'icici/funds',
      'upstox': 'upstox/funds',
      'angelone': 'angelone/funds',
      'motilaloswal': 'motilal-oswal/funds',
      'zerodha': 'zerodha/funds',
      'hdfc': 'hdfc/funds',
      'hdfcsecurities': 'hdfc/funds',
      'kotak': 'kotak/funds',
      'dhan': 'dhan/funds',
      'groww': 'groww/funds',
      'aliceblue': 'aliceblue/funds',
      'fyers': 'fyers/funds',
      'axis': 'axis/funds',
      'axissecurities': 'axis/funds',
      'arihant': 'arihant/funds',
      'arihantcapital': 'arihant/funds',
      'definedge': 'definedge/funds',
      'definedgesecurities': 'definedge/funds',
    };
    final route = routes[brokerKey];
    if (route == null) {
      throw ArgumentError.value(broker, 'broker', 'Unsupported funds broker');
    }

    final body = <String, dynamic>{'userEmail': email};
    if (jwtToken != null) {
      body['accessToken'] = jwtToken;
      if (brokerKey.startsWith('definedge')) {
        body['apiSessionKey'] = jwtToken;
      }
    }
    if (clientCode != null) {
      body['clientCode'] = clientCode;
      if (brokerKey == 'dhan' ||
          brokerKey == 'aliceblue' ||
          brokerKey == 'fyers') {
        body['clientId'] = clientCode;
      } else if (brokerKey.startsWith('arihant')) {
        body['userId'] = clientCode;
      } else if (brokerKey.startsWith('definedge')) {
        body['actid'] = clientCode;
      }
    }
    if (sid != null) body['sid'] = sid;
    if (serverId != null) body['serverId'] = serverId;

    return http
        .post(
          Uri.parse('$ccxtUrl$route'),
          headers: _headers(),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
  }

  /// Fetch live broker holdings via broker-specific CCXT endpoint.
  /// Matches prod AllHoldings.js fetchAllHoldings() — calls POST {broker}/all-holdings.
  Future<http.Response> fetchAllHoldings({
    required String broker,
    required String userEmail,
    String? jwtToken,
    String? clientCode,
    String? sid,
    String? serverId,
  }) async {
    if (jwtToken == null || jwtToken.isEmpty) {
      return http.Response('{"error":"no jwtToken"}', 401);
    }

    String? url;
    Map<String, dynamic> body = {
      'accessToken': jwtToken,
      'userEmail': userEmail,
    };

    switch (broker) {
      case 'Axis Securities':
        url = '${ccxtUrl}axis/all-holdings';
        break;
      case 'ICICI Direct':
        url = '${ccxtUrl}icici/all-holdings';
        body['exchange'] = 'NSE';
        break;
      case 'Upstox':
        url = '${ccxtUrl}upstox/all-holdings';
        break;
      case 'Angel One':
        url = '${ccxtUrl}angelone/all-holdings';
        break;
      case 'Motilal Oswal':
        url = '${ccxtUrl}motilal-oswal/all-holdings';
        if (clientCode != null) body['clientCode'] = clientCode;
        break;
      case 'Zerodha':
        url = '${ccxtUrl}zerodha/all-holdings';
        break;
      case 'Hdfc Securities':
        url = '${ccxtUrl}hdfc/all-holdings';
        break;
      case 'Kotak':
        url = '${ccxtUrl}kotak/all-holdings';
        if (sid != null) body['sid'] = sid;
        body['serverId'] = serverId ?? '';
        break;
      case 'Dhan':
        url = '${ccxtUrl}dhan/all-holdings';
        if (clientCode != null) body['clientId'] = clientCode;
        break;
      case 'Groww':
        url = '${ccxtUrl}groww/all-holdings';
        break;
      case 'AliceBlue':
        url = '${ccxtUrl}aliceblue/all-holdings';
        if (clientCode != null) body['clientId'] = clientCode;
        break;
      case 'Fyers':
        url = '${ccxtUrl}fyers/all-holdings';
        if (clientCode != null) body['clientId'] = clientCode;
        break;
      default:
        return http.Response('{"error":"unsupported broker"}', 400);
    }

    return http
        .post(Uri.parse(url), headers: _headers(), body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
  }

  /// Fetch repair trades for model portfolios.
  ///
  /// CCXT's repair endpoint is a POST because it needs the subscribed model(s),
  /// advisor and active broker to derive the residual legs safely.
  Future<http.Response> getRepairTrades({
    required String email,
    required List<String> modelNames,
    required String advisor,
    required String userBroker,
    bool refreshAccount = false,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    return http
        .post(
          Uri.parse('${ccxtUrl}rebalance/get-repair'),
          headers: _headers(),
          body: jsonEncode({
            'userEmail': email,
            'modelName': modelNames,
            'advisor': advisor,
            'userBroker': userBroker,
            if (refreshAccount) 'refreshAccount': true,
          }),
        )
        .timeout(timeout);
  }

  /// PUT api/model-portfolio-db-update/manual-placement
  ///
  /// Records one rejected rebalance leg the customer placed themselves in the
  /// broker app (Angel One cautionary listing: the API refuses the order, the
  /// broker app accepts it). In one transaction the server marks the leg
  /// executed on the rebalance and books [actualQty] @ [actualPrice] into the
  /// customer's model holdings, so the next Repair no longer offers it.
  ///
  /// [modelId] is the REBALANCE `model_Id` (rebalanceHistory[].model_Id), not
  /// the portfolio id; the server 404s otherwise. Quantity and price must be
  /// what the broker actually filled: they become the holding's cost basis.
  Future<http.Response> markRebalanceLegManuallyPlaced({
    required String userEmail,
    required String modelId,
    required String modelName,
    required String userBroker,
    required String symbol,
    required String exchange,
    required String transactionType,
    required int actualQty,
    required double actualPrice,
  }) {
    return http
        .put(
          Uri.parse('${baseUrl}api/model-portfolio-db-update/manual-placement'),
          headers: _headers(),
          body: jsonEncode({
            'userEmail': userEmail,
            'modelId': modelId,
            'modelName': modelName,
            'user_broker': userBroker,
            'symbol': symbol,
            'exchange': exchange,
            'transactionType': transactionType.toUpperCase(),
            'actualQty': actualQty,
            'actualPrice': actualPrice,
          }),
        )
        .timeout(const Duration(seconds: 20));
  }

  // ---------------------------------------------------------------------------
  // Notification APIs
  // ---------------------------------------------------------------------------

  /// Fetch all notifications for a user
  Future<http.Response> getUserNotifications(String email) async {
    final encodedEmail = Uri.encodeComponent(email);
    final uri = Uri.parse(
      '${baseUrl}api/sendnotification/get-user-notifications/$encodedEmail',
    );
    return http.get(uri, headers: _headers());
  }

  /// Fetch rebalance notifications only
  Future<http.Response> getRebalanceNotifications(String email) async {
    final response = await getUserNotifications(email);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      try {
        final List<dynamic> allNotifications = json.decode(response.body);
        final rebalanceNotifications = allNotifications
            .where(
              (n) =>
                  n is Map &&
                  (n['type'] == 'rebalance' || n['modelName'] != null),
            )
            .toList();
        return http.Response(json.encode(rebalanceNotifications), 200);
      } catch (e) {
        return http.Response(
          json.encode({'error': 'Failed to parse notifications'}),
          500,
        );
      }
    }
    return response;
  }

  /// Mark notification as read
  Future<http.Response> markNotificationRead(String notificationId) async {
    // This endpoint may need to be implemented on the backend
    // For now, return a success response
    return http.Response('{"status": "success"}', 200);
  }

  // ---------------------------------------------------------------------------
  // User Registration & Email Management APIs
  // ---------------------------------------------------------------------------

  /// Register or update a user on AQ backend (upserts into users + clientlistdatas)
  Future<http.Response> registerOrUpdateUser({
    required String email,
    String? phone,
    String? name,
  }) async {
    return http
        .put(
          Uri.parse('${baseUrl}api/user/update/user-details'),
          headers: _headers(),
          body: jsonEncode({
            'email': email,
            'phoneNumber': phone,
            'userName': name ?? email.split('@')[0],
            'advisorName': advisorName,
          }),
        )
        .timeout(const Duration(seconds: 10));
  }

  /// Create a model_portfolio_user document on ccxt-india
  /// (replicates what rgx_app does via POST /rebalance/insert-user-doc)
  Future<http.Response> insertUserDoc({
    required String email,
    required String model,
    required String advisor,
    required String broker,
    String? modelId,
    List<Map<String, dynamic>>? subscriptionAmountRaw,
  }) async {
    return http.post(
      Uri.parse('${ccxtUrl}rebalance/insert-user-doc'),
      headers: _headers(),
      body: jsonEncode({
        'userEmail': email,
        'model': model,
        'advisor': advisor,
        'userBroker': broker,
        if (modelId != null) 'model_id': modelId,
        'subscriptionAmountRaw': subscriptionAmountRaw ?? [],
      }),
    );
  }

  /// Admin email migration — updates all 6 collections without OTP
  Future<http.Response> adminUpdateEmail({
    required String oldEmail,
    required String newEmail,
  }) async {
    return http.post(
      Uri.parse('${baseUrl}api/user/admin-update-email'),
      headers: _headers(),
      body: jsonEncode({'oldEmail': oldEmail, 'newEmail': newEmail}),
    );
  }

  /// Look up existing user email by phone number on AQ backend
  Future<String?> findEmailByPhone(String phone) async {
    try {
      final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
      final resp = await http
          .get(
            Uri.parse('${baseUrl}api/user/find-by-phone/$cleanPhone'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        return data['email'] as String?;
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // Email resolution helper
  // ---------------------------------------------------------------------------

  /// Resolve the user email from secure storage, generating a synthetic email
  /// from the stored phone number if necessary.  Returns `null` only when
  /// neither email nor phone is stored (should not happen after login).
  static Future<String?> resolveUserEmail() async {
    const storage = FlutterSecureStorage();
    try {
      String? email = await storage.read(key: 'user_email');
      if (email != null && email.isNotEmpty) return email;

      final phone = await storage.read(key: 'phone_number');
      if (phone != null && phone.isNotEmpty) {
        email = UserIdentityService.generateSyntheticEmail(phone);
        await storage.write(key: 'user_email', value: email);
        debugPrint('[AqApiService] resolveUserEmail: generated synthetic $email');
        return email;
      }
      return null;
    } catch (e) {
      // Android: secure storage written under a different Keystore key (e.g.
      // restored from a device backup) can never be decrypted again — every
      // read throws BadPaddingException / BAD_DECRYPT. This ran every 10 s
      // from main.dart and was Tidi's top Crashlytics issue. The data is
      // unrecoverable, so clear it once; the user signs in again.
      if (isUndecryptableStorageError(e)) {
        debugPrint('[AqApiService] secure storage undecryptable — clearing: $e');
        try {
          await storage.deleteAll();
        } catch (_) {}
        return null;
      }
      rethrow;
    }
  }

  /// True for the Android Keystore mismatch errors that make every
  /// FlutterSecureStorage read fail permanently.
  static bool isUndecryptableStorageError(Object e) {
    final text = e.toString();
    return text.contains('BAD_DECRYPT') ||
        text.contains('BadPaddingException') ||
        text.contains('AEADBadTagException');
  }

  // ---------------------------------------------------------------------------
  // Deferred AQ registration (called after HomeScreen loads)
  // ---------------------------------------------------------------------------

  static Future<void>? _aqRegistrationFuture;

  /// Ensures the user exists on AQ backend. If the stored email is synthetic,
  /// first checks if a real AQ email exists for this phone. If not, registers
  /// the synthetic user on AQ. Safe to call multiple times — concurrent callers
  /// await the same Future.
  static Future<void> ensureAqRegistration() {
    _aqRegistrationFuture ??= _doAqRegistration();
    return _aqRegistrationFuture!;
  }

  static Future<void> _doAqRegistration() async {
    try {
      const storage = FlutterSecureStorage();
      final email = await storage.read(key: 'user_email');
      final phone = await storage.read(key: 'phone_number');

      if (email == null || phone == null || phone.isEmpty) return;

      // If user already has a real email, nothing to do
      if (!UserIdentityService.isSyntheticEmail(email)) {
        debugPrint('[AQ] Real email present, skipping AQ registration');
        return;
      }

      // First check if Tidi backend has a real email (e.g. set by admin)
      final tidiEmail = await _fetchTidiUserEmail(storage);
      if (tidiEmail != null &&
          tidiEmail.isNotEmpty &&
          !UserIdentityService.isSyntheticEmail(tidiEmail)) {
        await storage.write(key: 'user_email', value: tidiEmail);
        debugPrint('[AQ] Found real email from Tidi backend: $tidiEmail');
        return;
      }

      // Try to find an existing AQ user by phone
      final existingEmail = await instance.findEmailByPhone(phone);
      if (existingEmail != null && existingEmail.isNotEmpty) {
        await storage.write(key: 'user_email', value: existingEmail);
        debugPrint('[AQ] Found real AQ email by phone: $existingEmail');
        return;
      }

      // Register synthetic user on AQ so subscriptions/lookups work
      final firstName = await storage.read(key: 'first_name') ?? '';
      final lastName = await storage.read(key: 'last_name') ?? '';
      final userName = '$firstName $lastName'.trim();
      await instance
          .registerOrUpdateUser(
            email: email,
            phone: phone,
            name: userName.isNotEmpty ? userName : null,
          )
          .timeout(const Duration(seconds: 10));
      debugPrint('[AQ] Registered synthetic user on AQ');
    } catch (e) {
      debugPrint('[AQ] ensureAqRegistration failed (non-blocking): $e');
    }
  }

  /// Fetch the user's email from the Tidi backend (GET /api/user).
  /// Returns the email if set by admin or user, or null.
  static Future<String?> _fetchTidiUserEmail(
    FlutterSecureStorage storage,
  ) async {
    try {
      final token = await storage.read(key: 'token');
      if (token == null || token.isEmpty) return null;

      final apiUrl = dotenv.env['API_URL'] ?? '';
      if (apiUrl.isEmpty) return null;

      final resp = await http
          .get(
            Uri.parse('${apiUrl}api/user'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body);
        final data = body['data'];
        if (data != null) {
          final email = data['email'] as String?;
          if (email != null && email.isNotEmpty) return email;
        }
      }
    } catch (e) {
      debugPrint('[AQ] _fetchTidiUserEmail failed: $e');
    }
    return null;
  }

  /// Reset the registration flag (call on logout).
  static void resetAqRegistration() {
    _aqRegistrationFuture = null;
  }

  /// Convert pricing tier name to duration in days
  // ---------------------------------------------------------------------------
  // Coupon Validation
  // ---------------------------------------------------------------------------

  /// Validate a coupon code against the AQ backend.
  /// Returns the decoded JSON response body (includes discountType, discountValue,
  /// discountedAmount on success, or message on error).
  Future<Map<String, dynamic>> validateCoupon({
    required String couponCode,
    required String planId,
    required int amount,
  }) async {
    final uri = Uri.parse('${baseUrl}api/offers/coupon-check').replace(
      queryParameters: {
        'couponCode': couponCode,
        'planId': planId,
        'amount': amount.toString(),
      },
    );
    final response = await http
        .get(uri, headers: _headers())
        .timeout(const Duration(seconds: 10));
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static int _tierToDays(String tier) {
    switch (tier.toLowerCase()) {
      case 'monthly':
        return 30;
      case 'quarterly':
        return 90;
      case 'half_yearly':
      case 'halfyearly':
        return 180;
      case 'yearly':
        return 365;
      case 'onetime':
      case 'one_time':
        return 365;
      default:
        return 30;
    }
  }

  // ---------------------------------------------------------------------------
  // MITC (Most Important Terms and Conditions) — WhatsApp OTP consent
  // ---------------------------------------------------------------------------
  // tidi signs MITC by WhatsApp OTP (advisor_config.mitc_signature_mode =
  // whatsapp_otp). The consent is keyed `tidi:<email>:global` at the
  // AlphaQuark consent service, with `email` = this app's AlphaQuark identity
  // (AqApiService.userEmail: account email or the synthetic phone address),
  // the same email the app-session token carries. Routes:
  // aq_backend_github Routes/Mitc/MitcRouter.js /consent/guest/{start,status}.

  /// Starts a consent request; the service sends the signing link on WhatsApp
  /// and returns `{request_id, sign_url}`.
  Future<http.Response> startMitcConsent({
    required String email,
    required String name,
    required String phone,
  }) async {
    return http
        .post(
          Uri.parse('${baseUrl}api/mitc/consent/guest/start'),
          headers: _headers(),
          body: jsonEncode({'email': email, 'name': name, 'phone': phone}),
        )
        .timeout(const Duration(seconds: 20));
  }

  /// `{completed: bool}` for a request this app started.
  Future<http.Response> getMitcConsentStatus({
    required String email,
    required String requestId,
  }) async {
    final uri = Uri.parse('${baseUrl}api/mitc/consent/guest/status').replace(
      queryParameters: {'email': email, 'request_id': requestId},
    );
    return http.get(uri, headers: _headers()).timeout(const Duration(seconds: 15));
  }
}
