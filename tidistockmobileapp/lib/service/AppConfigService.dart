import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

/// Abstract key-value store used by [AppConfigService] so production uses Hive
/// while unit tests can inject an in-memory store with zero disk I/O.
abstract class AppConfigStore {
  Future<void> init();
  String? getString(String key);
  Future<void> putString(String key, String value);
  Future<void> delete(String key);
}

class HiveAppConfigStore implements AppConfigStore {
  static const String _boxName = 'tidi_app_config_v1';
  Box<dynamic>? _box;

  @override
  Future<void> init() async {
    if (_box != null && _box!.isOpen) return;
    try {
      if (!Hive.isBoxOpen(_boxName)) {
        _box = await Hive.openBox<dynamic>(_boxName);
      } else {
        _box = Hive.box<dynamic>(_boxName);
      }
    } catch (e) {
      debugPrint('[AppConfigStore] Hive openBox failed (using memory fallback): $e');
    }
  }

  final Map<String, String> _fallback = {};

  @override
  String? getString(String key) {
    final box = _box;
    if (box != null && box.isOpen) {
      final v = box.get(key);
      return v?.toString();
    }
    return _fallback[key];
  }

  @override
  Future<void> putString(String key, String value) async {
    _fallback[key] = value;
    final box = _box;
    if (box != null && box.isOpen) {
      await box.put(key, value);
    }
  }

  @override
  Future<void> delete(String key) async {
    _fallback.remove(key);
    final box = _box;
    if (box != null && box.isOpen) {
      await box.delete(key);
    }
  }
}

/// Simple in-memory store for unit tests.
class MemoryAppConfigStore implements AppConfigStore {
  final Map<String, String> data = {};

  @override
  Future<void> init() async {}

  @override
  String? getString(String key) => data[key];

  @override
  Future<void> putString(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

// =============================================================================
// Data Models
// =============================================================================

String _pickLocalized(String lang, String en, String? kn) {
  if (lang == 'kn' && kn != null && kn.trim().isNotEmpty) {
    return kn.trim();
  }
  return en;
}

Map<String, dynamic> _unwrapMap(dynamic decoded) {
  if (decoded is Map && decoded['data'] is Map) {
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }
  if (decoded is Map) {
    return Map<String, dynamic>.from(decoded);
  }
  return <String, dynamic>{};
}

List<dynamic> _unwrapList(dynamic decoded, [String? nestedKey]) {
  if (decoded is List) return decoded;
  if (decoded is Map) {
    if (nestedKey != null && decoded[nestedKey] is List) {
      return decoded[nestedKey] as List<dynamic>;
    }
    if (decoded['data'] is List) return decoded['data'] as List<dynamic>;
    if (decoded['data'] is Map) {
      final inner = decoded['data'] as Map;
      if (nestedKey != null && inner[nestedKey] is List) {
        return inner[nestedKey] as List<dynamic>;
      }
      if (inner['items'] is List) return inner['items'] as List<dynamic>;
      if (inner['scans'] is List) return inner['scans'] as List<dynamic>;
      if (inner['cards'] is List) return inner['cards'] as List<dynamic>;
    }
    if (decoded['items'] is List) return decoded['items'] as List<dynamic>;
  }
  return const [];
}

String _str(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = v.toString().trim();
  return s.isEmpty ? fallback : s;
}

String? _optStr(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

int _intVal(dynamic v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? fallback;
  return fallback;
}

double? _optDouble(dynamic v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

bool _boolVal(dynamic v, bool fallback) {
  if (v is bool) return v;
  if (v is String) {
    final lower = v.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  if (v is num) return v != 0;
  return fallback;
}

class AppBannerConfig {
  final String id;
  final String imageUrl;
  final String titleEn;
  final String? titleKn;
  final String subtitleEn;
  final String? subtitleKn;
  final String ctaLabelEn;
  final String? ctaLabelKn;
  final String actionType;
  final String? actionTarget;
  final String? couponCode;
  final int priority;

  const AppBannerConfig({
    required this.id,
    required this.imageUrl,
    this.titleEn = '',
    this.titleKn,
    this.subtitleEn = '',
    this.subtitleKn,
    this.ctaLabelEn = '',
    this.ctaLabelKn,
    this.actionType = 'none',
    this.actionTarget,
    this.couponCode,
    this.priority = 0,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String subtitleFor(String lang) => _pickLocalized(lang, subtitleEn, subtitleKn);
  String ctaLabelFor(String lang) => _pickLocalized(lang, ctaLabelEn, ctaLabelKn);

  factory AppBannerConfig.fromJson(Map<String, dynamic> json) {
    return AppBannerConfig(
      id: _str(json['id'] ?? json['_id'], 'banner_${json.hashCode}'),
      imageUrl: _str(json['imageUrl'] ?? json['image_url'] ?? json['image']),
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title']),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']),
      subtitleEn: _str(json['subtitleEn'] ?? json['subtitle_en'] ?? json['subtitle']),
      subtitleKn: _optStr(json['subtitleKn'] ?? json['subtitle_kn']),
      ctaLabelEn: _str(json['ctaLabelEn'] ?? json['cta_label_en'] ?? json['ctaLabel']),
      ctaLabelKn: _optStr(json['ctaLabelKn'] ?? json['cta_label_kn']),
      actionType: _str(json['actionType'] ?? json['action_type'] ?? json['route'], 'none'),
      actionTarget: _optStr(json['actionTarget'] ?? json['action_target'] ?? json['url']),
      couponCode: _optStr(json['couponCode'] ?? json['coupon_code']),
      priority: _intVal(json['priority'], 0),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'imageUrl': imageUrl,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'subtitleEn': subtitleEn,
        'subtitleKn': subtitleKn,
        'ctaLabelEn': ctaLabelEn,
        'ctaLabelKn': ctaLabelKn,
        'actionType': actionType,
        'actionTarget': actionTarget,
        'couponCode': couponCode,
        'priority': priority,
      };
}

class HomeSectionConfig {
  final String key;
  final bool visible;
  final int order;

  const HomeSectionConfig({
    required this.key,
    this.visible = true,
    required this.order,
  });

  factory HomeSectionConfig.fromJson(Map<String, dynamic> json, int fallbackOrder) {
    return HomeSectionConfig(
      key: _str(json['key'] ?? json['id'] ?? json['name']),
      visible: _boolVal(json['visible'] ?? json['enabled'], true),
      order: _intVal(json['order'] ?? json['position'], fallbackOrder),
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'visible': visible,
        'order': order,
      };
}

class HomeFeatureFlags {
  final bool showIpo;
  final bool showStrategyBuilder;
  final bool showMorningBriefing;
  final bool showFundamentalScans;
  final bool showAdvisoryTeasers;
  final bool showLanguageToggle;
  final bool showPromoOverlays;
  final bool showInsightShare;
  final bool enablePipVideo;

  const HomeFeatureFlags({
    this.showIpo = true,
    this.showStrategyBuilder = false,
    this.showMorningBriefing = true,
    this.showFundamentalScans = true,
    this.showAdvisoryTeasers = true,
    this.showLanguageToggle = true,
    this.showPromoOverlays = true,
    this.showInsightShare = true,
    this.enablePipVideo = true,
  });

  factory HomeFeatureFlags.fromJson(Map<String, dynamic> json) {
    final hideIpo = _boolVal(json['hideIpo'] ?? json['hide_ipo'], false);
    final hideStrategyBuilder = _boolVal(
      json['hideStrategyBuilder'] ?? json['hide_strategy_builder'],
      false,
    );
    return HomeFeatureFlags(
      showIpo: json.containsKey('showIpo') || json.containsKey('show_ipo')
          ? _boolVal(json['showIpo'] ?? json['show_ipo'], true)
          : !hideIpo,
      showStrategyBuilder:
          json.containsKey('showStrategyBuilder') || json.containsKey('show_strategy_builder')
              ? _boolVal(json['showStrategyBuilder'] ?? json['show_strategy_builder'], false)
              : !hideStrategyBuilder && false,
      showMorningBriefing: _boolVal(
        json['showMorningBriefing'] ?? json['show_morning_briefing'],
        true,
      ),
      showFundamentalScans: _boolVal(
        json['showFundamentalScans'] ?? json['show_fundamental_scans'],
        true,
      ),
      showAdvisoryTeasers: _boolVal(
        json['showAdvisoryTeasers'] ?? json['show_advisory_teasers'],
        true,
      ),
      showLanguageToggle: _boolVal(
        json['showLanguageToggle'] ?? json['show_language_toggle'],
        true,
      ),
      showPromoOverlays: _boolVal(
        json['showPromoOverlays'] ?? json['show_promo_overlays'],
        true,
      ),
      showInsightShare: _boolVal(
        json['showInsightShare'] ?? json['show_insight_share'],
        true,
      ),
      enablePipVideo: _boolVal(
        json['enablePipVideo'] ?? json['enable_pip_video'],
        true,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'showIpo': showIpo,
        'showStrategyBuilder': showStrategyBuilder,
        'showMorningBriefing': showMorningBriefing,
        'showFundamentalScans': showFundamentalScans,
        'showAdvisoryTeasers': showAdvisoryTeasers,
        'showLanguageToggle': showLanguageToggle,
        'showPromoOverlays': showPromoOverlays,
        'showInsightShare': showInsightShare,
        'enablePipVideo': enablePipVideo,
      };
}

class BriefingEntitlementConfig {
  final int freeTrialDays;
  final int previewCutoffSec;
  final String upgradeHeadlineEn;
  final String upgradeHeadlineKn;

  const BriefingEntitlementConfig({
    this.freeTrialDays = 3,
    this.previewCutoffSec = 30,
    this.upgradeHeadlineEn = 'Your 3-day free briefing preview has ended. Unlock full daily voice notes with TIDI Pro.',
    this.upgradeHeadlineKn = 'ನಿಮ್ಮ 3-ದಿನದ ಉಚಿತ ಬ್ರೀಫಿಂಗ್ ಪೂರ್ವವೀಕ್ಷಣೆ ಮುಗಿದಿದೆ. ಪೂರ್ಣ ದೈನಂದಿನ ವಾಯ್ಸ್ ನೋಟ್‌ಗಳಿಗಾಗಿ TIDI Pro ಅನ್‌ಲಾಕ್ ಮಾಡಿ.',
  });

  String headlineFor(String lang) =>
      _pickLocalized(lang, upgradeHeadlineEn, upgradeHeadlineKn);

  factory BriefingEntitlementConfig.fromJson(Map<String, dynamic> json) {
    return BriefingEntitlementConfig(
      freeTrialDays: _intVal(
        json['freeTrialDays'] ?? json['free_trial_days'] ?? json['trialDays'],
        3,
      ),
      previewCutoffSec: _intVal(
        json['previewCutoffSec'] ?? json['preview_cutoff_sec'] ?? json['cutoffSec'],
        30,
      ),
      upgradeHeadlineEn: _str(
        json['upgradeHeadlineEn'] ?? json['upgrade_headline_en'],
        'Your 3-day free briefing preview has ended. Unlock full daily voice notes with TIDI Pro.',
      ),
      upgradeHeadlineKn: _str(
        json['upgradeHeadlineKn'] ?? json['upgrade_headline_kn'],
        'ನಿಮ್ಮ 3-ದಿನದ ಉಚಿತ ಬ್ರೀಫಿಂಗ್ ಪೂರ್ವವೀಕ್ಷಣೆ ಮುಗಿದಿದೆ. ಪೂರ್ಣ ದೈನಂದಿನ ವಾಯ್ಸ್ ನೋಟ್‌ಗಳಿಗಾಗಿ TIDI Pro ಅನ್‌ಲಾಕ್ ಮಾಡಿ.',
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'freeTrialDays': freeTrialDays,
        'previewCutoffSec': previewCutoffSec,
        'upgradeHeadlineEn': upgradeHeadlineEn,
        'upgradeHeadlineKn': upgradeHeadlineKn,
      };
}

class BriefingAccessDecision {
  final bool fullAccess;
  final bool isFreeTrialWindow;
  final int trialDaysRemaining;
  final int? cutoffSec;

  const BriefingAccessDecision({
    required this.fullAccess,
    required this.isFreeTrialWindow,
    required this.trialDaysRemaining,
    required this.cutoffSec,
  });
}

class PromoOverlayConfig {
  final String id;
  final String titleEn;
  final String? titleKn;
  final String bodyEn;
  final String? bodyKn;
  final String badgeEn;
  final String? badgeKn;
  final String ctaLabelEn;
  final String? ctaLabelKn;
  final String ctaRoute;
  final String? ctaTarget;
  final String? couponCode;
  final String? imageUrl;
  final int frequencyHours;
  final bool dismissible;
  final int priority;
  final bool onlyForNonSubscribers;
  final DateTime? startsAt;
  final DateTime? endsAt;

  const PromoOverlayConfig({
    required this.id,
    required this.titleEn,
    this.titleKn,
    required this.bodyEn,
    this.bodyKn,
    this.badgeEn = 'SPECIAL OFFER',
    this.badgeKn,
    this.ctaLabelEn = 'Explore Now',
    this.ctaLabelKn,
    this.ctaRoute = 'subscription',
    this.ctaTarget,
    this.couponCode,
    this.imageUrl,
    this.frequencyHours = 24,
    this.dismissible = true,
    this.priority = 0,
    this.onlyForNonSubscribers = false,
    this.startsAt,
    this.endsAt,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String bodyFor(String lang) => _pickLocalized(lang, bodyEn, bodyKn);
  String badgeFor(String lang) => _pickLocalized(lang, badgeEn, badgeKn);
  String ctaLabelFor(String lang) => _pickLocalized(lang, ctaLabelEn, ctaLabelKn);

  factory PromoOverlayConfig.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic v) {
      if (v == null) return null;
      return DateTime.tryParse(v.toString());
    }

    return PromoOverlayConfig(
      id: _str(json['id'] ?? json['campaignId'] ?? json['campaign_id'], 'promo_${json.hashCode}'),
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title']),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']),
      bodyEn: _str(json['bodyEn'] ?? json['body_en'] ?? json['body'] ?? json['description']),
      bodyKn: _optStr(json['bodyKn'] ?? json['body_kn']),
      badgeEn: _str(json['badgeEn'] ?? json['badge_en'] ?? json['badge'], 'SPECIAL OFFER'),
      badgeKn: _optStr(json['badgeKn'] ?? json['badge_kn']),
      ctaLabelEn: _str(json['ctaLabelEn'] ?? json['cta_label_en'] ?? json['ctaLabel'], 'Explore Now'),
      ctaLabelKn: _optStr(json['ctaLabelKn'] ?? json['cta_label_kn']),
      ctaRoute: _str(json['ctaRoute'] ?? json['cta_route'] ?? json['actionType'], 'subscription'),
      ctaTarget: _optStr(json['ctaTarget'] ?? json['cta_target'] ?? json['url']),
      couponCode: _optStr(json['couponCode'] ?? json['coupon_code']),
      imageUrl: _optStr(json['imageUrl'] ?? json['image_url']),
      frequencyHours: _intVal(json['frequencyHours'] ?? json['frequency_hours'], 24),
      dismissible: _boolVal(json['dismissible'], true),
      priority: _intVal(json['priority'], 0),
      onlyForNonSubscribers: _boolVal(
        json['onlyForNonSubscribers'] ?? json['only_for_non_subscribers'],
        false,
      ),
      startsAt: parseDate(json['startsAt'] ?? json['starts_at']),
      endsAt: parseDate(json['endsAt'] ?? json['ends_at']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'bodyEn': bodyEn,
        'bodyKn': bodyKn,
        'badgeEn': badgeEn,
        'badgeKn': badgeKn,
        'ctaLabelEn': ctaLabelEn,
        'ctaLabelKn': ctaLabelKn,
        'ctaRoute': ctaRoute,
        'ctaTarget': ctaTarget,
        'couponCode': couponCode,
        'imageUrl': imageUrl,
        'frequencyHours': frequencyHours,
        'dismissible': dismissible,
        'priority': priority,
        'onlyForNonSubscribers': onlyForNonSubscribers,
        'startsAt': startsAt?.toIso8601String(),
        'endsAt': endsAt?.toIso8601String(),
      };
}

class SebiComplianceConfig {
  final String raName;
  final String sebiRegNumber;
  final String disclaimerEn;
  final String disclaimerKn;
  final String grievanceEmail;

  const SebiComplianceConfig({
    this.raName = 'TIDI Wealth (SEBI Registered Research Analyst)',
    this.sebiRegNumber = 'SEBI RA Compliance Disclosure',
    this.disclaimerEn =
        'Investment in securities market are subject to market risks. Read all the related documents carefully before investing. Registration granted by SEBI and certification from NISM in no way guarantee performance of the intermediary or provide any assurance of returns to investors.',
    this.disclaimerKn =
        'ಷೇರು ಮಾರುಕಟ್ಟೆಯಲ್ಲಿನ ಹೂಡಿಕೆಗಳು ಮಾರುಕಟ್ಟೆ ಅಪಾಯಗಳಿಗೆ ಒಳಪಟ್ಟಿರುತ್ತವೆ. ಹೂಡಿಕೆ ಮಾಡುವ ಮೊದಲು ಸಂಬಂಧಿತ ಎಲ್ಲಾ ದಾಖಲೆಗಳನ್ನು ಎಚ್ಚರಿಕೆಯಿಂದ ಓದಿ. SEBI ನೋಂದಣಿ ಮತ್ತು NISM ಪ್ರಮಾಣೀಕರಣವು ಯಾವುದೇ ಲಾಭದ ಭರವಸೆ ನೀಡುವುದಿಲ್ಲ.',
    this.grievanceEmail = 'support@tidiwealth.com',
  });

  String disclaimerFor(String lang) =>
      _pickLocalized(lang, disclaimerEn, disclaimerKn);

  factory SebiComplianceConfig.fromJson(Map<String, dynamic> json) {
    return SebiComplianceConfig(
      raName: _str(
        json['raName'] ?? json['ra_name'],
        'TIDI Wealth (SEBI Registered Research Analyst)',
      ),
      sebiRegNumber: _str(
        json['sebiRegNumber'] ?? json['sebi_reg_number'] ?? json['regNo'],
        'SEBI RA Compliance Disclosure',
      ),
      disclaimerEn: _str(
        json['disclaimerEn'] ?? json['disclaimer_en'] ?? json['disclaimer'],
        const SebiComplianceConfig().disclaimerEn,
      ),
      disclaimerKn: _str(
        json['disclaimerKn'] ?? json['disclaimer_kn'],
        const SebiComplianceConfig().disclaimerKn,
      ),
      grievanceEmail: _str(
        json['grievanceEmail'] ?? json['grievance_email'],
        'support@tidiwealth.com',
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'raName': raName,
        'sebiRegNumber': sebiRegNumber,
        'disclaimerEn': disclaimerEn,
        'disclaimerKn': disclaimerKn,
        'grievanceEmail': grievanceEmail,
      };
}

class AppRemoteConfig {
  final List<AppBannerConfig> banners;
  final List<HomeSectionConfig> sections;
  final HomeFeatureFlags features;
  final BriefingEntitlementConfig briefingEntitlement;
  final List<PromoOverlayConfig> promoOverlays;
  final SebiComplianceConfig sebiCompliance;
  final String referralBaseUrl;
  final String? featuredCourseVideoUrl;
  final String? chartOfTheDayVideoUrl;
  final bool fromServer;
  final DateTime fetchedAt;

  const AppRemoteConfig({
    required this.banners,
    required this.sections,
    required this.features,
    required this.briefingEntitlement,
    required this.promoOverlays,
    required this.sebiCompliance,
    this.referralBaseUrl = 'https://tidiwealth.com/app',
    this.featuredCourseVideoUrl,
    this.chartOfTheDayVideoUrl,
    this.fromServer = false,
    required this.fetchedAt,
  });

  static const List<HomeSectionConfig> defaultSections = [
    HomeSectionConfig(key: 'banners', visible: true, order: 1),
    HomeSectionConfig(key: 'advisory_teasers', visible: true, order: 2),
    HomeSectionConfig(key: 'morning_briefing', visible: true, order: 3),
    HomeSectionConfig(key: 'market_pulse', visible: true, order: 4),
    HomeSectionConfig(key: 'portfolio_summary', visible: true, order: 5),
    HomeSectionConfig(key: 'fundamental_scans', visible: true, order: 6),
    HomeSectionConfig(key: 'quick_tools', visible: true, order: 7),
    HomeSectionConfig(key: 'sebi_footer', visible: true, order: 8),
  ];

  factory AppRemoteConfig.defaults() {
    return AppRemoteConfig(
      banners: const [],
      sections: defaultSections,
      features: const HomeFeatureFlags(),
      briefingEntitlement: const BriefingEntitlementConfig(),
      promoOverlays: const [],
      sebiCompliance: const SebiComplianceConfig(),
      referralBaseUrl: 'https://tidiwealth.com/app',
      fromServer: false,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Returns visible section keys sorted by `order` ascending.
  List<String> orderedVisibleSectionKeys() {
    final list = sections.where((s) => s.visible && s.key.isNotEmpty).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return list.map((s) => s.key).toList();
  }

  factory AppRemoteConfig.fromJson(
    Map<String, dynamic> json, {
    bool fromServer = true,
  }) {
    final rawBanners = json['banners'];
    final banners = <AppBannerConfig>[];
    if (rawBanners is List) {
      for (final item in rawBanners) {
        if (item is Map) {
          banners.add(AppBannerConfig.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      banners.sort((a, b) => a.priority.compareTo(b.priority));
    }

    final rawSections = json['homeSections'] ?? json['home_sections'] ?? json['sections'];
    List<HomeSectionConfig> sections = List<HomeSectionConfig>.from(defaultSections);
    if (rawSections is List && rawSections.isNotEmpty) {
      final parsed = <HomeSectionConfig>[];
      for (int i = 0; i < rawSections.length; i++) {
        final item = rawSections[i];
        if (item is Map) {
          final s = HomeSectionConfig.fromJson(Map<String, dynamic>.from(item), i + 1);
          if (s.key.isNotEmpty) parsed.add(s);
        } else if (item is String && item.trim().isNotEmpty) {
          parsed.add(HomeSectionConfig(key: item.trim(), visible: true, order: i + 1));
        }
      }
      if (parsed.isNotEmpty) {
        // Always ensure sebi_footer is present at the end if server omitted it.
        if (!parsed.any((s) => s.key == 'sebi_footer')) {
          parsed.add(
            HomeSectionConfig(key: 'sebi_footer', visible: true, order: parsed.length + 100),
          );
        }
        sections = parsed;
      }
    }

    final featuresMap = json['features'] ?? json['featureFlags'] ?? json['flags'];
    final features = featuresMap is Map
        ? HomeFeatureFlags.fromJson(Map<String, dynamic>.from(featuresMap))
        : const HomeFeatureFlags();

    final entitlementMap = json['briefingEntitlement'] ??
        json['briefing_entitlement'] ??
        json['audioEntitlement'];
    final entitlement = entitlementMap is Map
        ? BriefingEntitlementConfig.fromJson(Map<String, dynamic>.from(entitlementMap))
        : const BriefingEntitlementConfig();

    final rawPromos = json['promoOverlays'] ?? json['promo_overlays'] ?? json['promos'];
    final promos = <PromoOverlayConfig>[];
    if (rawPromos is List) {
      for (final item in rawPromos) {
        if (item is Map) {
          promos.add(PromoOverlayConfig.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      promos.sort((a, b) => b.priority.compareTo(a.priority));
    }

    final sebiMap = json['sebiCompliance'] ?? json['sebi_compliance'] ?? json['compliance'];
    final sebi = sebiMap is Map
        ? SebiComplianceConfig.fromJson(Map<String, dynamic>.from(sebiMap))
        : const SebiComplianceConfig();

    return AppRemoteConfig(
      banners: banners,
      sections: sections,
      features: features,
      briefingEntitlement: entitlement,
      promoOverlays: promos,
      sebiCompliance: sebi,
      referralBaseUrl: _str(
        json['referralBaseUrl'] ?? json['referral_base_url'],
        'https://tidiwealth.com/app',
      ),
      featuredCourseVideoUrl: _optStr(
        json['featuredCourseVideoUrl'] ?? json['featured_course_video_url'],
      ),
      chartOfTheDayVideoUrl: _optStr(
        json['chartOfTheDayVideoUrl'] ?? json['chart_of_the_day_video_url'],
      ),
      fromServer: fromServer,
      fetchedAt: DateTime.tryParse(_str(json['fetchedAt'])) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'banners': banners.map((b) => b.toJson()).toList(),
        'sections': sections.map((s) => s.toJson()).toList(),
        'features': features.toJson(),
        'briefingEntitlement': briefingEntitlement.toJson(),
        'promoOverlays': promoOverlays.map((p) => p.toJson()).toList(),
        'sebiCompliance': sebiCompliance.toJson(),
        'referralBaseUrl': referralBaseUrl,
        'featuredCourseVideoUrl': featuredCourseVideoUrl,
        'chartOfTheDayVideoUrl': chartOfTheDayVideoUrl,
        'fetchedAt': fetchedAt.toIso8601String(),
      };
}

class MorningBriefing {
  final String id;
  final String titleEn;
  final String? titleKn;
  final String summaryEn;
  final String? summaryKn;
  final String speaker;
  final DateTime? publishedAt;
  final int durationSec;
  final String? audioUrl;
  final String? audioUrlEn;
  final String? audioUrlKn;
  final String clipType; // 'morning_note' | 'why_i_picked'
  final String? symbol;
  final String niftyMood;
  final String? videoUrl;
  final String? thumbnailUrl;

  const MorningBriefing({
    required this.id,
    required this.titleEn,
    this.titleKn,
    this.summaryEn = '',
    this.summaryKn,
    this.speaker = 'Manoj Kumar • TIDI Wealth',
    this.publishedAt,
    this.durationSec = 180,
    this.audioUrl,
    this.audioUrlEn,
    this.audioUrlKn,
    this.clipType = 'morning_note',
    this.symbol,
    this.niftyMood = 'neutral',
    this.videoUrl,
    this.thumbnailUrl,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String summaryFor(String lang) => _pickLocalized(lang, summaryEn, summaryKn);

  String? audioUrlFor(String lang) {
    if (lang == 'kn' && audioUrlKn != null && audioUrlKn!.isNotEmpty) {
      return audioUrlKn;
    }
    if (audioUrlEn != null && audioUrlEn!.isNotEmpty) return audioUrlEn;
    if (audioUrl != null && audioUrl!.isNotEmpty) return audioUrl;
    return audioUrlKn;
  }

  factory MorningBriefing.fromJson(Map<String, dynamic> json) {
    return MorningBriefing(
      id: _str(json['id'] ?? json['_id'], 'briefing_latest'),
      titleEn: _str(
        json['titleEn'] ?? json['title_en'] ?? json['title'],
        '8:30 AM Morning Market Briefing',
      ),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']),
      summaryEn: _str(json['summaryEn'] ?? json['summary_en'] ?? json['summary'] ?? json['description']),
      summaryKn: _optStr(json['summaryKn'] ?? json['summary_kn']),
      speaker: _str(json['speaker'] ?? json['author'], 'Manoj Kumar • TIDI Wealth'),
      publishedAt: DateTime.tryParse(_str(json['publishedAt'] ?? json['published_at'] ?? json['createdAt'])),
      durationSec: _intVal(json['durationSec'] ?? json['duration_sec'] ?? json['duration'], 180),
      audioUrl: _optStr(json['audioUrl'] ?? json['audio_url']),
      audioUrlEn: _optStr(json['audioUrlEn'] ?? json['audio_url_en']),
      audioUrlKn: _optStr(json['audioUrlKn'] ?? json['audio_url_kn']),
      clipType: _str(json['clipType'] ?? json['clip_type'], 'morning_note'),
      symbol: _optStr(json['symbol']),
      niftyMood: _str(json['niftyMood'] ?? json['nifty_mood'], 'neutral').toLowerCase(),
      videoUrl: _optStr(json['videoUrl'] ?? json['video_url']),
      thumbnailUrl: _optStr(json['thumbnailUrl'] ?? json['thumbnail_url']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'summaryEn': summaryEn,
        'summaryKn': summaryKn,
        'speaker': speaker,
        'publishedAt': publishedAt?.toIso8601String(),
        'durationSec': durationSec,
        'audioUrl': audioUrl,
        'audioUrlEn': audioUrlEn,
        'audioUrlKn': audioUrlKn,
        'clipType': clipType,
        'symbol': symbol,
        'niftyMood': niftyMood,
        'videoUrl': videoUrl,
        'thumbnailUrl': thumbnailUrl,
      };
}

class InsightCardItem {
  final String id;
  final String category;
  final String titleEn;
  final String? titleKn;
  final String bodyEn;
  final String? bodyKn;
  final String takeawayEn;
  final String? takeawayKn;
  final String? metricLabel;
  final String? metricValue;
  final DateTime? publishedAt;
  final String? shareUrl;
  final String? disclaimerEn;
  final String? disclaimerKn;
  final bool containsPaidPick;

  const InsightCardItem({
    required this.id,
    this.category = 'MARKET INSIGHT',
    required this.titleEn,
    this.titleKn,
    required this.bodyEn,
    this.bodyKn,
    this.takeawayEn = '',
    this.takeawayKn,
    this.metricLabel,
    this.metricValue,
    this.publishedAt,
    this.shareUrl,
    this.disclaimerEn,
    this.disclaimerKn,
    this.containsPaidPick = false,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String bodyFor(String lang) => _pickLocalized(lang, bodyEn, bodyKn);
  String takeawayFor(String lang) => _pickLocalized(lang, takeawayEn, takeawayKn);

  factory InsightCardItem.fallback() {
    return InsightCardItem(
      id: 'daily_discipline_card',
      category: 'MARKET DISCIPLINE',
      titleEn: 'Stay Systematic Through Market Noise',
      titleKn: 'ಮಾರುಕಟ್ಟೆಯ ಗದ್ದಲದ ನಡುವೆ ಶಿಸ್ತಿನಿಂದ ಹೂಡಿಕೆ ಮಾಡಿ',
      bodyEn:
          'Quality earnings growth, disciplined allocation, and periodic rebalancing compound wealth far more reliably than chasing short-term headlines.',
      bodyKn:
          'ಗುಣಮಟ್ಟದ ಆದಾಯದ ಬೆಳವಣಿಗೆ, ಶಿಸ್ತಿನ ಹಂಚಿಕೆ ಮತ್ತು ನಿಯಮಿತ ಮರುಸಮತೋಲನವು ದೀರ್ಘಾವಧಿಯ ಸಂಪತ್ತು ನಿರ್ಮಾಣಕ್ಕೆ ಅತ್ಯಂತ ವಿಶ್ವಾಸಾರ್ಹ ಮಾರ್ಗವಾಗಿದೆ.',
      takeawayEn: 'Review your allocation before reacting to daily volatility.',
      takeawayKn: 'ದೈನಂದಿನ ಏರಿಳಿತಗಳಿಗೆ ಪ್ರತಿಕ್ರಿಯಿಸುವ ಮೊದಲು ನಿಮ್ಮ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ಪರಿಶೀಲಿಸಿ.',
      metricLabel: 'TIDI Approach',
      metricValue: 'Research-First',
      publishedAt: DateTime.now(),
      containsPaidPick: false,
    );
  }

  factory InsightCardItem.fromJson(Map<String, dynamic> json) {
    return InsightCardItem(
      id: _str(json['id'] ?? json['_id'], 'insight_${json.hashCode}'),
      category: _str(json['category'] ?? json['tag'], 'MARKET INSIGHT'),
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title']),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']),
      bodyEn: _str(json['bodyEn'] ?? json['body_en'] ?? json['body'] ?? json['summary']),
      bodyKn: _optStr(json['bodyKn'] ?? json['body_kn']),
      takeawayEn: _str(json['takeawayEn'] ?? json['takeaway_en'] ?? json['takeaway']),
      takeawayKn: _optStr(json['takeawayKn'] ?? json['takeaway_kn']),
      metricLabel: _optStr(json['metricLabel'] ?? json['metric_label']),
      metricValue: _optStr(json['metricValue'] ?? json['metric_value']),
      publishedAt: DateTime.tryParse(_str(json['publishedAt'] ?? json['published_at'] ?? json['createdAt'])),
      shareUrl: _optStr(json['shareUrl'] ?? json['share_url']),
      disclaimerEn: _optStr(json['disclaimerEn'] ?? json['disclaimer_en']),
      disclaimerKn: _optStr(json['disclaimerKn'] ?? json['disclaimer_kn']),
      containsPaidPick: _boolVal(
        json['containsPaidPick'] ?? json['contains_paid_pick'] ?? json['isPaidPick'],
        false,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'bodyEn': bodyEn,
        'bodyKn': bodyKn,
        'takeawayEn': takeawayEn,
        'takeawayKn': takeawayKn,
        'metricLabel': metricLabel,
        'metricValue': metricValue,
        'publishedAt': publishedAt?.toIso8601String(),
        'shareUrl': shareUrl,
        'disclaimerEn': disclaimerEn,
        'disclaimerKn': disclaimerKn,
        'containsPaidPick': containsPaidPick,
      };
}

class FundamentalScanStock {
  final String symbol;
  final String companyName;
  final String sector;
  final bool isBankNbfc;
  final double? ltp;
  final double? changePct;
  final Map<String, String> metrics;
  final String whyQualifiedEn;
  final String? whyQualifiedKn;
  final String risksEn;
  final String? risksKn;

  const FundamentalScanStock({
    required this.symbol,
    required this.companyName,
    this.sector = '',
    this.isBankNbfc = false,
    this.ltp,
    this.changePct,
    this.metrics = const {},
    this.whyQualifiedEn = '',
    this.whyQualifiedKn,
    this.risksEn = '',
    this.risksKn,
  });

  String whyQualifiedFor(String lang) =>
      _pickLocalized(lang, whyQualifiedEn, whyQualifiedKn);
  String risksFor(String lang) => _pickLocalized(lang, risksEn, risksKn);

  factory FundamentalScanStock.fromJson(Map<String, dynamic> json) {
    final rawMetrics = json['metrics'];
    final metrics = <String, String>{};
    if (rawMetrics is Map) {
      rawMetrics.forEach((k, v) {
        if (v != null) metrics[k.toString()] = v.toString();
      });
    }
    return FundamentalScanStock(
      symbol: _str(json['symbol'] ?? json['ticker']),
      companyName: _str(json['companyName'] ?? json['company_name'] ?? json['name']),
      sector: _str(json['sector']),
      isBankNbfc: _boolVal(json['isBankNbfc'] ?? json['is_bank_nbfc'], false),
      ltp: _optDouble(json['ltp'] ?? json['price']),
      changePct: _optDouble(json['changePct'] ?? json['change_pct'] ?? json['changePercent']),
      metrics: metrics,
      whyQualifiedEn: _str(json['whyQualifiedEn'] ?? json['why_qualified_en'] ?? json['whyQualified'] ?? json['why_qualified']),
      whyQualifiedKn: _optStr(json['whyQualifiedKn'] ?? json['why_qualified_kn']),
      risksEn: _str(json['risksEn'] ?? json['risks_en'] ?? json['risks']),
      risksKn: _optStr(json['risksKn'] ?? json['risks_kn']),
    );
  }

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'companyName': companyName,
        'sector': sector,
        'isBankNbfc': isBankNbfc,
        'ltp': ltp,
        'changePct': changePct,
        'metrics': metrics,
        'whyQualifiedEn': whyQualifiedEn,
        'whyQualifiedKn': whyQualifiedKn,
        'risksEn': risksEn,
        'risksKn': risksKn,
      };
}

class FundamentalScanItem {
  final String id;
  final String slug;
  final String titleEn;
  final String? titleKn;
  final String descriptionEn;
  final String? descriptionKn;
  final bool isFree;
  final bool isBankNbfcAware;
  final String criteriaBadge;
  final String criteriaSummary;
  final String dataAsOf;
  final String sebiDisclaimer;
  final int matchCount;
  final List<FundamentalScanStock> stocks;

  const FundamentalScanItem({
    required this.id,
    required this.slug,
    required this.titleEn,
    this.titleKn,
    required this.descriptionEn,
    this.descriptionKn,
    required this.isFree,
    this.isBankNbfcAware = true,
    this.criteriaBadge = 'Bank/NBFC Criteria Aware',
    this.criteriaSummary = '',
    this.dataAsOf = '',
    this.sebiDisclaimer =
        'Educational quantitative screen only — not an individualized buy/sell recommendation.',
    this.matchCount = 0,
    this.stocks = const [],
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String descriptionFor(String lang) =>
      _pickLocalized(lang, descriptionEn, descriptionKn);

  factory FundamentalScanItem.fromJson(Map<String, dynamic> json) {
    final rawStocks = json['stocks'] ?? json['matches'] ?? json['results'];
    final stocks = <FundamentalScanStock>[];
    if (rawStocks is List) {
      for (final s in rawStocks) {
        if (s is Map) {
          stocks.add(FundamentalScanStock.fromJson(Map<String, dynamic>.from(s)));
        }
      }
    }
    return FundamentalScanItem(
      id: _str(json['id'] ?? json['_id'], 'scan_${json.hashCode}'),
      slug: _str(json['slug'] ?? json['id']),
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title'] ?? json['name']),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']),
      descriptionEn: _str(json['descriptionEn'] ?? json['description_en'] ?? json['description']),
      descriptionKn: _optStr(json['descriptionKn'] ?? json['description_kn']),
      isFree: _boolVal(json['isFree'] ?? json['is_free'], false),
      isBankNbfcAware: _boolVal(
        json['isBankNbfcAware'] ?? json['is_bank_nbfc_aware'] ?? json['bankNbfcCriteria'],
        true,
      ),
      criteriaBadge: _str(
        json['criteriaBadge'] ?? json['criteria_badge'],
        'Bank/NBFC Criteria Aware',
      ),
      criteriaSummary: _str(json['criteriaSummary'] ?? json['criteria_summary'] ?? json['criteria']),
      dataAsOf: _str(json['dataAsOf'] ?? json['data_as_of'] ?? json['asOfDate']),
      sebiDisclaimer: _str(
        json['sebiDisclaimer'] ?? json['sebi_disclaimer'] ?? json['disclaimer'],
        'Educational quantitative screen only — not an individualized buy/sell recommendation.',
      ),
      matchCount: _intVal(json['matchCount'] ?? json['match_count'], stocks.length),
      stocks: stocks,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'descriptionEn': descriptionEn,
        'descriptionKn': descriptionKn,
        'isFree': isFree,
        'isBankNbfcAware': isBankNbfcAware,
        'criteriaBadge': criteriaBadge,
        'criteriaSummary': criteriaSummary,
        'dataAsOf': dataAsOf,
        'sebiDisclaimer': sebiDisclaimer,
        'matchCount': matchCount,
        'stocks': stocks.map((s) => s.toJson()).toList(),
      };

  /// Curated fallback list of Manoj's 6 core fundamental scans (2 Free + 4 Pro)
  /// used gracefully before `/api/fundamental-scans` is live or when offline.
  static List<FundamentalScanItem> fallbackScans() {
    const asOf = 'Latest EOD Filing';
    return const [
      FundamentalScanItem(
        id: 'scan_quality_compounders',
        slug: 'quality-compounders',
        titleEn: 'Quality Compounders (ROCE + Cash Flow)',
        titleKn: 'ಗುಣಮಟ್ಟದ ಕಾಂಪೌಂಡರ್‌ಗಳು (ROCE + ನಗದು ಹರಿವು)',
        descriptionEn:
            'Consistent capital efficiency, positive operating cash flows, and low leverage across cycles. Uses separate ROE/GNPA rules for Banks & NBFCs.',
        descriptionKn:
            'ಸ್ಥಿರ ಬಂಡವಾಳ ದಕ್ಷತೆ ಮತ್ತು ಸಕಾರಾತ್ಮಕ ನಗದು ಹರಿವು ಹೊಂದಿರುವ ಕಂಪನಿಗಳು. ಬ್ಯಾಂಕ್/NBFC ಗಳಿಗೆ ಪ್ರತ್ಯೇಕ ROE/GNPA ಮಾನದಂಡ.',
        isFree: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Bank/NBFC Criteria Adjusted',
        criteriaSummary: 'Non-BFSI: ROCE > 18%, D/E < 0.5, OCF/PAT > 80% | BFSI: ROE > 15%, GNPA < 2.5%',
        dataAsOf: asOf,
        matchCount: 2,
        stocks: [
          FundamentalScanStock(
            symbol: 'HDFCBANK',
            companyName: 'HDFC Bank Ltd',
            sector: 'Banking',
            isBankNbfc: true,
            metrics: {'ROE': '16.8%', 'GNPA': '1.3%', 'NIM': '3.5%'},
            whyQualifiedEn:
                'Qualified under BFSI screen: stable asset quality (GNPA < 2%) and healthy return on equity.',
            whyQualifiedKn:
                'BFSI ಮಾನದಂಡದಡಿ ಅರ್ಹತೆ: ಸ್ಥಿರ ಆಸ್ತಿ ಗುಣಮಟ್ಟ (GNPA < 2%) ಮತ್ತು ಉತ್ತಮ ROE.',
            risksEn: 'Deposit mobilization cost and NIM compression in tight liquidity cycles.',
            risksKn: 'ಠೇವಣಿ ವೆಚ್ಚ ಏರಿಕೆ ಮತ್ತು NIM ಒತ್ತಡದ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'TCS',
            companyName: 'Tata Consultancy Services',
            sector: 'IT Services',
            isBankNbfc: false,
            metrics: {'ROCE': '51.2%', 'D/E': '0.0', 'OCF/PAT': '102%'},
            whyQualifiedEn:
                'Net-debt-free balance sheet with industry-leading ROCE and strong cash conversion.',
            whyQualifiedKn:
                'ಸಾಲಮುಕ್ತ ಬ್ಯಾಲೆನ್ಸ್ ಶೀಟ್, ಉನ್ನತ ROCE ಮತ್ತು ಬಲವಾದ ನಗದು ಪರಿವರ್ತನೆ.',
            risksEn: 'Global enterprise IT spending slowdown and currency volatility.',
            risksKn: 'ಜಾಗತಿಕ ಐಟಿ ವೆಚ್ಚ ಇಳಿಕೆ ಮತ್ತು ಕರೆನ್ಸಿ ಏರಿಳಿತದ ಅಪಾಯ.',
          ),
        ],
      ),
      FundamentalScanItem(
        id: 'scan_sip_wealth_builders',
        slug: 'sip-wealth-builders',
        titleEn: 'SIP-Ready Bluechip Leaders',
        titleKn: 'SIP-ಸಿದ್ಧ ಬ್ಲೂಚಿಪ್ ನಾಯಕರು',
        descriptionEn:
            'Large-cap franchises with resilient market share, steady 5Y sales growth, and institutional governance.',
        descriptionKn:
            'ಸ್ಥಿರ ಮಾರುಕಟ್ಟೆ ಪಾಲು ಮತ್ತು 5 ವರ್ಷಗಳ ನಿರಂತರ ಆದಾಯ ಬೆಳವಣಿಗೆ ಹೊಂದಿರುವ ಲಾರ್ಜ್-ಕ್ಯಾಪ್ ಕಂಪನಿಗಳು.',
        isFree: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Bank/NBFC Criteria Adjusted',
        criteriaSummary: '5Y Revenue CAGR > 10%, Institutional Holding > 25%, Consistent Dividend',
        dataAsOf: asOf,
        matchCount: 2,
        stocks: [
          FundamentalScanStock(
            symbol: 'ICICIBANK',
            companyName: 'ICICI Bank Ltd',
            sector: 'Banking',
            isBankNbfc: true,
            metrics: {'ROE': '18.2%', 'GNPA': '2.1%', 'CASA': '40.5%'},
            whyQualifiedEn:
                'Consistent loan-book compounding with disciplined provisioning coverage.',
            whyQualifiedKn:
                'ನಿರಂತರ ಸಾಲ ಬೆಳವಣಿಗೆ ಮತ್ತು ಶಿಸ್ತಿನ ಪ್ರಾವಿಷನಿಂಗ್ ಕವರೇಜ್.',
            risksEn: 'Unsecured retail credit cycle normalization.',
            risksKn: 'ಅನ್‌ಸೆಕ್ಯೂರ್ಡ್ ರಿಟೇಲ್ ಸಾಲದ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'INFY',
            companyName: 'Infosys Ltd',
            sector: 'IT Services',
            isBankNbfc: false,
            metrics: {'ROCE': '38.4%', 'D/E': '0.0', 'FCF Yield': '4.1%'},
            whyQualifiedEn:
                'High free-cash-flow payout discipline and strong large-deal pipeline.',
            whyQualifiedKn:
                'ಉನ್ನತ ಫ್ರೀ-ಕ್ಯಾಶ್-ಫ್ಲೋ ವಿತರಣೆ ಮತ್ತು ಬಲವಾದ ಡೀಲ್ ಪೈಪ್‌ಲೈನ್.',
            risksEn: 'Discretionary US/Europe tech budget delays.',
            risksKn: 'ಅಮೆರಿಕ/ಯುರೋಪ್ ಟೆಕ್ ಬಜೆಟ್ ವಿಳಂಬ.',
          ),
        ],
      ),
      FundamentalScanItem(
        id: 'scan_earnings_acceleration',
        slug: 'earnings-acceleration',
        titleEn: 'Quarterly Earnings Acceleration',
        titleKn: 'ತ್ರೈಮಾಸಿಕ ಲಾಭದ ವೇಗವರ್ಧನೆ',
        descriptionEn:
            'Companies posting consecutive YoY + QoQ EBITDA margin expansion and positive earnings surprises.',
        descriptionKn:
            'ನಿರಂತರ YoY ಮತ್ತು QoQ ಮಾರ್ಜಿನ್ ವಿಸ್ತರಣೆ ತೋರಿಸುತ್ತಿರುವ ಕಂಪನಿಗಳು.',
        isFree: false,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Bank/NBFC Aware',
        criteriaSummary: 'PAT YoY > 25%, Margin Expansion > 100 bps, Promoter Pledge = 0%',
        dataAsOf: asOf,
        matchCount: 14,
      ),
      FundamentalScanItem(
        id: 'scan_garp_midcaps',
        slug: 'garp-midcaps',
        titleEn: 'GARP Emerging Midcaps',
        titleKn: 'GARP ಉದಯೋನ್ಮುಖ ಮಿಡ್‌ಕ್ಯಾಪ್‌ಗಳು',
        descriptionEn:
            'Growth-at-a-reasonable-price midcaps with PEG < 1.3 and clean working-capital cycles.',
        descriptionKn:
            'ಸೂಕ್ತ ಮೌಲ್ಯಮಾಪನದಲ್ಲಿ ಬೆಳವಣಿಗೆ (PEG < 1.3) ಹೊಂದಿರುವ ಮಿಡ್‌ಕ್ಯಾಪ್ ಕಂಪನಿಗಳು.',
        isFree: false,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Bank/NBFC Aware',
        criteriaSummary: 'PEG < 1.3, 3Y EPS CAGR > 18%, Clean Cash Conversion',
        dataAsOf: asOf,
        matchCount: 11,
      ),
      FundamentalScanItem(
        id: 'scan_cash_rich_turnarounds',
        slug: 'cash-rich-turnarounds',
        titleEn: 'Deleveraging & Capex Inflection',
        titleKn: 'ಸಾಲ ಇಳಿಕೆ ಮತ್ತು ಕ್ಯಾಪೆಕ್ಸ್ ತಿರುವು',
        descriptionEn:
            'Businesses completing capacity expansion while reducing net debt-to-EBITDA.',
        descriptionKn:
            'ಸಾಮರ್ಥ್ಯ ವಿಸ್ತರಣೆ ಪೂರ್ಣಗೊಳಿಸಿ ನಿವ್ವಳ ಸಾಲ ಇಳಿಸುತ್ತಿರುವ ಉದ್ಯಮಗಳು.',
        isFree: false,
        isBankNbfcAware: false,
        criteriaBadge: 'Pro • Non-BFSI Only',
        criteriaSummary: 'Debt Reduced > 20% YoY, Gross Block Expansion > 15%',
        dataAsOf: asOf,
        matchCount: 9,
      ),
      FundamentalScanItem(
        id: 'scan_bfsi_fortress',
        slug: 'bfsi-fortress',
        titleEn: 'Fortress Banks & NBFCs',
        titleKn: 'ಬಲಿಷ್ಠ ಬ್ಯಾಂಕ್ ಮತ್ತು NBFC ಗಳು',
        descriptionEn:
            'Dedicated financial-sector screen evaluating ROA, NNPA, PCR, and capital adequacy (CRAR).',
        descriptionKn:
            'ROA, NNPA, PCR ಮತ್ತು ಬಂಡವಾಳ ಸಮರ್ಪಕತೆ (CRAR) ಆಧಾರಿತ ವಿಶೇಷ ಬ್ಯಾಂಕ್/NBFC ಸ್ಕ್ರೀನ್.',
        isFree: false,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • BFSI Dedicated',
        criteriaSummary: 'ROA > 1.6%, NNPA < 1.0%, CRAR > 16%',
        dataAsOf: asOf,
        matchCount: 8,
      ),
    ];
  }
}

class MorningPulseWidgetData {
  final String titleEn;
  final String? titleKn;
  final String subtitleEn;
  final String? subtitleKn;
  final String niftyMood; // bullish | bearish | neutral
  final String? niftyLevel;
  final String? niftyChangePct;
  final bool audioAvailable;
  final String playDeepLink;
  final DateTime updatedAt;

  const MorningPulseWidgetData({
    this.titleEn = 'TIDI Morning Pulse',
    this.titleKn = 'TIDI ಮುಂಜಾನೆಯ ಮಾರುಕಟ್ಟೆ ಪಲ್ಸ್',
    this.subtitleEn = 'Tap to listen to Manoj’s 8:30 AM Market Briefing',
    this.subtitleKn = 'ಮನೋಜ್ ಅವರ 8:30 AM ಮಾರುಕಟ್ಟೆ ಬ್ರೀಫಿಂಗ್ ಕೇಳಲು ಟ್ಯಾಪ್ ಮಾಡಿ',
    this.niftyMood = 'neutral',
    this.niftyLevel,
    this.niftyChangePct,
    this.audioAvailable = true,
    this.playDeepLink = 'tidiwealth://morning-pulse/play',
    required this.updatedAt,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String subtitleFor(String lang) => _pickLocalized(lang, subtitleEn, subtitleKn);

  factory MorningPulseWidgetData.defaults() => MorningPulseWidgetData(
        updatedAt: DateTime.now(),
      );

  factory MorningPulseWidgetData.fromJson(Map<String, dynamic> json) {
    return MorningPulseWidgetData(
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title'], 'TIDI Morning Pulse'),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']) ?? 'TIDI ಮುಂಜಾನೆಯ ಮಾರುಕಟ್ಟೆ ಪಲ್ಸ್',
      subtitleEn: _str(
        json['subtitleEn'] ?? json['subtitle_en'] ?? json['subtitle'],
        'Tap to listen to Manoj’s 8:30 AM Market Briefing',
      ),
      subtitleKn: _optStr(json['subtitleKn'] ?? json['subtitle_kn']) ??
          'ಮನೋಜ್ ಅವರ 8:30 AM ಮಾರುಕಟ್ಟೆ ಬ್ರೀಫಿಂಗ್ ಕೇಳಲು ಟ್ಯಾಪ್ ಮಾಡಿ',
      niftyMood: _str(json['niftyMood'] ?? json['nifty_mood'] ?? json['mood'], 'neutral')
          .toLowerCase(),
      niftyLevel: _optStr(json['niftyLevel'] ?? json['nifty_level']),
      niftyChangePct: _optStr(json['niftyChangePct'] ?? json['nifty_change_pct']),
      audioAvailable: _boolVal(json['audioAvailable'] ?? json['audio_available'], true),
      playDeepLink: _str(
        json['playDeepLink'] ?? json['play_deep_link'] ?? json['deepLink'],
        'tidiwealth://morning-pulse/play',
      ),
      updatedAt: DateTime.tryParse(_str(json['updatedAt'] ?? json['updated_at'])) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'titleEn': titleEn,
        'titleKn': titleKn,
        'subtitleEn': subtitleEn,
        'subtitleKn': subtitleKn,
        'niftyMood': niftyMood,
        'niftyLevel': niftyLevel,
        'niftyChangePct': niftyChangePct,
        'audioAvailable': audioAvailable,
        'playDeepLink': playDeepLink,
        'updatedAt': updatedAt.toIso8601String(),
      };
}

// =============================================================================
// AppConfigService
// =============================================================================

class AppConfigService {
  static const String _kConfigCacheKey = 'app_config_json';
  static const String _kBriefingCacheKey = 'briefing_latest_json';
  static const String _kInsightCardsCacheKey = 'insight_cards_latest_json';
  static const String _kScansCacheKey = 'fundamental_scans_json';
  static const String _kPulseCacheKey = 'widget_morning_pulse_json';
  static const String _kLanguageKey = 'preferred_language';
  static const String _kBriefingFirstSeenKey = 'briefing_first_seen_at';
  static const String _kPromoStatePrefix = 'promo_overlay_state_';

  static AppConfigService _instance = AppConfigService._internal();
  static AppConfigService get instance => _instance;

  final AppConfigStore _store;
  final http.Client _httpClient;
  final DateTime Function() _now;
  final Future<String?> Function() _tokenProvider;
  final String Function() _baseUrlProvider;

  bool _initialized = false;

  final ValueNotifier<String> languageNotifier = ValueNotifier<String>('en');
  final ValueNotifier<AppRemoteConfig> configNotifier =
      ValueNotifier<AppRemoteConfig>(AppRemoteConfig.defaults());
  final ValueNotifier<MorningBriefing?> latestBriefingNotifier =
      ValueNotifier<MorningBriefing?>(null);

  AppConfigService._internal({
    AppConfigStore? store,
    http.Client? httpClient,
    DateTime Function()? now,
    Future<String?> Function()? tokenProvider,
    String Function()? baseUrlProvider,
  })  : _store = store ?? HiveAppConfigStore(),
        _httpClient = httpClient ?? http.Client(),
        _now = now ?? DateTime.now,
        _tokenProvider = tokenProvider ?? _defaultTokenProvider,
        _baseUrlProvider = baseUrlProvider ?? _defaultBaseUrlProvider;

  @visibleForTesting
  factory AppConfigService.forTesting({
    required AppConfigStore store,
    required http.Client httpClient,
    DateTime Function()? now,
    Future<String?> Function()? tokenProvider,
    String baseUrl = 'https://api.example.test/',
  }) {
    return AppConfigService._internal(
      store: store,
      httpClient: httpClient,
      now: now,
      tokenProvider: tokenProvider ?? () async => null,
      baseUrlProvider: () => baseUrl,
    );
  }

  @visibleForTesting
  static void setInstanceForTesting(AppConfigService service) {
    _instance = service;
  }

  @visibleForTesting
  static void resetInstanceForTesting() {
    _instance = AppConfigService._internal();
  }

  static Future<String?> _defaultTokenProvider() async {
    try {
      const storage = FlutterSecureStorage();
      return await storage.read(key: 'access_token').timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }

  static String _defaultBaseUrlProvider() {
    try {
      return dotenv.env['API_URL'] ?? '';
    } catch (_) {
      return '';
    }
  }

  String get language => languageNotifier.value;
  bool get isKannada => languageNotifier.value == 'kn';
  AppRemoteConfig get config => configNotifier.value;
  String get apiBaseUrl => _baseUrlProvider().trim();

  Future<Map<String, String>> buildRequestHeaders() => _buildHeaders();

  Future<void> init() async {
    if (_initialized) return;
    await _store.init();

    // Restore language preference
    final savedLang = _store.getString(_kLanguageKey);
    if (savedLang == 'kn' || savedLang == 'en') {
      languageNotifier.value = savedLang!;
    }

    // Restore cached app config
    final cachedConfig = _store.getString(_kConfigCacheKey);
    if (cachedConfig != null && cachedConfig.isNotEmpty) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(cachedConfig) as Map);
        configNotifier.value = AppRemoteConfig.fromJson(map, fromServer: true);
      } catch (e) {
        debugPrint('[AppConfigService] Failed to restore cached config: $e');
      }
    }

    // Restore cached latest briefing
    final cachedBriefing = _store.getString(_kBriefingCacheKey);
    if (cachedBriefing != null && cachedBriefing.isNotEmpty) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(cachedBriefing) as Map);
        latestBriefingNotifier.value = MorningBriefing.fromJson(map);
      } catch (_) {}
    }

    _initialized = true;
  }

  // ---------------------------------------------------------------------------
  // Language Preference (EN / KN)
  // ---------------------------------------------------------------------------

  Future<void> setLanguage(String code) async {
    await init();
    final normalized = (code.toLowerCase() == 'kn') ? 'kn' : 'en';
    languageNotifier.value = normalized;
    await _store.putString(_kLanguageKey, normalized);
  }

  Future<void> toggleLanguage() async {
    await setLanguage(isKannada ? 'en' : 'kn');
  }

  // ---------------------------------------------------------------------------
  // HTTP Helpers (Zero embedded secrets — uses normal user Bearer token only)
  // ---------------------------------------------------------------------------

  Uri? _buildUri(String path) {
    final base = _baseUrlProvider().trim();
    if (base.isEmpty) return null;
    final cleanBase = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return Uri.tryParse('$cleanBase$cleanPath');
  }

  Future<Map<String, String>> _buildHeaders() async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Accept-Language': language,
    };
    final token = await _tokenProvider();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  // ---------------------------------------------------------------------------
  // 1. GET /api/app-config
  // ---------------------------------------------------------------------------

  Future<AppRemoteConfig> fetchAppConfig({bool forceRefresh = false}) async {
    await init();
    final uri = _buildUri('/api/app-config');
    if (uri == null) return configNotifier.value;

    try {
      final resp = await _httpClient
          .get(uri, headers: await _buildHeaders())
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        final map = _unwrapMap(decoded);
        if (map.isNotEmpty) {
          final parsed = AppRemoteConfig.fromJson(map, fromServer: true);
          configNotifier.value = parsed;
          await _store.putString(_kConfigCacheKey, jsonEncode(parsed.toJson()));
          return parsed;
        }
      }
    } catch (e) {
      debugPrint('[AppConfigService] /api/app-config fallback (offline/undeployed): $e');
    }
    return configNotifier.value;
  }

  // ---------------------------------------------------------------------------
  // 2. GET /api/briefing/latest
  // ---------------------------------------------------------------------------

  Future<MorningBriefing?> fetchLatestBriefing() async {
    await init();
    final uri = _buildUri('/api/briefing/latest');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty) {
            final briefing = MorningBriefing.fromJson(map);
            latestBriefingNotifier.value = briefing;
            await _store.putString(_kBriefingCacheKey, jsonEncode(briefing.toJson()));
            return briefing;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/briefing/latest fallback: $e');
      }
    }
    return latestBriefingNotifier.value;
  }

  // ---------------------------------------------------------------------------
  // 3. GET /api/insight-cards/latest
  // ---------------------------------------------------------------------------

  Future<List<InsightCardItem>> fetchLatestInsightCards() async {
    await init();
    final uri = _buildUri('/api/insight-cards/latest');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final rawList = _unwrapList(decoded, 'cards');
          if (rawList.isNotEmpty) {
            final items = rawList
                .whereType<Map>()
                .map((m) => InsightCardItem.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            if (items.isNotEmpty) {
              await _store.putString(
                _kInsightCardsCacheKey,
                jsonEncode(items.map((e) => e.toJson()).toList()),
              );
              return items;
            }
          } else {
            final single = _unwrapMap(decoded);
            if (single.containsKey('title') || single.containsKey('titleEn')) {
              final item = InsightCardItem.fromJson(single);
              await _store.putString(_kInsightCardsCacheKey, jsonEncode([item.toJson()]));
              return [item];
            }
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/insight-cards/latest fallback: $e');
      }
    }

    final cached = _store.getString(_kInsightCardsCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final list = jsonDecode(cached) as List<dynamic>;
        final items = list
            .whereType<Map>()
            .map((m) => InsightCardItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        if (items.isNotEmpty) return items;
      } catch (_) {}
    }

    return [InsightCardItem.fallback()];
  }

  // ---------------------------------------------------------------------------
  // 4. GET /api/fundamental-scans
  // ---------------------------------------------------------------------------

  Future<List<FundamentalScanItem>> fetchFundamentalScans() async {
    await init();
    final uri = _buildUri('/api/fundamental-scans');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final rawList = _unwrapList(decoded, 'scans');
          final items = rawList
              .whereType<Map>()
              .map((m) => FundamentalScanItem.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          if (items.isNotEmpty) {
            await _store.putString(
              _kScansCacheKey,
              jsonEncode(items.map((e) => e.toJson()).toList()),
            );
            return items;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/fundamental-scans fallback: $e');
      }
    }

    final cached = _store.getString(_kScansCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final list = jsonDecode(cached) as List<dynamic>;
        final items = list
            .whereType<Map>()
            .map((m) => FundamentalScanItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        if (items.isNotEmpty) return items;
      } catch (_) {}
    }

    return FundamentalScanItem.fallbackScans();
  }

  // ---------------------------------------------------------------------------
  // 5. GET /api/widget/morning-pulse
  // ---------------------------------------------------------------------------

  Future<MorningPulseWidgetData> fetchMorningPulse() async {
    await init();
    final uri = _buildUri('/api/widget/morning-pulse');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty) {
            final pulse = MorningPulseWidgetData.fromJson(map);
            await _store.putString(_kPulseCacheKey, jsonEncode(pulse.toJson()));
            return pulse;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/widget/morning-pulse fallback: $e');
      }
    }

    final cached = _store.getString(_kPulseCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(cached) as Map);
        return MorningPulseWidgetData.fromJson(map);
      } catch (_) {}
    }
    return MorningPulseWidgetData.defaults();
  }

  // ---------------------------------------------------------------------------
  // 6. POST /api/user/attribution
  // ---------------------------------------------------------------------------

  Future<bool> postUserAttribution({
    required String source,
    String? medium,
    String? campaign,
    String? referralCode,
    Map<String, dynamic>? extra,
  }) async {
    await init();
    final uri = _buildUri('/api/user/attribution');
    if (uri == null) return false;
    try {
      final payload = <String, dynamic>{
        'source': source,
        if (medium != null) 'medium': medium,
        if (campaign != null) 'campaign': campaign,
        if (referralCode != null) 'referralCode': referralCode,
        'language': language,
        'capturedAt': _now().toUtc().toIso8601String(),
        if (extra != null) ...extra,
      };
      final resp = await _httpClient
          .post(uri, headers: await _buildHeaders(), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 8));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (e) {
      debugPrint('[AppConfigService] /api/user/attribution failed: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 3-Day Free -> 30-Second Preview Cutoff Entitlement Logic
  // ---------------------------------------------------------------------------

  Future<DateTime> getOrInitBriefingFirstSeenAt() async {
    await init();
    final existing = _store.getString(_kBriefingFirstSeenKey);
    if (existing != null) {
      final parsed = DateTime.tryParse(existing);
      if (parsed != null) return parsed;
    }
    final now = _now();
    await _store.putString(_kBriefingFirstSeenKey, now.toIso8601String());
    return now;
  }

  BriefingAccessDecision evaluateBriefingAccess({
    required bool hasPaidSubscription,
    required DateTime firstSeenAt,
    DateTime? now,
    BriefingEntitlementConfig? entitlement,
  }) {
    final cfg = entitlement ?? configNotifier.value.briefingEntitlement;
    if (hasPaidSubscription) {
      return const BriefingAccessDecision(
        fullAccess: true,
        isFreeTrialWindow: false,
        trialDaysRemaining: 0,
        cutoffSec: null,
      );
    }

    final current = now ?? _now();
    final elapsed = current.difference(firstSeenAt);
    final trialDuration = Duration(days: cfg.freeTrialDays);

    if (elapsed < trialDuration) {
      final remainingHours = (trialDuration - elapsed).inHours;
      final remainingDays = (remainingHours / 24).ceil().clamp(1, cfg.freeTrialDays);
      return BriefingAccessDecision(
        fullAccess: true,
        isFreeTrialWindow: true,
        trialDaysRemaining: remainingDays,
        cutoffSec: null,
      );
    }

    return BriefingAccessDecision(
      fullAccess: false,
      isFreeTrialWindow: false,
      trialDaysRemaining: 0,
      cutoffSec: cfg.previewCutoffSec > 0 ? cfg.previewCutoffSec : 30,
    );
  }

  // ---------------------------------------------------------------------------
  // Promo Overlay Frequency-Cap & Dismissal Logic
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _readPromoState(String promoId) {
    final raw = _store.getString('$_kPromoStatePrefix$promoId');
    if (raw == null || raw.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  bool shouldShowPromoOverlay(
    PromoOverlayConfig promo, {
    required bool isSubscribed,
    DateTime? now,
  }) {
    if (!configNotifier.value.features.showPromoOverlays) return false;
    if (promo.onlyForNonSubscribers && isSubscribed) return false;

    final current = now ?? _now();
    if (promo.startsAt != null && current.isBefore(promo.startsAt!)) return false;
    if (promo.endsAt != null && current.isAfter(promo.endsAt!)) return false;

    final state = _readPromoState(promo.id);
    if (state['permanentDismiss'] == true) return false;

    final lastTsStr = state['lastInteractionAt'] as String?;
    if (lastTsStr != null) {
      final lastTs = DateTime.tryParse(lastTsStr);
      if (lastTs != null) {
        final cooldown = Duration(hours: promo.frequencyHours < 0 ? 0 : promo.frequencyHours);
        if (current.difference(lastTs) < cooldown) {
          return false;
        }
      }
    }
    return true;
  }

  PromoOverlayConfig? selectEligiblePromoOverlay({
    required bool isSubscribed,
    DateTime? now,
  }) {
    for (final promo in configNotifier.value.promoOverlays) {
      if (shouldShowPromoOverlay(promo, isSubscribed: isSubscribed, now: now)) {
        return promo;
      }
    }
    return null;
  }

  Future<void> recordPromoOverlayShown(String promoId, {DateTime? now}) async {
    await init();
    final state = _readPromoState(promoId);
    state['lastInteractionAt'] = (now ?? _now()).toIso8601String();
    await _store.putString('$_kPromoStatePrefix$promoId', jsonEncode(state));
  }

  Future<void> dismissPromoOverlay(
    String promoId, {
    bool permanent = false,
    DateTime? now,
  }) async {
    await init();
    final state = _readPromoState(promoId);
    state['lastInteractionAt'] = (now ?? _now()).toIso8601String();
    if (permanent) {
      state['permanentDismiss'] = true;
    }
    await _store.putString('$_kPromoStatePrefix$promoId', jsonEncode(state));
  }
}
