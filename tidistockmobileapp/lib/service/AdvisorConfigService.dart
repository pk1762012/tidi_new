import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'AqApiService.dart';

/// Remote per-advisor feature-flag + app-version-gate service.
///
/// Wraps two Node backend endpoints:
///   - `GET /api/admin/frontend-config` — feature flags (today: the
///     rebalance-plan-freeze pilot flags `rebalanceFreezePlan` /
///     `repairFreezePlan`; see docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md
///     "Rebalance Plan Freeze").
///   - `GET /api/app-advisor/get?appSubdomain=<tidi>` — the backend-driven
///     update gate (latestAppVersion*/minAppVersion*/forceUpdate/
///     iosAppStoreId), consumed by UpdateCheckService (docs/ARCHITECTURE.md
///     "Backend-driven update gate").
///
/// FAIL-OPEN CONTRACT (do not weaken): every getter below defaults to the
/// safe / legacy value whenever the corresponding fetch has not yet
/// succeeded — a network error, a non-200, or a missing key must NEVER
/// silently turn on a money-moving feature (rebalanceFreezePlan,
/// repairFreezePlan) and must never make the update-gate MORE aggressive
/// than the compile-time fallback (AppConfig.forceUpdate). Both booleans
/// are gated with a strict `== true` check for exactly this reason.
class AdvisorConfigService {
  AdvisorConfigService._();
  static final AdvisorConfigService instance = AdvisorConfigService._();

  bool _loaded = false;

  /// True once at least one load attempt (success or failure) has
  /// completed. Does NOT imply the fetch succeeded — check the individual
  /// getters / [hasAppVersionConfig] for that.
  bool get isLoaded => _loaded;

  // ---------------------------------------------------------------------
  // /api/admin/frontend-config — feature flags
  // ---------------------------------------------------------------------

  bool _rebalanceFreezePlan = false;
  bool _repairFreezePlan = false;

  /// Rebalance plan freeze pilot (default OFF; a missing/failed fetch
  /// must never enable it).
  bool get rebalanceFreezePlan => _rebalanceFreezePlan;

  /// Frozen REPAIR-attempt pilot (default OFF; independent of
  /// [rebalanceFreezePlan]).
  bool get repairFreezePlan => _repairFreezePlan;

  // ---------------------------------------------------------------------
  // /api/app-advisor/get — app-version gate
  // ---------------------------------------------------------------------

  String? _latestAppVersion;
  String? _latestAppVersionAndroid;
  String? _latestAppVersionIos;
  String? _minAppVersion;
  String? _minAppVersionAndroid;
  String? _minAppVersionIos;
  bool? _forceUpdate; // null = unknown — caller falls back to AppConfig.forceUpdate
  String? _iosAppStoreId;

  String? get latestAppVersion => _latestAppVersion;
  String? get latestAppVersionAndroid => _latestAppVersionAndroid;
  String? get latestAppVersionIos => _latestAppVersionIos;
  String? get minAppVersion => _minAppVersion;
  String? get minAppVersionAndroid => _minAppVersionAndroid;
  String? get minAppVersionIos => _minAppVersionIos;
  bool? get forceUpdate => _forceUpdate;
  String? get iosAppStoreId => _iosAppStoreId;

  /// True once the app-advisor fetch has returned at least one version
  /// field. [UpdateCheckService] uses this to decide whether backend
  /// config is authoritative or whether to fall back to the legacy
  /// store-scrape + compile-time [AppConfig.forceUpdate] behavior.
  bool get hasAppVersionConfig =>
      _latestAppVersion != null ||
      _latestAppVersionAndroid != null ||
      _latestAppVersionIos != null;

  /// Fetches both endpoints (in parallel) if not already loaded. Safe to
  /// call repeatedly — subsequent calls are no-ops until [refresh] is
  /// called. Never throws.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await refresh();
  }

  /// Forces a fresh fetch of both endpoints. Never throws — each fetch is
  /// independently try/caught so one endpoint failing does not affect the
  /// other's already-loaded values.
  Future<void> refresh() async {
    await Future.wait([
      _loadFrontendConfig(),
      _loadAppAdvisorConfig(),
    ]);
    _loaded = true;
  }

  Future<void> _loadFrontendConfig() async {
    try {
      final resp = await AqApiService.instance.getFrontendConfig();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        debugPrint('[AdvisorConfigService] frontend-config HTTP ${resp.statusCode} — keeping defaults');
        return;
      }
      final decoded = jsonDecode(resp.body);
      final data = _unwrapData(decoded);
      _rebalanceFreezePlan = data['rebalanceFreezePlan'] == true;
      _repairFreezePlan = data['repairFreezePlan'] == true;
      debugPrint('[AdvisorConfigService] frontend-config loaded: '
          'rebalanceFreezePlan=$_rebalanceFreezePlan repairFreezePlan=$_repairFreezePlan');
    } catch (e) {
      debugPrint('[AdvisorConfigService] frontend-config fetch failed (fail-open, flags stay false): $e');
      // Fail open: do NOT flip the flags — leave the safe defaults (or the
      // last known-good values from a prior successful fetch) untouched.
    }
  }

  Future<void> _loadAppAdvisorConfig() async {
    try {
      final resp = await AqApiService.instance.getAppAdvisorConfig();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        debugPrint('[AdvisorConfigService] app-advisor/get HTTP ${resp.statusCode} — keeping defaults');
        return;
      }
      final decoded = jsonDecode(resp.body);
      final data = _unwrapData(decoded);
      _latestAppVersion = _str(data['latestAppVersion']);
      _latestAppVersionAndroid = _str(data['latestAppVersionAndroid']);
      _latestAppVersionIos = _str(data['latestAppVersionIos']);
      _minAppVersion = _str(data['minAppVersion']);
      _minAppVersionAndroid = _str(data['minAppVersionAndroid']);
      _minAppVersionIos = _str(data['minAppVersionIos']);
      _iosAppStoreId = _str(data['iosAppStoreId']);
      if (data['forceUpdate'] is bool) {
        _forceUpdate = data['forceUpdate'] as bool;
      }
      debugPrint('[AdvisorConfigService] app-advisor/get loaded: '
          'latest=$_latestAppVersion(android=$_latestAppVersionAndroid,ios=$_latestAppVersionIos) '
          'min=$_minAppVersion(android=$_minAppVersionAndroid,ios=$_minAppVersionIos) '
          'forceUpdate=$_forceUpdate iosAppStoreId=$_iosAppStoreId');
    } catch (e) {
      debugPrint('[AdvisorConfigService] app-advisor/get fetch failed (fail-open): $e');
    }
  }

  /// Both endpoints wrap their payload as `{ data: {...} }` (frontend-config
  /// also adds a sibling `success: true`). Unwrap defensively so either a
  /// nested or (hypothetically) flat response shape still parses.
  Map<String, dynamic> _unwrapData(dynamic decoded) {
    if (decoded is Map && decoded['data'] is Map) {
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return <String, dynamic>{};
  }

  String? _str(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }
}
