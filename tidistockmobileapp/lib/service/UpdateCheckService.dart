import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tidistockmobileapp/config/app_config.dart';
import 'package:tidistockmobileapp/service/AdvisorConfigService.dart';

class UpdateCheckResult {
  final bool updateAvailable;
  final String? storeUrl;

  /// Whether the update sheet is non-dismissible. Backend-driven checks
  /// compute this from `forceUpdate`/`minAppVersion*`; the legacy
  /// store-scrape fallback uses the compile-time [AppConfig.forceUpdate].
  final bool isMandatory;

  const UpdateCheckResult({
    required this.updateAvailable,
    this.storeUrl,
    this.isMandatory = true,
  });

  static const noUpdate = UpdateCheckResult(updateAvailable: false);
}

class UpdateCheckService {
  static const String _bundleId = 'com.tidi.tidistockmobileapp';

  /// Returns whether an update is available and the store URL to open.
  /// Never throws — returns [UpdateCheckResult.noUpdate] on any error.
  ///
  /// Backend-driven gate (docs/ARCHITECTURE.md "Backend-driven update
  /// gate"): when [AdvisorConfigService] has successfully loaded
  /// `GET /api/app-advisor/get` version fields, those are AUTHORITATIVE —
  /// platform-specific `latestAppVersion*`/`minAppVersion*`/`forceUpdate`/
  /// `iosAppStoreId`. If that config is unavailable (fetch failed / not
  /// loaded yet / no version fields present), this falls back to the
  /// original behavior byte-for-byte: Play Core `InAppUpdate` on Android,
  /// an iTunes lookup scrape on iOS, gated by the compile-time
  /// [AppConfig.forceUpdate].
  static Future<UpdateCheckResult> checkForUpdate() async {
    try {
      final cfg = AdvisorConfigService.instance;
      if (cfg.hasAppVersionConfig) {
        final backendResult = await _checkBackendConfig(cfg);
        if (backendResult != null) return backendResult;
      }
      if (Platform.isAndroid) {
        return await _checkAndroid();
      } else if (Platform.isIOS) {
        return await _checkIOS();
      }
    } catch (e) {
      debugPrint('[UpdateCheck] Error: $e');
    }
    return UpdateCheckResult.noUpdate;
  }

  /// Backend-driven check. Returns null (meaning "fall back to legacy
  /// store-scrape") when the config doesn't give us enough to act on
  /// (no platform-resolved latest version, or — on iOS — no App Store id
  /// to deep-link to).
  static Future<UpdateCheckResult?> _checkBackendConfig(
      AdvisorConfigService cfg) async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version;

    final latest = Platform.isIOS
        ? (cfg.latestAppVersionIos ?? cfg.latestAppVersion)
        : (cfg.latestAppVersionAndroid ?? cfg.latestAppVersion);
    if (latest == null) return null;

    final minVersion = Platform.isIOS
        ? (cfg.minAppVersionIos ?? cfg.minAppVersion)
        : (cfg.minAppVersionAndroid ?? cfg.minAppVersion);

    final decision = decide(
      current: currentVersion,
      latest: latest,
      min: minVersion,
      forceUpdate: cfg.forceUpdate,
    );
    if (!decision.updateAvailable) return UpdateCheckResult.noUpdate;

    final String? storeUrl = Platform.isIOS
        ? (cfg.iosAppStoreId != null
            ? 'https://apps.apple.com/app/id${cfg.iosAppStoreId}'
            : null)
        : 'https://play.google.com/store/apps/details?id=$_bundleId';
    if (storeUrl == null) {
      // No App Store id configured yet — can't deep-link. Fall back to the
      // legacy iTunes-lookup path rather than showing a dead "Update Now".
      return null;
    }

    debugPrint('[UpdateCheck] backend-driven: current=$currentVersion latest=$latest '
        'min=$minVersion mandatory=${decision.isMandatory}');

    return UpdateCheckResult(
      updateAvailable: true,
      storeUrl: storeUrl,
      isMandatory: decision.isMandatory,
    );
  }

  /// Pure version decision for the backend-driven gate.
  ///
  /// An update is available when the installed build is below `latest` OR
  /// below `min` (a stale `latest` must never hide a floor). It is mandatory
  /// below `min`; with no `min`, mandatory unless the backend sets
  /// `forceUpdate: false` (mirrors Alphab2bapp's `forceUpdate !== false`).
  @visibleForTesting
  static ({bool updateAvailable, bool isMandatory}) decide({
    required String current,
    required String latest,
    String? min,
    bool? forceUpdate,
  }) {
    final belowMin = min != null && _isNewerVersion(min, current);
    final available = belowMin || _isNewerVersion(latest, current);
    if (!available) return (updateAvailable: false, isMandatory: false);
    final mandatory = min != null ? belowMin : forceUpdate != false;
    return (updateAvailable: true, isMandatory: mandatory);
  }

  static Future<UpdateCheckResult> _checkAndroid() async {
    final info = await InAppUpdate.checkForUpdate();
    if (info.updateAvailability == UpdateAvailability.updateAvailable) {
      return UpdateCheckResult(
        updateAvailable: true,
        storeUrl: 'https://play.google.com/store/apps/details?id=$_bundleId',
        isMandatory: AppConfig.forceUpdate,
      );
    }
    return UpdateCheckResult.noUpdate;
  }

  static Future<UpdateCheckResult> _checkIOS() async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version;

    final response = await http
        .get(Uri.parse('https://itunes.apple.com/lookup?bundleId=$_bundleId'))
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) return UpdateCheckResult.noUpdate;

    final data = jsonDecode(response.body);
    final results = data['results'] as List?;
    if (results == null || results.isEmpty) return UpdateCheckResult.noUpdate;

    final storeVersion = results[0]['version'] as String?;
    final storeUrl = results[0]['trackViewUrl'] as String?;

    if (storeVersion == null || storeUrl == null) {
      return UpdateCheckResult.noUpdate;
    }

    if (_isNewerVersion(storeVersion, currentVersion)) {
      return UpdateCheckResult(
        updateAvailable: true,
        storeUrl: storeUrl,
        isMandatory: AppConfig.forceUpdate,
      );
    }

    return UpdateCheckResult.noUpdate;
  }

  /// Returns true if [store] is a newer version than [current].
  static bool _isNewerVersion(String store, String current) {
    final storeParts = store.split('.').map(int.tryParse).toList();
    final currentParts = current.split('.').map(int.tryParse).toList();

    for (int i = 0; i < storeParts.length; i++) {
      final s = storeParts[i] ?? 0;
      final c = (i < currentParts.length) ? (currentParts[i] ?? 0) : 0;
      if (s > c) return true;
      if (s < c) return false;
    }
    return false;
  }
}
