import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'AppConfigService.dart';

/// Syncs `/api/widget/morning-pulse` payload (title, Kannada/English subtitle,
/// Nifty mood, play deep link) to Android `AppWidgetProvider` (`SharedPreferences`
/// + broadcast update) and iOS `WidgetKit` (`UserDefaults` App Group + reload).
///
/// Also consumes pending play deep links (`tidiwealth://morning-pulse/play`)
/// when the user taps Play on the home-screen widget.
class HomeWidgetService {
  static const String channelName = 'com.tidi.tidistockmobileapp/home_widget';
  static const String iOSAppGroupId = 'group.com.tidi.tidistockmobileapp';

  static final HomeWidgetService instance = HomeWidgetService._internal();

  final MethodChannel _channel;
  final ValueNotifier<String?> pendingDeepLinkNotifier = ValueNotifier<String?>(null);
  bool _listenerAttached = false;

  HomeWidgetService._internal({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  @visibleForTesting
  factory HomeWidgetService.forTesting({required MethodChannel channel}) {
    return HomeWidgetService._internal(channel: channel);
  }

  /// Registers a handler so warm-start widget taps (`onNewIntent`) immediately
  /// notify Flutter to start Manoj's Morning Briefing audio.
  void attachDeepLinkListener() {
    if (_listenerAttached) return;
    _listenerAttached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetDeepLink') {
        final uri = call.arguments?.toString();
        if (uri != null && uri.isNotEmpty) {
          pendingDeepLinkNotifier.value = uri;
        }
      }
    });
  }

  /// Checks if the app was cold-launched by tapping the Morning Pulse widget.
  Future<String?> consumeInitialDeepLink() async {
    try {
      final result = await _channel.invokeMethod<String>('consumeInitialDeepLink');
      if (result != null && result.isNotEmpty) {
        return result;
      }
    } on MissingPluginException {
      // Safe no-op in tests or unsupported desktop targets.
    } catch (e) {
      debugPrint('[HomeWidgetService] consumeInitialDeepLink failed: $e');
    }
    final queued = pendingDeepLinkNotifier.value;
    if (queued != null && queued.isNotEmpty) {
      pendingDeepLinkNotifier.value = null;
      return queued;
    }
    return null;
  }

  /// Builds the localized native storage payload from [MorningPulseWidgetData].
  Map<String, dynamic> buildNativePayload(
    MorningPulseWidgetData pulse, {
    required String language,
  }) {
    final normalizedLang = language == 'kn' ? 'kn' : 'en';
    final mood = pulse.niftyMood.toLowerCase();
    final moodLabel = switch (mood) {
      'bullish' => normalizedLang == 'kn' ? 'ಬುಲಿಶ್ (Bullish)' : 'BULLISH',
      'bearish' => normalizedLang == 'kn' ? 'ಬೇರಿಶ್ (Bearish)' : 'BEARISH',
      _ => normalizedLang == 'kn' ? 'ತಟಸ್ಥ (Neutral)' : 'NEUTRAL',
    };

    return {
      'title': pulse.titleFor(normalizedLang),
      'subtitle': pulse.subtitleFor(normalizedLang),
      'titleEn': pulse.titleEn,
      'titleKn': pulse.titleKn ?? pulse.titleEn,
      'subtitleEn': pulse.subtitleEn,
      'subtitleKn': pulse.subtitleKn ?? pulse.subtitleEn,
      'niftyMood': mood,
      'moodLabel': moodLabel,
      'niftyLevel': pulse.niftyLevel ?? '',
      'niftyChangePct': pulse.niftyChangePct ?? '',
      'audioAvailable': pulse.audioAvailable,
      'playDeepLink': pulse.playDeepLink,
      'language': normalizedLang,
      'appGroupId': iOSAppGroupId,
      'updatedAt': pulse.updatedAt.toIso8601String(),
    };
  }

  /// Fetches `/api/widget/morning-pulse` via [AppConfigService] and writes the
  /// localized payload to native widget storage + triggers a widget refresh.
  Future<bool> syncMorningPulse({
    MorningPulseWidgetData? overrideData,
    String? language,
  }) async {
    try {
      await AppConfigService.instance.init();
      final pulse = overrideData ?? await AppConfigService.instance.fetchMorningPulse();
      final lang = language ?? AppConfigService.instance.language;
      final payload = buildNativePayload(pulse, language: lang);
      await _channel.invokeMethod<void>('updateMorningPulseWidget', payload);
      return true;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('[HomeWidgetService] syncMorningPulse failed: $e');
      return false;
    }
  }
}
