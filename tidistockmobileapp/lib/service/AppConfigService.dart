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
  /// A new listener's first [freeNotes] notes play in full (0 = use the old
  /// free-days rule).
  final int freeNotes;
  /// After that, everyone hears this share of each note before the paywall.
  final int previewPercent;
  final String upgradeHeadlineEn;
  final String upgradeHeadlineKn;

  const BriefingEntitlementConfig({
    this.freeTrialDays = 3,
    this.previewCutoffSec = 30,
    this.freeNotes = 2,
    this.previewPercent = 60,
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
      freeNotes: _intVal(json['freeNotes'] ?? json['free_notes'], 2),
      previewPercent: _intVal(json['previewPercent'] ?? json['preview_percent'], 60),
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
        'freeNotes': freeNotes,
        'previewPercent': previewPercent,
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
    final entityName = _optStr(json['entityName'] ?? json['entity_name']);
    final regType = _optStr(json['registrationType'] ?? json['registration_type']);
    final derivedRaName = entityName != null
        ? (regType != null ? '$entityName ($regType)' : entityName)
        : 'TIDI Wealth (SEBI Registered Research Analyst)';
    return SebiComplianceConfig(
      raName: _str(
        json['raName'] ?? json['ra_name'],
        derivedRaName,
      ),
      sebiRegNumber: _str(
        json['sebiRegNumber'] ?? json['sebi_reg_number'] ?? json['regNo'] ?? regType,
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

class ChartOfTheDayConfig {
  final String id;
  final String titleEn;
  final String? titleKn;
  final String subtitleEn;
  final String? subtitleKn;
  final String? symbol;
  final String exchange;
  final String scheduleLabelEn;
  final String? scheduleLabelKn;
  final String takeawayEn;
  final String? takeawayKn;
  final String? videoUrl;
  final String? thumbnailUrl;
  final String courseTitleEn;
  final String? courseTitleKn;
  final String? courseVideoUrl;
  final DateTime? publishedAt;

  const ChartOfTheDayConfig({
    this.id = 'chart_of_the_day_default',
    this.titleEn = '4:00 PM Chart of the Day',
    this.titleKn = '4:00 PM ಇಂದಿನ ಚಾರ್ಟ್ ವಿಶ್ಲೇಷಣೆ',
    this.subtitleEn =
        '2-min post-market price action & structure breakdown by Manoj Kumar.',
    this.subtitleKn =
        'ಮನೋಜ್ ಕುಮಾರ್ ಅವರಿಂದ ಮಾರುಕಟ್ಟೆ ನಂತರದ 2 ನಿಮಿಷಗಳ ಚಾರ್ಟ್ ವಿಶ್ಲೇಷಣೆ.',
    this.symbol,
    this.exchange = 'NSE',
    this.scheduleLabelEn = '4:00 PM IST • EDUCATIONAL',
    this.scheduleLabelKn = '4:00 PM IST • ಶೈಕ್ಷಣಿಕ',
    this.takeawayEn =
        'Learn how institutional support zones, volume confirmation, and risk sizing work together.',
    this.takeawayKn =
        'ಸಪೋರ್ಟ್ ವಲಯಗಳು, ವಾಲ್ಯೂಮ್ ದೃಢೀಕರಣ ಮತ್ತು ರಿಸ್ಕ್ ಮ್ಯಾನೇಜ್‌ಮೆಂಟ್ ಹೇಗೆ ಕೆಲಸ ಮಾಡುತ್ತವೆ ಎಂಬುದನ್ನು ಕಲಿಯಿರಿ.',
    this.videoUrl,
    this.thumbnailUrl,
    this.courseTitleEn = 'Financial Planning Course',
    this.courseTitleKn = 'ಹಣಕಾಸು ಯೋಜನೆ ಕೋರ್ಸ್',
    this.courseVideoUrl,
    this.publishedAt,
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String subtitleFor(String lang) => _pickLocalized(lang, subtitleEn, subtitleKn);
  String scheduleLabelFor(String lang) =>
      _pickLocalized(lang, scheduleLabelEn, scheduleLabelKn);
  String takeawayFor(String lang) => _pickLocalized(lang, takeawayEn, takeawayKn);
  String courseTitleFor(String lang) =>
      _pickLocalized(lang, courseTitleEn, courseTitleKn);

  factory ChartOfTheDayConfig.fromJson(
    Map<String, dynamic> json, {
    String? fallbackVideoUrl,
    String? fallbackCourseVideoUrl,
  }) {
    final courseCta = json['courseCta'] is Map
        ? Map<String, dynamic>.from(json['courseCta'] as Map)
        : const <String, dynamic>{};
    return ChartOfTheDayConfig(
      id: _str(json['id'] ?? json['_id'], 'chart_of_the_day'),
      titleEn: _str(
        json['titleEn'] ?? json['title_en'] ?? json['title'],
        '4:00 PM Chart of the Day',
      ),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn']) ??
          '4:00 PM ಇಂದಿನ ಚಾರ್ಟ್ ವಿಶ್ಲೇಷಣೆ',
      subtitleEn: _str(
        json['subtitleEn'] ??
            json['subtitle_en'] ??
            json['subtitle'] ??
            json['caption'] ??
            json['summary'],
        '2-min post-market price action & structure breakdown by Manoj Kumar.',
      ),
      subtitleKn: _optStr(
            json['subtitleKn'] ??
                json['subtitle_kn'] ??
                json['captionKn'] ??
                json['summaryKn'],
          ) ??
          'ಮನೋಜ್ ಕುಮಾರ್ ಅವರಿಂದ ಮಾರುಕಟ್ಟೆ ನಂತರದ 2 ನಿಮಿಷಗಳ ಚಾರ್ಟ್ ವಿಶ್ಲೇಷಣೆ.',
      symbol: _optStr(json['symbol'] ?? json['ticker']),
      exchange: _str(json['exchange'], 'NSE').toUpperCase(),
      scheduleLabelEn: _str(
        json['scheduleLabelEn'] ?? json['schedule_label_en'] ?? json['badge'],
        '4:00 PM IST • EDUCATIONAL',
      ),
      scheduleLabelKn: _optStr(json['scheduleLabelKn'] ?? json['schedule_label_kn']) ??
          '4:00 PM IST • ಶೈಕ್ಷಣಿಕ',
      // No generic fallback: a takeaway must match the chart the server sent,
      // and the card hides the takeaway box when it is empty.
      takeawayEn: _str(
        json['takeawayEn'] ?? json['takeaway_en'] ?? json['takeaway'] ?? json['description'],
      ),
      takeawayKn: _optStr(json['takeawayKn'] ?? json['takeaway_kn']),
      videoUrl: _optStr(
            json['videoUrl'] ?? json['video_url'] ?? json['pipVideoUrl'] ?? json['pip_video_url'],
          ) ??
          fallbackVideoUrl,
      thumbnailUrl: _optStr(
        json['thumbnailUrl'] ??
            json['thumbnail_url'] ??
            json['pipThumbnailUrl'] ??
            json['chartImageUrl'] ??
            json['imageUrl'],
      ),
      courseTitleEn: _str(
        json['courseTitleEn'] ??
            json['course_title_en'] ??
            json['courseTitle'] ??
            courseCta['title'],
        'Financial Planning Course',
      ),
      courseTitleKn: _optStr(
            json['courseTitleKn'] ?? json['course_title_kn'] ?? courseCta['titleKn'],
          ) ??
          'ಹಣಕಾಸು ಯೋಜನೆ ಕೋರ್ಸ್',
      courseVideoUrl:
          _optStr(json['courseVideoUrl'] ?? json['course_video_url']) ??
              fallbackCourseVideoUrl,
      publishedAt: DateTime.tryParse(
        _str(json['publishedAt'] ?? json['published_at'] ?? json['date']),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleEn': titleEn,
        'titleKn': titleKn,
        'subtitleEn': subtitleEn,
        'subtitleKn': subtitleKn,
        'symbol': symbol,
        'exchange': exchange,
        'scheduleLabelEn': scheduleLabelEn,
        'scheduleLabelKn': scheduleLabelKn,
        'takeawayEn': takeawayEn,
        'takeawayKn': takeawayKn,
        'videoUrl': videoUrl,
        'thumbnailUrl': thumbnailUrl,
        'courseTitleEn': courseTitleEn,
        'courseTitleKn': courseTitleKn,
        'courseVideoUrl': courseVideoUrl,
        'publishedAt': publishedAt?.toIso8601String(),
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
  final ChartOfTheDayConfig chartOfTheDay;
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
    this.chartOfTheDay = const ChartOfTheDayConfig(),
    this.fromServer = false,
    required this.fetchedAt,
  });

  // Home v2 order (Figma "TIDI Wealth app — home redesign", Option A).
  // MarketPage moves portfolio_summary and picks to the top for subscribers.
  static const List<HomeSectionConfig> defaultSections = [
    HomeSectionConfig(key: 'market_pulse', visible: true, order: 0),
    HomeSectionConfig(key: 'whats_new', visible: true, order: 1),
    HomeSectionConfig(key: 'plans', visible: true, order: 2),
    HomeSectionConfig(key: 'picks', visible: true, order: 3),
    HomeSectionConfig(key: 'banners', visible: true, order: 4),
    HomeSectionConfig(key: 'morning_briefing', visible: true, order: 5),
    HomeSectionConfig(key: 'scan_of_day', visible: true, order: 6),
    HomeSectionConfig(key: 'chart_of_the_day', visible: true, order: 7),
    HomeSectionConfig(key: 'explore', visible: true, order: 8),
    HomeSectionConfig(key: 'portfolio_summary', visible: true, order: 10),
    HomeSectionConfig(key: 'sebi_footer', visible: true, order: 12),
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
      chartOfTheDay: const ChartOfTheDayConfig(),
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
    final homeLayoutMap = json['homeLayout'] is Map
        ? Map<String, dynamic>.from(json['homeLayout'] as Map)
        : const <String, dynamic>{};
    final hiddenSections = (homeLayoutMap['hiddenSections'] is List)
        ? (homeLayoutMap['hiddenSections'] as List)
            .map((e) => e.toString().trim().toLowerCase())
            .toSet()
        : <String>{};
    final mergedFeaturesMap = <String, dynamic>{
      if (hiddenSections.contains('ipo_analysis')) 'hideIpo': true,
      if (hiddenSections.contains('strategy_builder_top')) 'hideStrategyBuilder': true,
      if (featuresMap is Map) ...Map<String, dynamic>.from(featuresMap),
    };
    final features = mergedFeaturesMap.isNotEmpty
        ? HomeFeatureFlags.fromJson(mergedFeaturesMap)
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

    final featuredCourseVideoUrl = _optStr(
      json['featuredCourseVideoUrl'] ?? json['featured_course_video_url'],
    );
    final chartOfTheDayVideoUrl = _optStr(
      json['chartOfTheDayVideoUrl'] ?? json['chart_of_the_day_video_url'],
    );
    final rawChartOfDay = json['chartOfTheDay'] ?? json['chart_of_the_day'];
    final chartOfTheDay = rawChartOfDay is Map
        ? ChartOfTheDayConfig.fromJson(
            Map<String, dynamic>.from(rawChartOfDay),
            fallbackVideoUrl: chartOfTheDayVideoUrl,
            fallbackCourseVideoUrl: featuredCourseVideoUrl,
          )
        : ChartOfTheDayConfig(
            videoUrl: chartOfTheDayVideoUrl,
            courseVideoUrl: featuredCourseVideoUrl,
          );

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
      featuredCourseVideoUrl: featuredCourseVideoUrl,
      chartOfTheDayVideoUrl: chartOfTheDayVideoUrl ?? chartOfTheDay.videoUrl,
      chartOfTheDay: chartOfTheDay,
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
        'chartOfTheDay': chartOfTheDay.toJson(),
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
      publishedAt: DateTime.tryParse(_str(json['publishedAt'] ?? json['published_at'] ?? json['createdAt'] ?? json['date'])),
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

class FundamentalScanFilterSpec {
  final String key;
  final String labelEn;
  final String? labelKn;
  final String unit;
  final double min;
  final double max;
  final double step;
  final double? defaultValue;
  final String comparator; // 'max' | 'min'

  const FundamentalScanFilterSpec({
    required this.key,
    required this.labelEn,
    this.labelKn,
    this.unit = '',
    required this.min,
    required this.max,
    this.step = 1,
    this.defaultValue,
    this.comparator = 'max',
  });

  String labelFor(String lang) => _pickLocalized(lang, labelEn, labelKn);

  bool get isMaxFilter =>
      comparator == 'max' || key.toLowerCase().startsWith('max');

  factory FundamentalScanFilterSpec.fromJson(Map<String, dynamic> json) {
    final key = _str(json['key'] ?? json['id'] ?? json['field']);
    final minVal = _optDouble(json['min']) ?? 0;
    final maxVal = _optDouble(json['max']) ?? 100;
    final rawStep = _optDouble(json['step']) ?? 1;
    final rawComp = _str(
      json['comparator'] ?? json['kind'] ?? json['type'] ?? json['direction'],
      key.toLowerCase().startsWith('min') ? 'min' : 'max',
    ).toLowerCase();
    return FundamentalScanFilterSpec(
      key: key,
      labelEn: _str(json['labelEn'] ?? json['label_en'] ?? json['label'], key),
      labelKn: _optStr(json['labelKn'] ?? json['label_kn']),
      unit: _str(json['unit']),
      min: minVal,
      max: maxVal > minVal ? maxVal : minVal + 1,
      step: rawStep > 0 ? rawStep : 1,
      defaultValue: _optDouble(json['defaultValue'] ?? json['default_value'] ?? json['default']),
      comparator: rawComp == 'min' ? 'min' : 'max',
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'labelEn': labelEn,
        'labelKn': labelKn,
        'unit': unit,
        'min': min,
        'max': max,
        'step': step,
        'defaultValue': defaultValue,
        'comparator': comparator,
      };

  static const List<FundamentalScanFilterSpec> defaultSpecs = [
    FundamentalScanFilterSpec(
      key: 'maxPe',
      labelEn: 'Max P/E Ratio',
      labelKn: 'ಗರಿಷ್ಠ P/E ಅನುಪಾತ',
      unit: 'x',
      min: 5,
      max: 100,
      step: 1,
      comparator: 'max',
    ),
    FundamentalScanFilterSpec(
      key: 'maxPb',
      labelEn: 'Max P/B Ratio',
      labelKn: 'ಗರಿಷ್ಠ P/B ಅನುಪಾತ',
      unit: 'x',
      min: 0.5,
      max: 15,
      step: 0.5,
      comparator: 'max',
    ),
    FundamentalScanFilterSpec(
      key: 'minEps',
      labelEn: 'Min Trailing EPS',
      labelKn: 'ಕನಿಷ್ಠ EPS',
      unit: '₹',
      min: 0,
      max: 200,
      step: 5,
      comparator: 'min',
    ),
    FundamentalScanFilterSpec(
      key: 'minDivYieldPct',
      labelEn: 'Min Dividend Yield',
      labelKn: 'ಕನಿಷ್ಠ ಡಿವಿಡೆಂಡ್ ಯೀಲ್ಡ್',
      unit: '%',
      min: 0,
      max: 8,
      step: 0.25,
      comparator: 'min',
    ),
    FundamentalScanFilterSpec(
      key: 'maxBeta',
      labelEn: 'Max Beta (Volatility)',
      labelKn: 'ಗರಿಷ್ಠ ಬೀಟಾ',
      unit: '',
      min: 0.3,
      max: 2.0,
      step: 0.05,
      comparator: 'max',
    ),
    FundamentalScanFilterSpec(
      key: 'minMarketCapCr',
      labelEn: 'Min Market Cap',
      labelKn: 'ಕನಿಷ್ಠ ಮಾರ್ಕೆಟ್ ಕ್ಯಾಪ್',
      unit: 'Cr',
      min: 500,
      max: 100000,
      step: 500,
      comparator: 'min',
    ),
  ];
}

class FundamentalScanStock {
  final String symbol;
  final String companyName;
  final String sector;
  final String industry;
  final String sectorGroup; // 'BANK_NBFC_INSURER' | 'NON_FINANCIAL'
  final bool isBankNbfc;
  final double? ltp;
  final double? changePct;
  final double? peRatio;
  final double? pbRatio;
  final double? eps;
  final double? beta;
  final double? dividendYieldPct;
  final double? marketCapCr;
  final double? earningsYieldPct;
  final double? drawdownFromHighPct;
  final double? yearHigh;
  final double? yearLow;
  final double score;
  final String? marketCapBucket; // 'LARGE' | 'MID' | 'SMALL'
  final String dataDate;
  final Map<String, String> metrics;
  final String whyQualifiedEn;
  final String? whyQualifiedKn;
  final String risksEn;
  final String? risksKn;

  const FundamentalScanStock({
    required this.symbol,
    required this.companyName,
    this.sector = '',
    this.industry = '',
    this.sectorGroup = '',
    this.isBankNbfc = false,
    this.ltp,
    this.changePct,
    this.peRatio,
    this.pbRatio,
    this.eps,
    this.beta,
    this.dividendYieldPct,
    this.marketCapCr,
    this.earningsYieldPct,
    this.drawdownFromHighPct,
    this.yearHigh,
    this.yearLow,
    this.score = 0,
    this.marketCapBucket,
    this.dataDate = '',
    this.metrics = const {},
    this.whyQualifiedEn = '',
    this.whyQualifiedKn,
    this.risksEn = '',
    this.risksKn,
  });

  String get resolvedSectorGroup {
    if (sectorGroup.isNotEmpty) return sectorGroup.toUpperCase();
    return isBankNbfc ? 'BANK_NBFC_INSURER' : 'NON_FINANCIAL';
  }

  bool get isFinancial =>
      isBankNbfc || resolvedSectorGroup == 'BANK_NBFC_INSURER';

  String get resolvedMarketCapBucket {
    final explicit = marketCapBucket?.trim().toUpperCase();
    if (explicit == 'LARGE' || explicit == 'MID' || explicit == 'SMALL') {
      return explicit!;
    }
    final mc = marketCapCr;
    if (mc == null) return 'MID';
    if (mc >= 20000) return 'LARGE';
    if (mc >= 5000) return 'MID';
    return 'SMALL';
  }

  String whyQualifiedFor(String lang) =>
      _pickLocalized(lang, whyQualifiedEn, whyQualifiedKn);
  String risksFor(String lang) => _pickLocalized(lang, risksEn, risksKn);

  static String _joinReasons(dynamic raw) {
    if (raw == null) return '';
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .join(' • ');
    }
    return _str(raw);
  }

  factory FundamentalScanStock.fromJson(Map<String, dynamic> json) {
    final rawMetrics = json['metrics'];
    final metricsMap = rawMetrics is Map ? Map<String, dynamic>.from(rawMetrics) : const <String, dynamic>{};

    final pe = _optDouble(json['peRatio'] ?? json['pe_ratio'] ?? metricsMap['peRatio'] ?? metricsMap['pe_ratio']);
    final pb = _optDouble(json['pbRatio'] ?? json['pb_ratio'] ?? metricsMap['pbRatio'] ?? metricsMap['pb_ratio']);
    final eps = _optDouble(json['eps'] ?? metricsMap['eps']);
    final beta = _optDouble(json['beta'] ?? metricsMap['beta']);
    final divYield = _optDouble(
      json['dividendYieldPct'] ??
          json['dividend_yield_pct'] ??
          json['dividendYield'] ??
          metricsMap['dividendYieldPct'] ??
          metricsMap['dividend_yield_pct'],
    );
    final mcapCr = _optDouble(
      json['marketCapCr'] ??
          json['market_cap_cr'] ??
          metricsMap['marketCapCr'] ??
          metricsMap['market_cap_cr'],
    );
    final earningsYield = _optDouble(
      json['earningsYieldPct'] ??
          json['earnings_yield_pct'] ??
          metricsMap['earningsYieldPct'] ??
          metricsMap['earnings_yield_pct'],
    );
    final drawdownPct = _optDouble(
      json['drawdownFromHighPct'] ??
          json['drawdown_from_high_pct'] ??
          metricsMap['drawdownFromHighPct'] ??
          metricsMap['drawdown_from_high_pct'],
    );
    final yHigh = _optDouble(json['yearHigh'] ?? json['year_high'] ?? metricsMap['yearHigh']);
    final yLow = _optDouble(json['yearLow'] ?? json['year_low'] ?? metricsMap['yearLow']);

    final displayMetrics = <String, String>{};
    if (rawMetrics is Map) {
      const typedKeys = {
        'peRatio',
        'pe_ratio',
        'pbRatio',
        'pb_ratio',
        'eps',
        'beta',
        'dividendYieldPct',
        'dividend_yield_pct',
        'marketCapCr',
        'market_cap_cr',
        'marketCapBucket',
        'market_cap_bucket',
        'earningsYieldPct',
        'earnings_yield_pct',
        'drawdownFromHighPct',
        'drawdown_from_high_pct',
        'highToLowRatio',
        'high_to_low_ratio',
        'latestClose',
        'latest_close',
        'ltp',
        'yearHigh',
        'year_high',
        'yearLow',
        'year_low',
      };
      rawMetrics.forEach((k, v) {
        final key = k.toString();
        if (v != null && !typedKeys.contains(key)) {
          displayMetrics[key] = v.toString();
        }
      });
    }
    if (pe != null && !displayMetrics.containsKey('P/E')) {
      displayMetrics['P/E'] = '${pe.toStringAsFixed(1)}x';
    }
    if (pb != null && !displayMetrics.containsKey('P/B')) {
      displayMetrics['P/B'] = '${pb.toStringAsFixed(1)}x';
    }
    if (eps != null && !displayMetrics.containsKey('EPS')) {
      displayMetrics['EPS'] = '₹${eps.toStringAsFixed(1)}';
    }
    if (divYield != null && divYield > 0 && !displayMetrics.containsKey('Div Yield')) {
      displayMetrics['Div Yield'] = '${divYield.toStringAsFixed(2)}%';
    }
    if (beta != null && !displayMetrics.containsKey('Beta')) {
      displayMetrics['Beta'] = beta.toStringAsFixed(2);
    }
    if (mcapCr != null && !displayMetrics.containsKey('MCap')) {
      displayMetrics['MCap'] = mcapCr >= 1000
          ? '₹${(mcapCr / 1000).toStringAsFixed(1)}K Cr'
          : '₹${mcapCr.toStringAsFixed(0)} Cr';
    }

    final rawSectorGroup = _str(json['sectorGroup'] ?? json['sector_group']).toUpperCase();
    final bankNbfc = _boolVal(
      json['isBankNbfc'] ?? json['is_bank_nbfc'],
      rawSectorGroup == 'BANK_NBFC_INSURER',
    );
    final resolvedGroup = rawSectorGroup.isNotEmpty
        ? rawSectorGroup
        : (bankNbfc ? 'BANK_NBFC_INSURER' : 'NON_FINANCIAL');

    return FundamentalScanStock(
      symbol: _str(json['displaySymbol'] ?? json['symbol'] ?? json['ticker']),
      companyName: _str(json['companyName'] ?? json['company_name'] ?? json['name']),
      sector: _str(json['sector']),
      industry: _str(json['industry']),
      sectorGroup: resolvedGroup,
      isBankNbfc: bankNbfc,
      ltp: _optDouble(
        json['ltp'] ??
            json['price'] ??
            json['latestClose'] ??
            metricsMap['latestClose'] ??
            metricsMap['ltp'],
      ),
      changePct: _optDouble(json['changePct'] ?? json['change_pct'] ?? json['changePercent']),
      peRatio: pe,
      pbRatio: pb,
      eps: eps,
      beta: beta,
      dividendYieldPct: divYield,
      marketCapCr: mcapCr,
      earningsYieldPct: earningsYield,
      drawdownFromHighPct: drawdownPct,
      yearHigh: yHigh,
      yearLow: yLow,
      score: _optDouble(json['score']) ?? 0,
      marketCapBucket: _optStr(
        json['marketCapBucket'] ??
            json['market_cap_bucket'] ??
            metricsMap['marketCapBucket'],
      ),
      dataDate: _str(json['dataDate'] ?? json['data_date']),
      metrics: displayMetrics,
      whyQualifiedEn: _joinReasons(
        json['whyQualifiedEn'] ??
            json['why_qualified_en'] ??
            json['whyQualified'] ??
            json['why_qualified'],
      ),
      whyQualifiedKn: _optStr(json['whyQualifiedKn'] ?? json['why_qualified_kn']),
      risksEn: _joinReasons(json['risksEn'] ?? json['risks_en'] ?? json['risks']),
      risksKn: _optStr(json['risksKn'] ?? json['risks_kn']),
    );
  }

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'companyName': companyName,
        'sector': sector,
        'industry': industry,
        'sectorGroup': resolvedSectorGroup,
        'isBankNbfc': isFinancial,
        'ltp': ltp,
        'changePct': changePct,
        'peRatio': peRatio,
        'pbRatio': pbRatio,
        'eps': eps,
        'beta': beta,
        'dividendYieldPct': dividendYieldPct,
        'marketCapCr': marketCapCr,
        'earningsYieldPct': earningsYieldPct,
        'drawdownFromHighPct': drawdownFromHighPct,
        'yearHigh': yearHigh,
        'yearLow': yearLow,
        'score': score,
        'marketCapBucket': resolvedMarketCapBucket,
        'dataDate': dataDate,
        'metrics': metrics,
        'whyQualifiedEn': whyQualifiedEn,
        'whyQualifiedKn': whyQualifiedKn,
        'risksEn': risksEn,
        'risksKn': risksKn,
      };
}

class FundamentalScanFilterState {
  final String query;
  final String sectorGroup; // 'ALL' | 'NON_FINANCIAL' | 'BANK_NBFC_INSURER'
  final String? sector;
  final String marketCapBucket; // 'ALL' | 'LARGE' | 'MID' | 'SMALL'
  final Map<String, double> numericFilters;
  final String sortBy; // 'score' | 'marketCap' | 'peAsc' | 'pbAsc' | 'divYieldDesc' | 'betaAsc' | 'epsDesc'

  const FundamentalScanFilterState({
    this.query = '',
    this.sectorGroup = 'ALL',
    this.sector,
    this.marketCapBucket = 'ALL',
    this.numericFilters = const {},
    this.sortBy = 'score',
  });

  int get activeFilterCount {
    int count = 0;
    if (sectorGroup != 'ALL') count++;
    if (sector != null && sector!.trim().isNotEmpty) count++;
    if (marketCapBucket != 'ALL') count++;
    count += numericFilters.length;
    if (sortBy != 'score') count++;
    return count;
  }

  FundamentalScanFilterState copyWith({
    String? query,
    String? sectorGroup,
    String? sector,
    bool clearSector = false,
    String? marketCapBucket,
    Map<String, double>? numericFilters,
    String? sortBy,
  }) {
    return FundamentalScanFilterState(
      query: query ?? this.query,
      sectorGroup: sectorGroup ?? this.sectorGroup,
      sector: clearSector ? null : (sector ?? this.sector),
      marketCapBucket: marketCapBucket ?? this.marketCapBucket,
      numericFilters: numericFilters ?? this.numericFilters,
      sortBy: sortBy ?? this.sortBy,
    );
  }
}

/// Pure, deterministic filter & sort helper for Fundamental Scans stock rows.
List<FundamentalScanStock> applyFundamentalScanFilters(
  List<FundamentalScanStock> stocks,
  FundamentalScanFilterState filter,
) {
  final q = filter.query.trim().toLowerCase();
  final targetSector = filter.sector?.trim().toLowerCase();
  final group = filter.sectorGroup.toUpperCase();
  final bucket = filter.marketCapBucket.toUpperCase();

  final filtered = stocks.where((stock) {
    if (q.isNotEmpty) {
      final hay = '${stock.symbol} ${stock.companyName} ${stock.sector} ${stock.industry}'.toLowerCase();
      if (!hay.contains(q)) return false;
    }

    if (group == 'NON_FINANCIAL' && stock.isFinancial) return false;
    if (group == 'BANK_NBFC_INSURER' && !stock.isFinancial) return false;

    if (targetSector != null && targetSector.isNotEmpty) {
      if (stock.sector.trim().toLowerCase() != targetSector) return false;
    }

    if (bucket != 'ALL' && stock.resolvedMarketCapBucket != bucket) {
      return false;
    }

    for (final entry in filter.numericFilters.entries) {
      final k = entry.key;
      final limit = entry.value;
      switch (k) {
        case 'maxPe':
          if (stock.peRatio == null || stock.peRatio! > limit) return false;
          break;
        case 'minPe':
          if (stock.peRatio == null || stock.peRatio! < limit) return false;
          break;
        case 'maxPb':
          if (stock.pbRatio == null || stock.pbRatio! > limit) return false;
          break;
        case 'minPb':
          if (stock.pbRatio == null || stock.pbRatio! < limit) return false;
          break;
        case 'minEps':
          if (stock.eps == null || stock.eps! < limit) return false;
          break;
        case 'minDivYieldPct':
          if (stock.dividendYieldPct == null || stock.dividendYieldPct! < limit) return false;
          break;
        case 'maxBeta':
          if (stock.beta == null || stock.beta! > limit) return false;
          break;
        case 'minBeta':
          if (stock.beta == null || stock.beta! < limit) return false;
          break;
        case 'minEarningsYieldPct':
          if (stock.earningsYieldPct == null || stock.earningsYieldPct! < limit) return false;
          break;
        case 'minDrawdownPct':
          if (stock.drawdownFromHighPct == null || stock.drawdownFromHighPct! < limit) return false;
          break;
        case 'maxDrawdownPct':
          if (stock.drawdownFromHighPct == null || stock.drawdownFromHighPct! > limit) return false;
          break;
        case 'minMarketCapCr':
          if (stock.marketCapCr == null || stock.marketCapCr! < limit) return false;
          break;
        case 'maxMarketCapCr':
          if (stock.marketCapCr == null || stock.marketCapCr! > limit) return false;
          break;
        default:
          break;
      }
    }

    return true;
  }).toList();

  int compareNullableAsc(double? a, double? b, {bool positiveOnly = false}) {
    final validA = a != null && (!positiveOnly || a > 0);
    final validB = b != null && (!positiveOnly || b > 0);
    if (!validA && !validB) return 0;
    if (!validA) return 1;
    if (!validB) return -1;
    return a.compareTo(b);
  }

  int compareNullableDesc(double? a, double? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  switch (filter.sortBy) {
    case 'marketCap':
      filtered.sort((a, b) => compareNullableDesc(a.marketCapCr, b.marketCapCr));
      break;
    case 'peAsc':
      filtered.sort((a, b) => compareNullableAsc(a.peRatio, b.peRatio, positiveOnly: true));
      break;
    case 'pbAsc':
      filtered.sort((a, b) => compareNullableAsc(a.pbRatio, b.pbRatio, positiveOnly: true));
      break;
    case 'divYieldDesc':
      filtered.sort((a, b) => compareNullableDesc(a.dividendYieldPct, b.dividendYieldPct));
      break;
    case 'betaAsc':
      filtered.sort((a, b) => compareNullableAsc(a.beta, b.beta));
      break;
    case 'epsDesc':
      filtered.sort((a, b) => compareNullableDesc(a.eps, b.eps));
      break;
    case 'score':
    default:
      filtered.sort((a, b) => b.score.compareTo(a.score));
      break;
  }

  return filtered;
}

class FundamentalScanItem {
  /// Today's scan for Home: free scans first, so everyone can open it,
  /// rotating daily. Shared by "Scan of the day" and "Today's charts".
  static FundamentalScanItem? ofTheDay(
    List<FundamentalScanItem> scans, [
    DateTime? now,
  ]) {
    if (scans.isEmpty) return null;
    final pool = scans.where((s) => s.isFree).toList();
    final list = pool.isNotEmpty ? pool : scans;
    final day = (now ?? DateTime.now()).difference(DateTime(2026, 1, 1)).inDays;
    return list[day % list.length];
  }

  final String id;
  final String slug;
  final String titleEn;
  final String? titleKn;
  final String descriptionEn;
  final String? descriptionKn;
  final String category;
  final bool isFree;
  final bool? locked;
  final bool isBankNbfcAware;
  final String criteriaBadge;
  final String criteriaSummary;
  final String dataAsOf;
  final String sebiDisclaimer;
  final int matchCount;
  final int teaserCount;
  final List<String> availableSectors;
  final List<FundamentalScanFilterSpec> filterSpecs;
  final List<FundamentalScanStock> stocks;

  const FundamentalScanItem({
    required this.id,
    required this.slug,
    required this.titleEn,
    this.titleKn,
    required this.descriptionEn,
    this.descriptionKn,
    this.category = 'quality',
    required this.isFree,
    this.locked,
    this.isBankNbfcAware = true,
    this.criteriaBadge = 'Bank/NBFC Criteria Aware',
    this.criteriaSummary = '',
    this.dataAsOf = '',
    this.sebiDisclaimer =
        'Educational quantitative screen only — not an individualized buy/sell recommendation.',
    this.matchCount = 0,
    this.teaserCount = 0,
    this.availableSectors = const [],
    this.filterSpecs = const [],
    this.stocks = const [],
  });

  String titleFor(String lang) => _pickLocalized(lang, titleEn, titleKn);
  String descriptionFor(String lang) =>
      _pickLocalized(lang, descriptionEn, descriptionKn);

  bool isLockedFor(bool isPro) {
    if (isFree) return false;
    if (isPro) return false;
    return locked ?? true;
  }

  List<String> get resolvedAvailableSectors {
    if (availableSectors.isNotEmpty) return availableSectors;
    final set = <String>{};
    for (final s in stocks) {
      if (s.sector.trim().isNotEmpty) set.add(s.sector.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  List<FundamentalScanFilterSpec> get resolvedFilterSpecs =>
      filterSpecs.isNotEmpty ? filterSpecs : FundamentalScanFilterSpec.defaultSpecs;

  static String _parseCriteriaSummary(dynamic raw) {
    if (raw == null) return '';
    if (raw is String) return raw.trim();
    if (raw is Map) {
      final nonFin = raw['nonFinancial'];
      final bfsi = raw['bankNbfcInsurer'];
      final parts = <String>[];
      if (nonFin is List && nonFin.isNotEmpty) {
        parts.add('Non-BFSI: ${nonFin.take(2).join(', ')}');
      }
      if (bfsi is List && bfsi.isNotEmpty) {
        parts.add('BFSI: ${bfsi.take(2).join(', ')}');
      }
      return parts.join(' | ');
    }
    return raw.toString().trim();
  }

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

    final rawSectors = json['availableSectors'] ?? json['available_sectors'] ?? json['sectors'];
    final availableSectors = <String>[];
    if (rawSectors is List) {
      for (final item in rawSectors) {
        final s = _str(item);
        if (s.isNotEmpty && !availableSectors.contains(s)) {
          availableSectors.add(s);
        }
      }
    }

    final rawSpecs = json['filterSpecs'] ?? json['filter_specs'] ?? json['filters'];
    final filterSpecs = <FundamentalScanFilterSpec>[];
    if (rawSpecs is List) {
      for (final item in rawSpecs) {
        if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final kind = _str(m['kind'] ?? m['type']).toLowerCase();
          if (kind == 'select') continue;
          final parsed = FundamentalScanFilterSpec.fromJson(m);
          if (parsed.key.isNotEmpty) filterSpecs.add(parsed);
        }
      }
    }

    final totalMatches = _intVal(
      json['totalMatches'] ?? json['total_matches'] ?? json['matchCount'] ?? json['match_count'],
      stocks.length,
    );
    final teaserCount = _intVal(
      json['teaserCount'] ?? json['teaser_count'],
      totalMatches,
    );

    return FundamentalScanItem(
      id: _str(json['id'] ?? json['_id'], 'scan_${json.hashCode}'),
      slug: _str(json['slug'] ?? json['id']),
      titleEn: _str(json['titleEn'] ?? json['title_en'] ?? json['title'] ?? json['name']),
      titleKn: _optStr(json['titleKn'] ?? json['title_kn'] ?? json['nameKn']),
      descriptionEn: _str(json['descriptionEn'] ?? json['description_en'] ?? json['description']),
      descriptionKn: _optStr(json['descriptionKn'] ?? json['description_kn']),
      category: _str(json['category'], 'quality'),
      isFree: _boolVal(json['isFree'] ?? json['is_free'], false),
      locked: json.containsKey('locked') ? _boolVal(json['locked'], false) : null,
      isBankNbfcAware: _boolVal(
        json['isBankNbfcAware'] ??
            json['is_bank_nbfc_aware'] ??
            json['supportsFinancialCriteria'] ??
            json['bankNbfcCriteria'],
        true,
      ),
      criteriaBadge: _str(
        json['criteriaBadge'] ?? json['criteria_badge'],
        'Bank/NBFC Criteria Aware',
      ),
      criteriaSummary: _parseCriteriaSummary(
        json['criteriaSummary'] ?? json['criteria_summary'] ?? json['criteria'],
      ),
      dataAsOf: _str(json['dataAsOf'] ?? json['data_as_of'] ?? json['asOfDate'] ?? json['dataDate']),
      sebiDisclaimer: _str(
        json['sebiDisclaimer'] ??
            json['sebi_disclaimer'] ??
            json['noAutoBuyDisclaimer'] ??
            json['disclaimer'],
        'Educational quantitative screen only — not an individualized buy/sell recommendation.',
      ),
      matchCount: totalMatches,
      teaserCount: teaserCount,
      availableSectors: availableSectors,
      filterSpecs: filterSpecs,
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
        'category': category,
        'isFree': isFree,
        'locked': locked,
        'isBankNbfcAware': isBankNbfcAware,
        'criteriaBadge': criteriaBadge,
        'criteriaSummary': criteriaSummary,
        'dataAsOf': dataAsOf,
        'sebiDisclaimer': sebiDisclaimer,
        'matchCount': matchCount,
        'teaserCount': teaserCount,
        'availableSectors': availableSectors,
        'filterSpecs': filterSpecs.map((f) => f.toJson()).toList(),
        'stocks': stocks.map((s) => s.toJson()).toList(),
      };

  /// Curated fallback list of all 10 Fundamental Scans (2 Free + 8 Pro)
  /// used gracefully before `/api/fundamental-scans` is live or when offline.
  static List<FundamentalScanItem> fallbackScans() {
    const asOf = 'Latest EOD Filing';
    return const [
      FundamentalScanItem(
        id: 'scan_consistent_compounders',
        slug: 'consistent_compounders',
        titleEn: 'Consistent Compounders',
        titleKn: 'ನಿರಂತರ ಬೆಳವಣಿಗೆ ಕಂಪನಿಗಳು',
        descriptionEn:
            'Consistent capital efficiency, positive earnings, and disciplined volatility. Uses dedicated P/B & ROE rules for Banks & NBFCs.',
        descriptionKn:
            'ಸ್ಥಿರ ಲಾಭ, ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನ ಮತ್ತು ಕಡಿಮೆ ಏರಿಳಿತ ಹೊಂದಿರುವ ಬಲಿಷ್ಠ ಕಂಪನಿಗಳು. ಬ್ಯಾಂಕ್/NBFC ಗಳಿಗೆ ಪ್ರತ್ಯೇಕ ಮಾನದಂಡ.',
        category: 'quality',
        isFree: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Bank/NBFC Criteria Adjusted',
        criteriaSummary:
            'Non-BFSI: EPS > 0, P/E 5–55x, Beta <= 1.15 | BFSI: P/B 0.7–4.5x, P/E 6–32x',
        dataAsOf: asOf,
        matchCount: 4,
        teaserCount: 4,
        availableSectors: ['Banking', 'IT Services', 'Consumer Defensive', 'Industrials'],
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
        stocks: [
          FundamentalScanStock(
            symbol: 'HDFCBANK',
            companyName: 'HDFC Bank Ltd',
            sector: 'Banking',
            industry: 'Private Sector Bank',
            sectorGroup: 'BANK_NBFC_INSURER',
            isBankNbfc: true,
            ltp: 1742.50,
            changePct: 0.85,
            peRatio: 19.4,
            pbRatio: 2.8,
            eps: 89.8,
            beta: 0.92,
            dividendYieldPct: 1.15,
            marketCapCr: 1325000,
            score: 92,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '19.4x', 'P/B': '2.8x', 'ROE': '16.8%', 'GNPA': '1.3%'},
            whyQualifiedEn:
                'Qualified under BFSI screen: stable asset quality (GNPA < 2%), P/B within 0.7–4.5x, and low beta.',
            whyQualifiedKn:
                'BFSI ಮಾನದಂಡದಡಿ ಅರ್ಹತೆ: ಸ್ಥಿರ ಆಸ್ತಿ ಗುಣಮಟ್ಟ (GNPA < 2%) ಮತ್ತು ಉತ್ತಮ ROE.',
            risksEn: 'Deposit mobilization cost and NIM compression in tight liquidity cycles.',
            risksKn: 'ಠೇವಣಿ ವೆಚ್ಚ ಏರಿಕೆ ಮತ್ತು NIM ಒತ್ತಡದ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'TCS',
            companyName: 'Tata Consultancy Services',
            sector: 'IT Services',
            industry: 'IT Consulting',
            sectorGroup: 'NON_FINANCIAL',
            isBankNbfc: false,
            ltp: 4125.00,
            changePct: 0.42,
            peRatio: 29.8,
            pbRatio: 14.2,
            eps: 138.4,
            beta: 0.68,
            dividendYieldPct: 1.45,
            marketCapCr: 1492000,
            score: 90,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '29.8x', 'ROCE': '51.2%', 'Div Yield': '1.45%', 'Beta': '0.68'},
            whyQualifiedEn:
                'Net-debt-free balance sheet with industry-leading ROCE, strong cash conversion, and low beta.',
            whyQualifiedKn:
                'ಸಾಲಮುಕ್ತ ಬ್ಯಾಲೆನ್ಸ್ ಶೀಟ್, ಉನ್ನತ ROCE ಮತ್ತು ಬಲವಾದ ನಗದು ಪರಿವರ್ತನೆ.',
            risksEn: 'Global enterprise IT spending slowdown and currency volatility.',
            risksKn: 'ಜಾಗತಿಕ ಐಟಿ ವೆಚ್ಚ ಇಳಿಕೆ ಮತ್ತು ಕರೆನ್ಸಿ ಏರಿಳಿತದ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'ITC',
            companyName: 'ITC Ltd',
            sector: 'Consumer Defensive',
            industry: 'FMCG & Diversified',
            sectorGroup: 'NON_FINANCIAL',
            isBankNbfc: false,
            ltp: 468.20,
            changePct: 0.35,
            peRatio: 27.6,
            pbRatio: 7.9,
            eps: 16.9,
            beta: 0.62,
            dividendYieldPct: 2.95,
            marketCapCr: 584000,
            score: 88,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '27.6x', 'Div Yield': '2.95%', 'Beta': '0.62'},
            whyQualifiedEn:
                'Defensive cash-generative franchise with high dividend payout and sub-0.7 beta.',
            whyQualifiedKn:
                'ಬಲವಾದ ನಗದು ಹರಿವು, ಉತ್ತಮ ಡಿವಿಡೆಂಡ್ ಯೀಲ್ಡ್ ಮತ್ತು ಕಡಿಮೆ ಬೀಟಾ.',
            risksEn: 'Regulatory and excise duty sensitivity in core cigarette vertical.',
            risksKn: 'ತೆರಿಗೆ ಮತ್ತು ನಿಯಂತ್ರಣ ಬದಲಾವಣೆಗಳ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'KPITTECH',
            companyName: 'KPIT Technologies Ltd',
            sector: 'IT Services',
            industry: 'Auto Engineering R&D',
            sectorGroup: 'NON_FINANCIAL',
            isBankNbfc: false,
            ltp: 1410.00,
            changePct: 1.18,
            peRatio: 48.5,
            pbRatio: 12.1,
            eps: 29.1,
            beta: 1.08,
            dividendYieldPct: 0.45,
            marketCapCr: 38600,
            score: 82,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '48.5x', 'EPS': '₹29.1', 'Beta': '1.08'},
            whyQualifiedEn:
                'Consistent automotive software earnings trajectory with clean balance sheet.',
            whyQualifiedKn:
                'ಆಟೋಮೋಟಿವ್ ಸಾಫ್ಟ್‌ವೇರ್ ವಲಯದಲ್ಲಿ ಸ್ಥಿರ ಲಾಭದ ಬೆಳವಣಿಗೆ.',
            risksEn: 'Client concentration in global OEM R&D budgets.',
            risksKn: 'ಜಾಗತಿಕ ಆಟೋ OEM ಬಜೆಟ್ ಅವಲಂಬನೆ.',
          ),
        ],
      ),
      FundamentalScanItem(
        id: 'scan_quality_at_reasonable_valuation',
        slug: 'quality_at_reasonable_valuation',
        titleEn: 'Quality at Reasonable Valuation',
        titleKn: 'ಸಮಂಜಸ ಬೆಲೆಯಲ್ಲಿ ಗುಣಮಟ್ಟದ ಷೇರುಗಳು',
        descriptionEn:
            'Profitable companies trading near or below sector valuation medians with margin of safety.',
        descriptionKn:
            'ವಲಯದ ಸರಾಸರಿಗಿಂತ ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನದಲ್ಲಿ ಲಭ್ಯವಿರುವ ಲಾಭದಾಯಕ ಕಂಪನಿಗಳು.',
        category: 'valuation',
        isFree: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Bank/NBFC Criteria Adjusted',
        criteriaSummary: 'Non-BFSI: P/E <= 30x, P/B <= 5x | BFSI: P/B <= 2.8x, P/E <= 22x',
        dataAsOf: asOf,
        matchCount: 3,
        teaserCount: 3,
        availableSectors: ['Banking', 'IT Services', 'Energy'],
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
        stocks: [
          FundamentalScanStock(
            symbol: 'ICICIBANK',
            companyName: 'ICICI Bank Ltd',
            sector: 'Banking',
            industry: 'Private Sector Bank',
            sectorGroup: 'BANK_NBFC_INSURER',
            isBankNbfc: true,
            ltp: 1288.00,
            changePct: 0.94,
            peRatio: 18.6,
            pbRatio: 3.1,
            eps: 69.2,
            beta: 0.96,
            dividendYieldPct: 0.78,
            marketCapCr: 905000,
            score: 91,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '18.6x', 'P/B': '3.1x', 'ROE': '18.2%', 'CASA': '40.5%'},
            whyQualifiedEn:
                'Consistent loan-book compounding with disciplined provisioning coverage at reasonable P/E.',
            whyQualifiedKn:
                'ನಿರಂತರ ಸಾಲ ಬೆಳವಣಿಗೆ ಮತ್ತು ಸಮಂಜಸ P/E ನಲ್ಲಿ ಶಿಸ್ತಿನ ಪ್ರಾವಿಷನಿಂಗ್ ಕವರೇಜ್.',
            risksEn: 'Unsecured retail credit cycle normalization.',
            risksKn: 'ಅನ್‌ಸೆಕ್ಯೂರ್ಡ್ ರಿಟೇಲ್ ಸಾಲದ ಅಪಾಯ.',
          ),
          FundamentalScanStock(
            symbol: 'INFY',
            companyName: 'Infosys Ltd',
            sector: 'IT Services',
            industry: 'IT Consulting',
            sectorGroup: 'NON_FINANCIAL',
            isBankNbfc: false,
            ltp: 1895.00,
            changePct: 0.65,
            peRatio: 26.4,
            pbRatio: 8.6,
            eps: 71.8,
            beta: 0.78,
            dividendYieldPct: 2.15,
            marketCapCr: 786000,
            score: 87,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '26.4x', 'ROCE': '38.4%', 'Div Yield': '2.15%'},
            whyQualifiedEn:
                'High free-cash-flow payout discipline and strong large-deal pipeline below peak multiples.',
            whyQualifiedKn:
                'ಉನ್ನತ ಫ್ರೀ-ಕ್ಯಾಶ್-ಫ್ಲೋ ವಿತರಣೆ ಮತ್ತು ಬಲವಾದ ಡೀಲ್ ಪೈಪ್‌ಲೈನ್.',
            risksEn: 'Discretionary US/Europe tech budget delays.',
            risksKn: 'ಅಮೆರಿಕ/ಯುರೋಪ್ ಟೆಕ್ ಬಜೆಟ್ ವಿಳಂಬ.',
          ),
          FundamentalScanStock(
            symbol: 'COALINDIA',
            companyName: 'Coal India Ltd',
            sector: 'Energy',
            industry: 'Coal & Mining',
            sectorGroup: 'NON_FINANCIAL',
            isBankNbfc: false,
            ltp: 426.00,
            changePct: -0.25,
            peRatio: 7.4,
            pbRatio: 2.8,
            eps: 57.5,
            beta: 0.88,
            dividendYieldPct: 5.95,
            marketCapCr: 262500,
            score: 84,
            marketCapBucket: 'LARGE',
            metrics: {'P/E': '7.4x', 'P/B': '2.8x', 'Div Yield': '5.95%'},
            whyQualifiedEn:
                'Single-digit earnings multiple with strong cash reserves and high dividend yield.',
            whyQualifiedKn:
                'ಕಡಿಮೆ P/E, ಬಲವಾದ ನಗದು ಮೀಸಲು ಮತ್ತು ಉನ್ನತ ಡಿವಿಡೆಂಡ್ ಯೀಲ್ಡ್.',
            risksEn: 'Long-term energy transition and e-auction realization swings.',
            risksKn: 'ದೀರ್ಘಾವಧಿಯ ಇಂಧನ ಪರಿವರ್ತನೆ ಮತ್ತು ಇ-ಹರಾಜು ಬೆಲೆ ಏರಿಳಿತ.',
          ),
        ],
      ),
      FundamentalScanItem(
        id: 'scan_high_growth_companies',
        slug: 'high_growth_companies',
        titleEn: 'High-Growth Companies',
        titleKn: 'ವೇಗದ ಬೆಳವಣಿಗೆಯ ಕಂಪನಿಗಳು',
        descriptionEn:
            'Profitable expansion leaders showing strong earnings traction and market re-rating momentum.',
        descriptionKn: 'ಬಲವಾದ ಆದಾಯ ಮತ್ತು ಲಾಭದ ಬೆಳವಣಿಗೆ ತೋರಿಸುತ್ತಿರುವ ಕಂಪನಿಗಳು.',
        category: 'growth',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Bank/NBFC Aware',
        criteriaSummary: 'EPS >= ₹10, P/E 15–75x, Strong 52W expansion',
        dataAsOf: asOf,
        matchCount: 18,
        teaserCount: 18,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_improving_fundamentals',
        slug: 'improving_fundamentals',
        titleEn: 'Improving Fundamentals',
        titleKn: 'ಸುಧಾರಿಸುತ್ತಿರುವ ಮೂಲಭೂತ ಅಂಶಗಳು',
        descriptionEn:
            'Companies posting consecutive margin improvement and constructive price-strength recovery.',
        descriptionKn: 'ಲಾಭದಾಯಕತೆ ಮತ್ತು ಮಾರುಕಟ್ಟೆ ಬಲ ಸುಧಾರಿಸುತ್ತಿರುವ ಕಂಪನಿಗಳು.',
        category: 'momentum',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Bank/NBFC Aware',
        criteriaSummary: 'Positive EPS, P/E <= 35x, Beta <= 1.30',
        dataAsOf: asOf,
        matchCount: 14,
        teaserCount: 14,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_cash_flow_champions',
        slug: 'cash_flow_champions',
        titleEn: 'Cash Flow Champions',
        titleKn: 'ನಗದು ಹರಿವು ಚಾಂಪಿಯನ್ಸ್',
        descriptionEn:
            'Cash-generative franchises supporting consistent shareholder payouts; uses capital-return proxy for BFSI.',
        descriptionKn: 'ಬಲವಾದ ನಗದು ಹರಿವು ಮತ್ತು ಡಿವಿಡೆಂಡ್ ಸಾಮರ್ಥ್ಯ ಹೊಂದಿರುವ ಕಂಪನಿಗಳು.',
        category: 'cashflow',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Bank/NBFC Aware',
        criteriaSummary: 'Positive FCF / Div Yield >= 1.2%, P/E <= 35x',
        dataAsOf: asOf,
        matchCount: 16,
        teaserCount: 16,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_financial_red_flags',
        slug: 'financial_red_flags',
        titleEn: 'Financial Red Flags',
        titleKn: 'ಆರ್ಥಿಕ ಎಚ್ಚರಿಕೆ ಚಿಹ್ನೆಗಳು',
        descriptionEn:
            'Watchlist of stocks exhibiting earnings losses, stretched valuations, or elevated risk signals.',
        descriptionKn:
            'ನಷ್ಟ, ಅತಿಯಾದ ಮೌಲ್ಯಮಾಪನ ಅಥವಾ ಹೆಚ್ಚಿನ ಅಪಾಯದ ಸೂಚನೆ ಹೊಂದಿರುವ ಷೇರುಗಳ ಎಚ್ಚರಿಕೆ ಪಟ್ಟಿ.',
        category: 'risk',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Risk Watchlist',
        criteriaSummary: 'Negative EPS, P/E > 80x, D/E > 2.0x or Beta > 1.60',
        dataAsOf: asOf,
        matchCount: 22,
        teaserCount: 22,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_dividend_aristocrats',
        slug: 'dividend_aristocrats',
        titleEn: 'Dividend Yield & Stability Leaders',
        titleKn: 'ಡಿವಿಡೆಂಡ್ ಯೀಲ್ಡ್ ಮತ್ತು ಸ್ಥಿರತೆಯ ನಾಯಕರು',
        descriptionEn:
            'Profitable cash-distributing enterprises offering sustainable dividend yield with controlled drawdowns.',
        descriptionKn:
            'ಸ್ಥಿರ ಡಿವಿಡೆಂಡ್ ಯೀಲ್ಡ್ ಮತ್ತು ಕಡಿಮೆ ಏರಿಳಿತ ನೀಡುವ ಲಾಭದಾಯಕ ಕಂಪನಿಗಳು.',
        category: 'income',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Income & Yield',
        criteriaSummary: 'Div Yield >= 2.0%, Positive EPS, P/E <= 25x',
        dataAsOf: asOf,
        matchCount: 15,
        teaserCount: 15,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_low_volatility_defensives',
        slug: 'low_volatility_defensives',
        titleEn: 'Low-Beta Defensive Compounders',
        titleKn: 'ಕಡಿಮೆ ಬೀಟಾ ರಕ್ಷಣಾತ್ಮಕ ಕಂಪನಿಗಳು',
        descriptionEn:
            'Resilient franchises with Beta <= 0.85 designed to cushion portfolio volatility during corrections.',
        descriptionKn:
            'ಮಾರುಕಟ್ಟೆ ಕುಸಿತದ ಸಮಯದಲ್ಲಿ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ಸ್ಥಿರವಾಗಿಡುವ ಕಡಿಮೆ ಬೀಟಾ ಕಂಪನಿಗಳು.',
        category: 'defensive',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Low Volatility',
        criteriaSummary: 'Beta <= 0.85, Positive EPS, Market Cap >= ₹5,000 Cr',
        dataAsOf: asOf,
        matchCount: 19,
        teaserCount: 19,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_bfsi_fortress',
        slug: 'bfsi_fortress',
        titleEn: 'Fortress Banks & NBFCs',
        titleKn: 'ಬಲಿಷ್ಠ ಬ್ಯಾಂಕ್ ಮತ್ತು NBFC ಗಳು',
        descriptionEn:
            'Dedicated financial-sector screen evaluating Book Value, ROE, asset quality, and credit franchise scale.',
        descriptionKn:
            'P/B, ROE, ಆಸ್ತಿ ಗುಣಮಟ್ಟ ಮತ್ತು ಬಂಡವಾಳ ಸಮರ್ಪಕತೆ ಆಧಾರಿತ ವಿಶೇಷ ಬ್ಯಾಂಕ್/NBFC ಸ್ಕ್ರೀನ್.',
        category: 'bfsi',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • BFSI Dedicated',
        criteriaSummary: 'BFSI Only: P/B 0.8–3.8x, P/E <= 26x, Scale >= ₹5,000 Cr',
        dataAsOf: asOf,
        matchCount: 12,
        teaserCount: 12,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
      FundamentalScanItem(
        id: 'scan_emerging_smallcaps',
        slug: 'emerging_smallcaps',
        titleEn: 'Emerging Small-Cap Value & Growth',
        titleKn: 'ಉದಯೋನ್ಮುಖ ಸ್ಮಾಲ್-ಕ್ಯಾಪ್ ಮೌಲ್ಯ ಮತ್ತು ಬೆಳವಣಿಗೆ',
        descriptionEn:
            'Profitable small-cap and emerging mid-cap businesses with disciplined valuation and earnings traction.',
        descriptionKn:
            'ಸಮಂಜಸ ಮೌಲ್ಯಮಾಪನ ಮತ್ತು ಲಾಭದ ಬೆಳವಣಿಗೆ ಹೊಂದಿರುವ ಸ್ಮಾಲ್-ಕ್ಯಾಪ್ ಕಂಪನಿಗಳು.',
        category: 'smallcap',
        isFree: false,
        locked: true,
        isBankNbfcAware: true,
        criteriaBadge: 'Pro • Small & Mid Cap',
        criteriaSummary: 'MCap ₹500–20,000 Cr, Positive EPS, P/E <= 32x',
        dataAsOf: asOf,
        matchCount: 17,
        teaserCount: 17,
        filterSpecs: FundamentalScanFilterSpec.defaultSpecs,
      ),
    ];
  }
}

// =============================================================================
// Phase 3 Models: Daily Poll + Streak, Community Q&A, Watchlist & Smart Alerts
// =============================================================================

class PollOption {
  final String id;
  final String labelEn;
  final String? labelKn;
  final int votes;
  final double percentage;

  const PollOption({
    required this.id,
    required this.labelEn,
    this.labelKn,
    this.votes = 0,
    this.percentage = 0,
  });

  String labelFor(String lang) => _pickLocalized(lang, labelEn, labelKn);

  PollOption copyWith({int? votes, double? percentage}) {
    return PollOption(
      id: id,
      labelEn: labelEn,
      labelKn: labelKn,
      votes: votes ?? this.votes,
      percentage: percentage ?? this.percentage,
    );
  }

  factory PollOption.fromJson(Map<String, dynamic> json) {
    return PollOption(
      id: _str(json['id'] ?? json['optionId'] ?? json['key'], 'opt_${json.hashCode}'),
      labelEn: _str(json['labelEn'] ?? json['label_en'] ?? json['label'] ?? json['text']),
      labelKn: _optStr(json['labelKn'] ?? json['label_kn'] ?? json['textKn']),
      votes: _intVal(json['votes'] ?? json['count'], 0),
      percentage: _optDouble(json['percentage'] ?? json['pct'] ?? json['percent']) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'labelEn': labelEn,
        'labelKn': labelKn,
        'votes': votes,
        'percentage': percentage,
      };
}

class PollStreakInfo {
  final int currentStreak;
  final int longestStreak;
  final int monthlyFreezesRemaining;
  final int monthlyFreezesTotal;
  final bool freezeUsedThisMonth;
  final bool votedToday;
  final String? lastVotedDate;

  const PollStreakInfo({
    this.currentStreak = 0,
    this.longestStreak = 0,
    this.monthlyFreezesRemaining = 1,
    this.monthlyFreezesTotal = 1,
    this.freezeUsedThisMonth = false,
    this.votedToday = false,
    this.lastVotedDate,
  });

  factory PollStreakInfo.fromJson(Map<String, dynamic> json) {
    final freezesTotal = _intVal(
      json['monthlyFreezesTotal'] ?? json['monthly_freezes_total'] ?? json['freezesTotal'],
      1,
    );
    final freezesRemaining = _intVal(
      json['monthlyFreezesRemaining'] ??
          json['monthly_freezes_remaining'] ??
          json['monthlyFreezeRemaining'] ??
          json['freezesRemaining'] ??
          json['streakFreezesLeft'],
      freezesTotal,
    );
    return PollStreakInfo(
      currentStreak: _intVal(
        json['currentStreak'] ??
            json['current_streak'] ??
            json['streakDays'] ??
            json['streak_days'] ??
            json['streak'] ??
            json['days'],
        0,
      ),
      longestStreak: _intVal(
        json['longestStreak'] ?? json['longest_streak'] ?? json['bestStreak'],
        0,
      ),
      monthlyFreezesRemaining: freezesRemaining,
      monthlyFreezesTotal: freezesTotal,
      freezeUsedThisMonth: _boolVal(
        json['freezeUsedThisMonth'] ?? json['freeze_used_this_month'],
        freezesRemaining < freezesTotal,
      ),
      votedToday: _boolVal(json['votedToday'] ?? json['voted_today'], false),
      lastVotedDate: _optStr(json['lastVotedDate'] ?? json['last_voted_date']),
    );
  }

  Map<String, dynamic> toJson() => {
        'currentStreak': currentStreak,
        'longestStreak': longestStreak,
        'monthlyFreezesRemaining': monthlyFreezesRemaining,
        'monthlyFreezesTotal': monthlyFreezesTotal,
        'freezeUsedThisMonth': freezeUsedThisMonth,
        'votedToday': votedToday,
        'lastVotedDate': lastVotedDate,
      };
}

class MarketPulsePoll {
  final String id;
  final String date;
  final String questionEn;
  final String? questionKn;
  final String category;
  final List<PollOption> options;
  final int totalVotes;
  final String? userVotedOptionId;
  final PollStreakInfo streak;
  final String? insightEn;
  final String? insightKn;

  const MarketPulsePoll({
    required this.id,
    required this.date,
    required this.questionEn,
    this.questionKn,
    this.category = 'MARKET PULSE',
    required this.options,
    this.totalVotes = 0,
    this.userVotedOptionId,
    this.streak = const PollStreakInfo(),
    this.insightEn,
    this.insightKn,
  });

  bool get hasVoted => userVotedOptionId != null && userVotedOptionId!.isNotEmpty;
  String questionFor(String lang) => _pickLocalized(lang, questionEn, questionKn);
  String? insightFor(String lang) {
    if (lang == 'kn' && insightKn != null && insightKn!.trim().isNotEmpty) {
      return insightKn;
    }
    return insightEn;
  }

  MarketPulsePoll applyLocalVote(String optionId, {required DateTime now}) {
    if (userVotedOptionId == optionId) return this;
    final previousId = userVotedOptionId;
    final updatedCounts = <PollOption>[];
    int total = 0;

    for (final opt in options) {
      int v = opt.votes;
      if (opt.id == previousId && v > 0) v -= 1;
      if (opt.id == optionId) v += 1;
      total += v;
      updatedCounts.add(opt.copyWith(votes: v));
    }

    final normalized = updatedCounts.map((opt) {
      final pct = total > 0 ? (opt.votes * 100.0 / total) : 0.0;
      return opt.copyWith(percentage: double.parse(pct.toStringAsFixed(1)));
    }).toList();

    final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final alreadyCountedToday = streak.votedToday || streak.lastVotedDate == todayKey;
    final nextStreakCount = alreadyCountedToday
        ? (streak.currentStreak > 0 ? streak.currentStreak : 1)
        : streak.currentStreak + 1;
    final nextLongest = nextStreakCount > streak.longestStreak
        ? nextStreakCount
        : streak.longestStreak;

    return MarketPulsePoll(
      id: id,
      date: date,
      questionEn: questionEn,
      questionKn: questionKn,
      category: category,
      options: normalized,
      totalVotes: total,
      userVotedOptionId: optionId,
      streak: PollStreakInfo(
        currentStreak: nextStreakCount,
        longestStreak: nextLongest,
        monthlyFreezesRemaining: streak.monthlyFreezesRemaining,
        monthlyFreezesTotal: streak.monthlyFreezesTotal,
        freezeUsedThisMonth: streak.freezeUsedThisMonth,
        votedToday: true,
        lastVotedDate: todayKey,
      ),
      insightEn: insightEn,
      insightKn: insightKn,
    );
  }

  factory MarketPulsePoll.fallback(DateTime now) {
    final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return MarketPulsePoll(
      id: 'poll_$todayKey',
      date: todayKey,
      questionEn: 'Where do you see Nifty 50 heading over the next 2 weeks?',
      questionKn: 'ಮುಂದಿನ 2 ವಾರಗಳಲ್ಲಿ ನಿಫ್ಟಿ 50 ದಿಕ್ಕು ಹೇಗಿರುತ್ತದೆ ಎಂದು ನೀವು ಭಾವಿಸುತ್ತೀರಿ?',
      category: 'DAILY MARKET PULSE',
      totalVotes: 248,
      options: const [
        PollOption(
          id: 'bullish',
          labelEn: 'Bullish — Buy on dips',
          labelKn: 'ಬುಲಿಶ್ — ಕುಸಿತದಲ್ಲಿ ಖರೀದಿ',
          votes: 132,
          percentage: 53.2,
        ),
        PollOption(
          id: 'sideways',
          labelEn: 'Sideways consolidation',
          labelKn: 'ಸ್ಥಿರ / ರೇಂಜ್-ಬೌಂಡ್',
          votes: 74,
          percentage: 29.8,
        ),
        PollOption(
          id: 'cautious',
          labelEn: 'Cautious — Waiting in cash',
          labelKn: 'ಎಚ್ಚರಿಕೆ — ನಗದು ಕಾಯ್ದುಕೊಳ್ಳುವುದು',
          votes: 42,
          percentage: 17.0,
        ),
      ],
      streak: const PollStreakInfo(
        currentStreak: 0,
        longestStreak: 0,
        monthlyFreezesRemaining: 1,
        monthlyFreezesTotal: 1,
      ),
      insightEn: 'Community sentiment is educational only — always align trades with your risk plan.',
      insightKn: 'ಸಮುದಾಯದ ಅಭಿಪ್ರಾಯ ಶೈಕ್ಷಣಿಕ ಮಾತ್ರ — ನಿಮ್ಮ ರಿಸ್ಕ್ ಯೋಜನೆಯಂತೆ ಹೂಡಿಕೆ ಮಾಡಿ.',
    );
  }

  factory MarketPulsePoll.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'] ?? json['choices'] ?? const [];
    final parsedOptions = <PollOption>[];
    int computedTotal = 0;
    if (rawOptions is List) {
      for (final item in rawOptions) {
        if (item is Map) {
          final opt = PollOption.fromJson(Map<String, dynamic>.from(item));
          computedTotal += opt.votes;
          parsedOptions.add(opt);
        }
      }
    }
    final totalVotes = _intVal(json['totalVotes'] ?? json['total_votes'], computedTotal);

    // Ensure percentages are populated even if backend only returned vote counts.
    final normalizedOptions = parsedOptions.map((opt) {
      if (opt.percentage > 0 || totalVotes <= 0) return opt;
      final pct = opt.votes * 100.0 / totalVotes;
      return opt.copyWith(percentage: double.parse(pct.toStringAsFixed(1)));
    }).toList();

    final streakMap = json['streak'] ?? json['userStreak'] ?? json['user_streak'];
    final streak = streakMap is Map
        ? PollStreakInfo.fromJson(Map<String, dynamic>.from(streakMap))
        : const PollStreakInfo();

    return MarketPulsePoll(
      id: _str(json['id'] ?? json['_id'] ?? json['pollId'], 'poll_today'),
      date: _str(json['date'] ?? json['pollDate'], ''),
      questionEn: _str(json['questionEn'] ?? json['question_en'] ?? json['question']),
      questionKn: _optStr(json['questionKn'] ?? json['question_kn']),
      category: _str(json['category'], 'DAILY MARKET PULSE'),
      options: normalizedOptions,
      totalVotes: totalVotes,
      userVotedOptionId: _optStr(
        json['userVotedOptionId'] ??
            json['user_voted_option_id'] ??
            json['userSelectedOptionId'] ??
            json['user_selected_option_id'] ??
            json['selectedOptionId'] ??
            json['myVote'],
      ),
      streak: streak,
      insightEn: _optStr(
        json['insightEn'] ??
            json['insight_en'] ??
            json['insight'] ??
            json['resultNote'] ??
            json['result_note'],
      ),
      insightKn: _optStr(
        json['insightKn'] ??
            json['insight_kn'] ??
            json['resultNoteKn'] ??
            json['result_note_kn'],
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'questionEn': questionEn,
        'questionKn': questionKn,
        'category': category,
        'options': options.map((o) => o.toJson()).toList(),
        'totalVotes': totalVotes,
        'userVotedOptionId': userVotedOptionId,
        'streak': streak.toJson(),
        'insightEn': insightEn,
        'insightKn': insightKn,
      };
}

class CommunityQaItem {
  final String id;
  final String questionEn;
  final String? questionKn;
  final String category;
  final String authorName;
  final DateTime createdAt;
  final int upvotes;
  final bool hasUpvoted;
  final String status; // 'ANSWERED' | 'PENDING'
  final String? answerEn;
  final String? answerKn;
  final String answeredBy;
  final DateTime? answeredAt;
  final String? audioUrl;
  final String? audioUrlEn;
  final String? audioUrlKn;
  final int audioDurationSec;

  const CommunityQaItem({
    required this.id,
    required this.questionEn,
    this.questionKn,
    this.category = 'General',
    this.authorName = 'TIDI Member',
    required this.createdAt,
    this.upvotes = 0,
    this.hasUpvoted = false,
    this.status = 'PENDING',
    this.answerEn,
    this.answerKn,
    this.answeredBy = 'Manoj Kumar • TIDI Wealth',
    this.answeredAt,
    this.audioUrl,
    this.audioUrlEn,
    this.audioUrlKn,
    this.audioDurationSec = 75,
  });

  bool get isAnswered =>
      status.toUpperCase() == 'ANSWERED' ||
      (answerEn != null && answerEn!.trim().isNotEmpty) ||
      hasAudioReply;

  bool get hasAudioReply =>
      (audioUrl != null && audioUrl!.isNotEmpty) ||
      (audioUrlEn != null && audioUrlEn!.isNotEmpty) ||
      (audioUrlKn != null && audioUrlKn!.isNotEmpty);

  String questionFor(String lang) => _pickLocalized(lang, questionEn, questionKn);

  String answerFor(String lang) =>
      _pickLocalized(lang, answerEn ?? '', answerKn);

  String? audioUrlFor(String lang) {
    if (lang == 'kn' && audioUrlKn != null && audioUrlKn!.isNotEmpty) {
      return audioUrlKn;
    }
    if (audioUrlEn != null && audioUrlEn!.isNotEmpty) return audioUrlEn;
    if (audioUrl != null && audioUrl!.isNotEmpty) return audioUrl;
    return audioUrlKn;
  }

  MorningBriefing toAudioBriefing() {
    return MorningBriefing(
      id: 'qa_audio_$id',
      titleEn: 'Ask Manoj: $questionEn',
      titleKn: questionKn != null ? 'ಮನೋಜ್‌ಗೆ ಕೇಳಿ: $questionKn' : null,
      summaryEn: answerEn ?? 'Voice reply by Manoj Kumar',
      summaryKn: answerKn,
      speaker: answeredBy,
      publishedAt: answeredAt ?? createdAt,
      durationSec: audioDurationSec,
      audioUrl: audioUrl,
      audioUrlEn: audioUrlEn,
      audioUrlKn: audioUrlKn,
      clipType: 'why_i_picked',
    );
  }

  CommunityQaItem copyWith({
    int? upvotes,
    bool? hasUpvoted,
  }) {
    return CommunityQaItem(
      id: id,
      questionEn: questionEn,
      questionKn: questionKn,
      category: category,
      authorName: authorName,
      createdAt: createdAt,
      upvotes: upvotes ?? this.upvotes,
      hasUpvoted: hasUpvoted ?? this.hasUpvoted,
      status: status,
      answerEn: answerEn,
      answerKn: answerKn,
      answeredBy: answeredBy,
      answeredAt: answeredAt,
      audioUrl: audioUrl,
      audioUrlEn: audioUrlEn,
      audioUrlKn: audioUrlKn,
      audioDurationSec: audioDurationSec,
    );
  }

  factory CommunityQaItem.fromJson(Map<String, dynamic> json) {
    final answerEn = _optStr(
      json['answerEn'] ??
          json['answer_en'] ??
          json['answerText'] ??
          json['answer_text'] ??
          json['answer'],
    );
    final answerKn = _optStr(
      json['answerKn'] ??
          json['answer_kn'] ??
          json['answerTextKn'] ??
          json['answer_text_kn'],
    );
    final audioUrl = _optStr(
      json['audioUrl'] ??
          json['audio_url'] ??
          json['answerAudioUrl'] ??
          json['answer_audio_url'],
    );
    final hasAnswerContent = (answerEn != null && answerEn.isNotEmpty) ||
        (audioUrl != null && audioUrl.isNotEmpty);
    final rawStatus = _str(
      json['status'],
      hasAnswerContent ? 'ANSWERED' : 'PENDING',
    ).toUpperCase();

    return CommunityQaItem(
      id: _str(json['id'] ?? json['_id'], 'qa_${json.hashCode}'),
      questionEn: _str(json['questionEn'] ?? json['question_en'] ?? json['question']),
      questionKn: _optStr(json['questionKn'] ?? json['question_kn']),
      category: _str(json['category'], 'Portfolio'),
      authorName: _str(json['authorName'] ?? json['author_name'] ?? json['askedBy'], 'TIDI Member'),
      createdAt: DateTime.tryParse(
            _str(json['createdAt'] ?? json['created_at'] ?? json['dateCreated']),
          ) ??
          DateTime.now(),
      upvotes: _intVal(json['upvotes'] ?? json['upvoteCount'] ?? json['upvote_count'], 0),
      hasUpvoted: _boolVal(json['hasUpvoted'] ?? json['has_upvoted'] ?? json['upvoted'], false),
      status: rawStatus,
      answerEn: answerEn,
      answerKn: answerKn,
      // Starter samples were written by the TIDI team, not answered by Manoj.
      answeredBy: _str(
        json['answeredBy'] ?? json['answered_by'],
        _str(json['authorName'] ?? json['author_name'], '').startsWith('Sample question')
            ? 'TIDI team'
            : 'Manoj Kumar • TIDI Wealth',
      ),
      answeredAt: DateTime.tryParse(_str(json['answeredAt'] ?? json['answered_at'])),
      audioUrl: audioUrl,
      audioUrlEn: _optStr(json['audioUrlEn'] ?? json['audio_url_en']),
      audioUrlKn: _optStr(json['audioUrlKn'] ?? json['audio_url_kn']),
      audioDurationSec: _intVal(json['audioDurationSec'] ?? json['audio_duration_sec'], 75),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'questionEn': questionEn,
        'questionKn': questionKn,
        'category': category,
        'authorName': authorName,
        'createdAt': createdAt.toIso8601String(),
        'upvotes': upvotes,
        'hasUpvoted': hasUpvoted,
        'status': status,
        'answerEn': answerEn,
        'answerKn': answerKn,
        'answeredBy': answeredBy,
        'answeredAt': answeredAt?.toIso8601String(),
        'audioUrl': audioUrl,
        'audioUrlEn': audioUrlEn,
        'audioUrlKn': audioUrlKn,
        'audioDurationSec': audioDurationSec,
      };
}

class CommunityQaResponse {
  final List<CommunityQaItem> items;
  final int freeVisibleLimit;
  final int totalCount;

  const CommunityQaResponse({
    required this.items,
    this.freeVisibleLimit = 3,
    this.totalCount = 0,
  });

  /// Fixture data for tests only; the app never shows it to users.
  @visibleForTesting
  static List<CommunityQaItem> fallbackItems() {
    final now = DateTime.now();
    return [
      CommunityQaItem(
        id: 'qa_1',
        questionEn: 'How should I evaluate private banks differently from manufacturing stocks?',
        questionKn: 'ತಯಾರಿಕಾ ಕಂಪನಿಗಳಿಗಿಂತ ಖಾಸಗಿ ಬ್ಯಾಂಕುಗಳನ್ನು ಹೇಗೆ ವಿಭಿನ್ನವಾಗಿ ವಿಶ್ಲೇಷಿಸಬೇಕು?',
        category: 'Fundamentals',
        authorName: 'Ramesh K. • Bengaluru',
        createdAt: now.subtract(const Duration(days: 1)),
        upvotes: 42,
        status: 'ANSWERED',
        answerEn:
            'For Banks & NBFCs, deposits are raw material—so avoid Debt/Equity or FCF filters. Focus on P/B vs ROE, GNPA/NNPA stability, CASA ratio, and capital adequacy (CRAR).',
        answerKn:
            'ಬ್ಯಾಂಕ್ ಮತ್ತು NBFC ಗಳಿಗೆ ಠೇವಣಿಗಳು ಕಚ್ಚಾ ವಸ್ತುವಾಗಿರುವುದರಿಂದ Debt/Equity ಬಳಸಬೇಡಿ. P/B vs ROE, GNPA/NNPA ಸ್ಥಿರತೆ ಮತ್ತು CRAR ಗಮನಿಸಿ.',
        answeredAt: now.subtract(const Duration(hours: 18)),
        audioDurationSec: 65,
      ),
      CommunityQaItem(
        id: 'qa_2',
        questionEn: 'When should I rebalance a Model Portfolio during volatile markets?',
        questionKn: 'ಏರಿಳಿತದ ಮಾರುಕಟ್ಟೆಯಲ್ಲಿ ಮಾಡೆಲ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊವನ್ನು ಯಾವಾಗ ಮರುಸಮತೋಲನ ಮಾಡಬೇಕು?',
        category: 'Portfolio',
        authorName: 'Sneha M. • Mysuru',
        createdAt: now.subtract(const Duration(days: 2)),
        upvotes: 36,
        status: 'ANSWERED',
        answerEn:
            'Stick to the scheduled rebalance alert rather than reacting to intraday swings. Rebalancing systematically trims overheated weights and reallocates to higher-conviction ideas.',
        answerKn:
            'ದಿನದ ಏರಿಳಿತಗಳಿಗೆ ಪ್ರತಿಕ್ರಿಯಿಸುವ ಬದಲು ನಿಗದಿತ ಮರುಸಮತೋಲನ ಸೂಚನೆಯನ್ನು ಅನುಸರಿಸಿ.',
        answeredAt: now.subtract(const Duration(days: 1, hours: 6)),
        audioDurationSec: 72,
      ),
      CommunityQaItem(
        id: 'qa_3',
        questionEn: 'Is SIP better than lump-sum when Nifty P/E is above its 5-year average?',
        questionKn: 'ನಿಫ್ಟಿ P/E 5-ವರ್ಷದ ಸರಾಸರಿಗಿಂತ ಹೆಚ್ಚಿರುವಾಗ SIP ಉತ್ತಮವೇ ಅಥವಾ ಲಂಪ್-ಸಮ್ ಉತ್ತಮವೇ?',
        category: 'SIP & Planning',
        authorName: 'Praveen R. • Hubballi',
        createdAt: now.subtract(const Duration(days: 3)),
        upvotes: 29,
        status: 'ANSWERED',
        answerEn:
            'Staggered SIP or 3–6 month STP reduces timing regret when valuations are stretched, while keeping your long-term equity allocation compounding.',
        answerKn:
            'ಮೌಲ್ಯಮಾಪನ ಹೆಚ್ಚಿರುವಾಗ SIP ಅಥವಾ 3–6 ತಿಂಗಳ STP ಸಮಯದ ಅಪಾಯವನ್ನು ಕಡಿಮೆ ಮಾಡುತ್ತದೆ.',
        answeredAt: now.subtract(const Duration(days: 2)),
        audioDurationSec: 58,
      ),
      CommunityQaItem(
        id: 'qa_4',
        questionEn: 'How do you spot early working-capital red flags in midcap industrials?',
        questionKn: 'ಮಿಡ್‌ಕ್ಯಾಪ್ ಕಂಪನಿಗಳಲ್ಲಿ ವರ್ಕಿಂಗ್ ಕ್ಯಾಪಿಟಲ್ ಎಚ್ಚರಿಕೆ ಚಿಹ್ನೆಗಳನ್ನು ಹೇಗೆ ಗುರುತಿಸುವುದು?',
        category: 'Fundamentals',
        authorName: 'Arvind S. • Mangaluru',
        createdAt: now.subtract(const Duration(days: 4)),
        upvotes: 24,
        status: 'ANSWERED',
        answerEn:
            'Watch receivable days rising faster than revenue for 3+ quarters combined with operating cash flow lagging PAT consistently.',
        answerKn:
            'ಆದಾಯಕ್ಕಿಂತ ವೇಗವಾಗಿ ರಿಸೀವಬಲ್ ದಿನಗಳು ಹೆಚ್ಚಾಗುವುದು ಮತ್ತು OCF < PAT ಆಗಿರುವುದನ್ನು ಗಮನಿಸಿ.',
        answeredAt: now.subtract(const Duration(days: 3)),
        audioDurationSec: 84,
      ),
      CommunityQaItem(
        id: 'qa_5',
        questionEn: 'Should I hold both a Large-Cap ETF and a curated Model Portfolio?',
        questionKn: 'ಲಾರ್ಜ್-ಕ್ಯಾಪ್ ETF ಮತ್ತು ಮಾಡೆಲ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ ಎರಡನ್ನೂ ಇಟ್ಟುಕೊಳ್ಳಬೇಕೇ?',
        category: 'Portfolio',
        authorName: 'Kavitha N. • Bengaluru',
        createdAt: now.subtract(const Duration(hours: 6)),
        upvotes: 17,
        status: 'PENDING',
      ),
    ];
  }
}

/// Pure gating helper for "Ask Manoj" Q&A (Free vs Pro).
class AskManojQaGate {
  static const int defaultFreeAnsweredLimit = 3;

  static bool canSubmitQuestion({required bool isPro}) => isPro;
  static bool canUpvoteQuestion({required bool isPro}) => isPro;

  /// Free users see at most [freeLimit] answered questions; Pro users see the
  /// full queue (both answered and pending questions).
  static List<CommunityQaItem> visibleItems(
    List<CommunityQaItem> allItems, {
    required bool isPro,
    int freeLimit = defaultFreeAnsweredLimit,
  }) {
    if (isPro) return List<CommunityQaItem>.from(allItems);
    return allItems.where((q) => q.isAnswered).take(freeLimit).toList();
  }

  static int lockedItemCount(
    List<CommunityQaItem> allItems, {
    required bool isPro,
    int freeLimit = defaultFreeAnsweredLimit,
  }) {
    if (isPro) return 0;
    final visible = visibleItems(allItems, isPro: false, freeLimit: freeLimit).length;
    return (allItems.length - visible).clamp(0, allItems.length);
  }
}

class WatchlistItem {
  final String symbol;
  final String exchange;
  final String companyName;
  final String sector;
  final double? ltp;
  final DateTime addedAt;

  const WatchlistItem({
    required this.symbol,
    this.exchange = 'NSE',
    this.companyName = '',
    this.sector = '',
    this.ltp,
    required this.addedAt,
  });

  factory WatchlistItem.fromJson(Map<String, dynamic> json) {
    return WatchlistItem(
      symbol: _str(json['symbol'] ?? json['ticker']).toUpperCase(),
      exchange: _str(json['exchange'], 'NSE').toUpperCase(),
      companyName: _str(json['companyName'] ?? json['company_name'] ?? json['name']),
      sector: _str(json['sector']),
      ltp: _optDouble(json['ltp'] ?? json['price']),
      addedAt: DateTime.tryParse(_str(json['addedAt'] ?? json['added_at'] ?? json['createdAt'])) ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'exchange': exchange,
        'companyName': companyName,
        'sector': sector,
        'ltp': ltp,
        'addedAt': addedAt.toIso8601String(),
      };
}

class SmartAlertItem {
  static const String typePriceAbove = 'PRICE_ABOVE';
  static const String typePriceBelow = 'PRICE_BELOW';
  static const String typeResultsFiling = 'RESULTS_FILING';
  static const String typeResearchUpdate = 'RESEARCH_UPDATE';

  static const List<String> supportedTypes = [
    typePriceAbove,
    typePriceBelow,
    typeResultsFiling,
    typeResearchUpdate,
  ];

  final String id;
  final String symbol;
  final String exchange;
  final String alertType;
  final double? targetPrice;
  final String note;
  final bool isActive;
  final DateTime createdAt;
  final DateTime? triggeredAt;

  const SmartAlertItem({
    required this.id,
    required this.symbol,
    this.exchange = 'NSE',
    required this.alertType,
    this.targetPrice,
    this.note = '',
    this.isActive = true,
    required this.createdAt,
    this.triggeredAt,
  });

  String typeLabelFor(String lang) {
    final isKn = lang == 'kn';
    switch (alertType.toUpperCase()) {
      case typePriceAbove:
        return isKn ? 'ಬೆಲೆ ಮೇಲಕ್ಕೆ' : 'Price Above';
      case typePriceBelow:
        return isKn ? 'ಬೆಲೆ ಕೆಳಕ್ಕೆ' : 'Price Below';
      case typeResultsFiling:
        return isKn ? 'ಫಲಿತಾಂಶ ಫೈಲಿಂಗ್' : 'Results Filing';
      case typeResearchUpdate:
        return isKn ? 'ಸಂಶೋಧನಾ ಅಪ್‌ಡೇಟ್' : 'Research Update';
      default:
        return alertType;
    }
  }

  bool get requiresTargetPrice =>
      alertType.toUpperCase() == typePriceAbove ||
      alertType.toUpperCase() == typePriceBelow;

  factory SmartAlertItem.fromJson(Map<String, dynamic> json) {
    return SmartAlertItem(
      id: _str(json['id'] ?? json['_id'], 'alert_${json.hashCode}'),
      symbol: _str(json['symbol'] ?? json['ticker']).toUpperCase(),
      exchange: _str(json['exchange'], 'NSE').toUpperCase(),
      alertType: _str(json['alertType'] ?? json['alert_type'] ?? json['type'], typePriceAbove)
          .toUpperCase(),
      targetPrice: _optDouble(json['targetPrice'] ?? json['target_price'] ?? json['price']),
      note: _str(json['note'] ?? json['message']),
      isActive: _boolVal(json['isActive'] ?? json['is_active'], true),
      createdAt: DateTime.tryParse(_str(json['createdAt'] ?? json['created_at'])) ?? DateTime.now(),
      triggeredAt: DateTime.tryParse(_str(json['triggeredAt'] ?? json['triggered_at'])),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'symbol': symbol,
        'exchange': exchange,
        'alertType': alertType,
        'targetPrice': targetPrice,
        'note': note,
        'isActive': isActive,
        'createdAt': createdAt.toIso8601String(),
        'triggeredAt': triggeredAt?.toIso8601String(),
      };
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
  static const String _kTodayPollCacheKey = 'today_poll_json';
  static const String _kCommunityQaCacheKey = 'community_qa_json';
  static const String _kWatchlistCacheKey = 'watchlist_items_json';
  static const String _kAlertsCacheKey = 'smart_alerts_json';
  static const String _kLanguageKey = 'preferred_language';
  static const String _kBriefingFirstSeenKey = 'briefing_first_seen_at';
  static const String _kBriefingFreeNotesKey = 'briefing_free_note_ids';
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
  final ValueNotifier<MarketPulsePoll?> todayPollNotifier =
      ValueNotifier<MarketPulsePoll?>(null);
  final ValueNotifier<List<WatchlistItem>> watchlistNotifier =
      ValueNotifier<List<WatchlistItem>>(const []);
  final ValueNotifier<List<SmartAlertItem>> alertsNotifier =
      ValueNotifier<List<SmartAlertItem>>(const []);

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

    // Restore cached daily poll
    final cachedPoll = _store.getString(_kTodayPollCacheKey);
    if (cachedPoll != null && cachedPoll.isNotEmpty) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(cachedPoll) as Map);
        todayPollNotifier.value = MarketPulsePoll.fromJson(map);
      } catch (_) {}
    }

    // Restore local watchlist & smart alerts for instant UX
    _restoreLocalWatchlistAndAlerts();

    _initialized = true;
  }

  void _restoreLocalWatchlistAndAlerts() {
    final rawWl = _store.getString(_kWatchlistCacheKey);
    if (rawWl != null && rawWl.isNotEmpty) {
      try {
        final list = jsonDecode(rawWl) as List<dynamic>;
        watchlistNotifier.value = list
            .whereType<Map>()
            .map((m) => WatchlistItem.fromJson(Map<String, dynamic>.from(m)))
            .where((w) => w.symbol.isNotEmpty)
            .toList();
      } catch (_) {}
    }

    final rawAlerts = _store.getString(_kAlertsCacheKey);
    if (rawAlerts != null && rawAlerts.isNotEmpty) {
      try {
        final list = jsonDecode(rawAlerts) as List<dynamic>;
        alertsNotifier.value = list
            .whereType<Map>()
            .map((m) => SmartAlertItem.fromJson(Map<String, dynamic>.from(m)))
            .where((a) => a.symbol.isNotEmpty)
            .toList();
      } catch (_) {}
    }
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
          Map<String, dynamic>? briefingMap;
          if (map.containsKey('briefing')) {
            if (map['briefing'] is Map) {
              briefingMap = Map<String, dynamic>.from(map['briefing'] as Map);
            }
          } else if (map.isNotEmpty) {
            briefingMap = map;
          }
          if (briefingMap != null && briefingMap.isNotEmpty) {
            final briefing = MorningBriefing.fromJson(briefingMap);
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
    final uri = _buildUri('/api/fundamental-scans?limit=50');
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
  // Free notes, then a percentage preview (Pratik, 25 Dec 2026)
  // ---------------------------------------------------------------------------

  /// Pure rule: paid listeners hear everything; a listener's first
  /// `freeNotes` notes play in full; any other note stops at
  /// `previewPercent` of its length and shows the paywall.
  BriefingAccessDecision evaluateNoteAccess({
    required bool hasPaidSubscription,
    required String briefingId,
    required List<String> freeNoteIds,
    required int durationSec,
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
    if (freeNoteIds.contains(briefingId) || freeNoteIds.length < cfg.freeNotes) {
      final used = freeNoteIds.contains(briefingId) ? freeNoteIds.length : freeNoteIds.length + 1;
      return BriefingAccessDecision(
        fullAccess: true,
        isFreeTrialWindow: true,
        trialDaysRemaining: (cfg.freeNotes - used).clamp(0, cfg.freeNotes),
        cutoffSec: null,
      );
    }
    return BriefingAccessDecision(
      fullAccess: false,
      isFreeTrialWindow: false,
      trialDaysRemaining: 0,
      cutoffSec: previewCutoffFor(durationSec, cfg),
    );
  }

  /// Seconds a non-subscriber hears of a note this long.
  int previewCutoffFor(int durationSec, [BriefingEntitlementConfig? entitlement]) {
    final cfg = entitlement ?? configNotifier.value.briefingEntitlement;
    final pct = cfg.previewPercent.clamp(1, 100);
    if (durationSec <= 0) return cfg.previewCutoffSec > 0 ? cfg.previewCutoffSec : 30;
    return ((durationSec * pct) / 100).round().clamp(10, durationSec);
  }

  /// Decides access for [briefingId] and, when it is one of the listener's
  /// free notes, records it so the free count holds across launches.
  Future<BriefingAccessDecision> claimBriefingAccess({
    required bool hasPaidSubscription,
    required String briefingId,
    required int durationSec,
  }) async {
    await init();
    final cfg = configNotifier.value.briefingEntitlement;
    if (cfg.freeNotes <= 0) {
      return evaluateBriefingAccess(
        hasPaidSubscription: hasPaidSubscription,
        firstSeenAt: await getOrInitBriefingFirstSeenAt(),
      );
    }
    List<String> ids = [];
    try {
      final raw = _store.getString(_kBriefingFreeNotesKey);
      if (raw != null && raw.isNotEmpty) {
        ids = List<String>.from((jsonDecode(raw) as List).map((e) => e.toString()));
      }
    } catch (_) {}
    if (!hasPaidSubscription) {
      final server = await _claimFreeListenOnServer(briefingId);
      if (server != null) {
        final full = server['fullAccess'] == true;
        if (full && !ids.contains(briefingId)) {
          ids.add(briefingId);
          await _store.putString(_kBriefingFreeNotesKey, jsonEncode(ids));
        }
        return BriefingAccessDecision(
          fullAccess: full,
          isFreeTrialWindow: full,
          trialDaysRemaining: _intVal(server['freeNotesLeft'], 0),
          cutoffSec: full ? null : previewCutoffFor(durationSec, cfg),
        );
      }
    }
    final decision = evaluateNoteAccess(
      hasPaidSubscription: hasPaidSubscription,
      briefingId: briefingId,
      freeNoteIds: ids,
      durationSec: durationSec,
    );
    if (!hasPaidSubscription && decision.fullAccess && !ids.contains(briefingId)) {
      ids.add(briefingId);
      await _store.putString(_kBriefingFreeNotesKey, jsonEncode(ids));
    }
    return decision;
  }

  /// Signed-in listeners: the server keeps the free-note count on the account,
  /// so reinstalling does not reset it. Null for guests or when offline.
  Future<Map<String, dynamic>?> _claimFreeListenOnServer(String briefingId) async {
    final uri = _buildUri('/api/briefing/free-listen');
    if (uri == null) return null;
    try {
      final headers = await _buildHeaders();
      if (!headers.containsKey('Authorization')) return null;
      final resp = await _httpClient
          .post(uri, headers: headers, body: jsonEncode({'briefingId': briefingId}))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final map = _unwrapMap(jsonDecode(utf8.decode(resp.bodyBytes)));
      return map.containsKey('fullAccess') ? map : null;
    } catch (e) {
      debugPrint('[AppConfigService] /api/briefing/free-listen fallback: $e');
      return null;
    }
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

  // ---------------------------------------------------------------------------
  // 7. Phase 3: Daily Market Pulse Poll + Streak (GET /api/polls/today, POST /api/polls/:id/vote)
  // ---------------------------------------------------------------------------

  Future<MarketPulsePoll> fetchTodayPoll() async {
    await init();
    final uri = _buildUri('/api/polls/today');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty &&
              (map['question'] != null ||
                  map['questionEn'] != null ||
                  map['question_en'] != null ||
                  map['options'] is List)) {
            var poll = MarketPulsePoll.fromJson(map);
            // Preserve local vote for same poll ID if user voted offline/guest
            final cached = todayPollNotifier.value;
            if (!poll.hasVoted && cached != null && cached.id == poll.id && cached.hasVoted) {
              poll = poll.applyLocalVote(cached.userVotedOptionId!, now: _now());
            }
            todayPollNotifier.value = poll;
            await _store.putString(_kTodayPollCacheKey, jsonEncode(poll.toJson()));
            return poll;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/polls/today fallback: $e');
      }
    }

    if (todayPollNotifier.value != null) {
      return todayPollNotifier.value!;
    }
    final fallback = MarketPulsePoll.fallback(_now());
    todayPollNotifier.value = fallback;
    await _store.putString(_kTodayPollCacheKey, jsonEncode(fallback.toJson()));
    return fallback;
  }

  Future<MarketPulsePoll> voteTodayPoll(String pollId, String optionId) async {
    await init();
    final current = todayPollNotifier.value ?? MarketPulsePoll.fallback(_now());
    final optimistic = current.applyLocalVote(optionId, now: _now());
    todayPollNotifier.value = optimistic;
    await _store.putString(_kTodayPollCacheKey, jsonEncode(optimistic.toJson()));

    final uri = _buildUri('/api/polls/${Uri.encodeComponent(pollId)}/vote');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .post(
              uri,
              headers: await _buildHeaders(),
              body: jsonEncode({'optionId': optionId}),
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          final pollJson = map['poll'] is Map
              ? Map<String, dynamic>.from(map['poll'] as Map)
              : map;
          if (pollJson.isNotEmpty &&
              (pollJson['options'] is List || pollJson['question'] != null || pollJson['questionEn'] != null)) {
            if (map['streak'] is Map && pollJson['streak'] == null) {
              pollJson['streak'] = map['streak'];
            }
            if (pollJson['userVotedOptionId'] == null &&
                pollJson['user_voted_option_id'] == null) {
              pollJson['userVotedOptionId'] = optionId;
            }
            final serverPoll = MarketPulsePoll.fromJson(pollJson);
            todayPollNotifier.value = serverPoll;
            await _store.putString(_kTodayPollCacheKey, jsonEncode(serverPoll.toJson()));
            return serverPoll;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] POST /api/polls/$pollId/vote kept optimistic state: $e');
      }
    }
    return optimistic;
  }

  // ---------------------------------------------------------------------------
  // 8. Phase 3: Community Q&A ("Ask Manoj") (GET /api/qa, POST /api/qa, POST /api/qa/:id/upvote)
  // ---------------------------------------------------------------------------

  Future<CommunityQaResponse> fetchCommunityQa() async {
    await init();
    final uri = _buildUri('/api/qa');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final rawList = _unwrapList(decoded, 'questions');
          final listToParse = rawList.isNotEmpty ? rawList : _unwrapList(decoded, 'items');
          final items = listToParse
              .whereType<Map>()
              .map((m) => CommunityQaItem.fromJson(Map<String, dynamic>.from(m)))
              .where((q) => q.questionEn.isNotEmpty)
              .toList();
          if (items.isNotEmpty) {
            final map = _unwrapMap(decoded);
            final freeLimit = _intVal(
              map['freeVisibleLimit'] ?? map['free_visible_limit'],
              AskManojQaGate.defaultFreeAnsweredLimit,
            );
            final totalCount = _intVal(
              map['totalCount'] ?? map['total_count'] ?? map['totalAvailable'],
              items.length,
            );
            await _store.putString(
              _kCommunityQaCacheKey,
              jsonEncode(items.map((e) => e.toJson()).toList()),
            );
            return CommunityQaResponse(
              items: items,
              freeVisibleLimit: freeLimit,
              totalCount: totalCount,
            );
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/qa fallback: $e');
      }
    }

    final cached = _store.getString(_kCommunityQaCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final list = jsonDecode(cached) as List<dynamic>;
        final items = list
            .whereType<Map>()
            .map((m) => CommunityQaItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        if (items.isNotEmpty) {
          return CommunityQaResponse(
            items: items,
            freeVisibleLimit: AskManojQaGate.defaultFreeAnsweredLimit,
            totalCount: items.length,
          );
        }
      } catch (_) {}
    }

    // Offline with nothing cached: show an empty list, never invented Q&A.
    return const CommunityQaResponse(
      items: [],
      freeVisibleLimit: AskManojQaGate.defaultFreeAnsweredLimit,
      totalCount: 0,
    );
  }

  Future<CommunityQaItem?> submitCommunityQuestion(
    String question,
    String category,
  ) async {
    await init();
    final trimmed = question.trim();
    if (trimmed.isEmpty) return null;
    final cleanCategory = category.trim().isEmpty ? 'General' : category.trim();

    CommunityQaItem created = CommunityQaItem(
      id: 'local_qa_${_now().millisecondsSinceEpoch}',
      questionEn: trimmed,
      category: cleanCategory,
      authorName: 'You',
      createdAt: _now(),
      upvotes: 1,
      hasUpvoted: true,
      status: 'PENDING',
    );

    final uri = _buildUri('/api/qa');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .post(
              uri,
              headers: await _buildHeaders(),
              body: jsonEncode({
                'question': trimmed,
                'category': cleanCategory,
                'language': language,
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty && (map['question'] != null || map['questionEn'] != null)) {
            created = CommunityQaItem.fromJson(map);
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] POST /api/qa stored locally: $e');
      }
    }

    final existing = (await _readCachedQaItems());
    final updated = [created, ...existing.where((e) => e.id != created.id)];
    await _store.putString(
      _kCommunityQaCacheKey,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );
    return created;
  }

  Future<CommunityQaItem?> upvoteCommunityQuestion(String id) async {
    await init();
    final existing = await _readCachedQaItems();
    CommunityQaItem? updatedItem;
    final nextList = existing.map((item) {
      if (item.id != id) return item;
      final toggled = !item.hasUpvoted;
      final nextCount = (item.upvotes + (toggled ? 1 : -1)).clamp(0, 999999);
      updatedItem = item.copyWith(upvotes: nextCount, hasUpvoted: toggled);
      return updatedItem!;
    }).toList();

    await _store.putString(
      _kCommunityQaCacheKey,
      jsonEncode(nextList.map((e) => e.toJson()).toList()),
    );

    final uri = _buildUri('/api/qa/${Uri.encodeComponent(id)}/upvote');
    if (uri != null) {
      try {
        final resp = await _httpClient
            .post(uri, headers: await _buildHeaders(), body: jsonEncode({'id': id}))
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty && (map['upvotes'] != null || map['upvoteCount'] != null)) {
            final serverCount = _intVal(map['upvotes'] ?? map['upvoteCount'], updatedItem?.upvotes ?? 1);
            final serverHasUpvoted = _boolVal(
              map['hasUpvoted'] ?? map['upvoted'],
              updatedItem?.hasUpvoted ?? true,
            );
            if (updatedItem != null) {
              updatedItem = updatedItem!.copyWith(
                upvotes: serverCount,
                hasUpvoted: serverHasUpvoted,
              );
            }
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] POST /api/qa/$id/upvote kept local toggle: $e');
      }
    }

    return updatedItem;
  }

  Future<List<CommunityQaItem>> _readCachedQaItems() async {
    final cached = _store.getString(_kCommunityQaCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final list = jsonDecode(cached) as List<dynamic>;
        return list
            .whereType<Map>()
            .map((m) => CommunityQaItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      } catch (_) {}
    }
    return const [];
  }

  // ---------------------------------------------------------------------------
  // 9. Phase 3: Watchlist & Smart Alerts (Hive persisted + server synced)
  // ---------------------------------------------------------------------------

  bool isWatchlisted(String symbol) {
    final clean = symbol.trim().toUpperCase();
    if (clean.isEmpty) return false;
    return watchlistNotifier.value.any((w) => w.symbol == clean);
  }

  Future<void> _persistWatchlist(List<WatchlistItem> items) async {
    watchlistNotifier.value = List<WatchlistItem>.unmodifiable(items);
    await _store.putString(
      _kWatchlistCacheKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistAlerts(List<SmartAlertItem> items) async {
    alertsNotifier.value = List<SmartAlertItem>.unmodifiable(items);
    await _store.putString(
      _kAlertsCacheKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<WatchlistItem>> fetchWatchlist() async {
    await init();
    final token = await _tokenProvider();
    final uri = _buildUri('/api/watchlist');
    if (token != null && token.isNotEmpty && uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final rawList = _unwrapList(decoded, 'watchlist');
          final listToParse = rawList.isNotEmpty ? rawList : _unwrapList(decoded, 'items');
          final serverItems = listToParse
              .whereType<Map>()
              .map((m) => WatchlistItem.fromJson(Map<String, dynamic>.from(m)))
              .where((w) => w.symbol.isNotEmpty)
              .toList();
          if (serverItems.isNotEmpty || decoded is Map) {
            await _persistWatchlist(serverItems);
            return serverItems;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/watchlist kept local Hive cache: $e');
      }
    }
    return watchlistNotifier.value;
  }

  /// Toggles [symbol] in local Hive watchlist immediately and syncs to
  /// `/api/watchlist` when logged in. Returns `true` if added, `false` if removed.
  Future<bool> toggleWatchlistSymbol(
    String symbol, {
    String exchange = 'NSE',
    String companyName = '',
    String sector = '',
    double? ltp,
  }) async {
    await init();
    final clean = symbol.trim().toUpperCase();
    if (clean.isEmpty) return false;

    final current = List<WatchlistItem>.from(watchlistNotifier.value);
    final idx = current.indexWhere((w) => w.symbol == clean);
    final bool added;

    if (idx >= 0) {
      current.removeAt(idx);
      added = false;
    } else {
      current.insert(
        0,
        WatchlistItem(
          symbol: clean,
          exchange: exchange.trim().isEmpty ? 'NSE' : exchange.trim().toUpperCase(),
          companyName: companyName.trim(),
          sector: sector.trim(),
          ltp: ltp,
          addedAt: _now(),
        ),
      );
      added = true;
    }

    await _persistWatchlist(current);

    final token = await _tokenProvider();
    if (token != null && token.isNotEmpty) {
      try {
        if (added) {
          final uri = _buildUri('/api/watchlist');
          if (uri != null) {
            await _httpClient
                .post(
                  uri,
                  headers: await _buildHeaders(),
                  body: jsonEncode({
                    'symbol': clean,
                    'exchange': exchange.toUpperCase(),
                    if (companyName.isNotEmpty) 'companyName': companyName,
                    if (sector.isNotEmpty) 'sector': sector,
                  }),
                )
                .timeout(const Duration(seconds: 8));
          }
        } else {
          final uri = _buildUri('/api/watchlist/${Uri.encodeComponent(clean)}');
          if (uri != null) {
            await _httpClient
                .delete(uri, headers: await _buildHeaders())
                .timeout(const Duration(seconds: 8));
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/watchlist sync failed (local preserved): $e');
      }
    }

    return added;
  }

  Future<List<SmartAlertItem>> fetchAlerts() async {
    await init();
    final token = await _tokenProvider();
    final uri = _buildUri('/api/alerts');
    if (token != null && token.isNotEmpty && uri != null) {
      try {
        final resp = await _httpClient
            .get(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final rawList = _unwrapList(decoded, 'alerts');
          final listToParse = rawList.isNotEmpty ? rawList : _unwrapList(decoded, 'items');
          final serverAlerts = listToParse
              .whereType<Map>()
              .map((m) => SmartAlertItem.fromJson(Map<String, dynamic>.from(m)))
              .where((a) => a.symbol.isNotEmpty)
              .toList();
          if (serverAlerts.isNotEmpty || decoded is Map) {
            await _persistAlerts(serverAlerts);
            return serverAlerts;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] /api/alerts kept local Hive cache: $e');
      }
    }
    return alertsNotifier.value;
  }

  Future<SmartAlertItem?> createAlert({
    required String symbol,
    String exchange = 'NSE',
    required String alertType,
    double? targetPrice,
    String note = '',
  }) async {
    await init();
    final cleanSymbol = symbol.trim().toUpperCase();
    if (cleanSymbol.isEmpty) return null;

    final cleanType = SmartAlertItem.supportedTypes.contains(alertType.toUpperCase())
        ? alertType.toUpperCase()
        : SmartAlertItem.typePriceAbove;

    var created = SmartAlertItem(
      id: 'alert_${_now().millisecondsSinceEpoch}_${cleanSymbol.hashCode}',
      symbol: cleanSymbol,
      exchange: exchange.trim().isEmpty ? 'NSE' : exchange.trim().toUpperCase(),
      alertType: cleanType,
      targetPrice: targetPrice,
      note: note.trim(),
      isActive: true,
      createdAt: _now(),
    );

    final updated = [created, ...alertsNotifier.value];
    await _persistAlerts(updated);

    final token = await _tokenProvider();
    final uri = _buildUri('/api/alerts');
    if (token != null && token.isNotEmpty && uri != null) {
      try {
        final resp = await _httpClient
            .post(
              uri,
              headers: await _buildHeaders(),
              body: jsonEncode({
                'symbol': cleanSymbol,
                'exchange': created.exchange,
                'alertType': cleanType,
                if (targetPrice != null) 'targetPrice': targetPrice,
                if (note.trim().isNotEmpty) 'note': note.trim(),
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          final map = _unwrapMap(decoded);
          if (map.isNotEmpty && (map['id'] != null || map['_id'] != null)) {
            final serverAlert = SmartAlertItem.fromJson(map);
            final replaced = alertsNotifier.value
                .map((a) => a.id == created.id ? serverAlert : a)
                .toList();
            await _persistAlerts(replaced);
            return serverAlert;
          }
        }
      } catch (e) {
        debugPrint('[AppConfigService] POST /api/alerts kept local alert: $e');
      }
    }

    return created;
  }

  Future<bool> deleteAlert(String id) async {
    await init();
    final current = alertsNotifier.value;
    final next = current.where((a) => a.id != id).toList();
    if (next.length == current.length) return false;
    await _persistAlerts(next);

    final token = await _tokenProvider();
    final uri = _buildUri('/api/alerts/${Uri.encodeComponent(id)}');
    if (token != null && token.isNotEmpty && uri != null) {
      try {
        await _httpClient
            .delete(uri, headers: await _buildHeaders())
            .timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('[AppConfigService] DELETE /api/alerts/$id local removal kept: $e');
      }
    }
    return true;
  }
}
