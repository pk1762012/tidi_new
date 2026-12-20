import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/HomeWidgetService.dart';
import 'package:tidistockmobileapp/widgets/FloatingAudioMiniPlayer.dart';
import 'package:tidistockmobileapp/widgets/PromoOverlaySheet.dart';
import 'package:tidistockmobileapp/widgets/ShareInsightCardSheet.dart';

void main() {
  group('PromoOverlayHelper', () {
    test('classifies CTA routes accurately', () {
      expect(PromoOverlayHelper.classifyRoute('subscription'), PromoRouteKind.subscription);
      expect(PromoOverlayHelper.classifyRoute('PRO'), PromoRouteKind.subscription);
      expect(PromoOverlayHelper.classifyRoute('course'), PromoRouteKind.course);
      expect(PromoOverlayHelper.classifyRoute('academy'), PromoRouteKind.course);
      expect(PromoOverlayHelper.classifyRoute('workshop'), PromoRouteKind.workshop);
      expect(PromoOverlayHelper.classifyRoute('fundamental_scans'), PromoRouteKind.fundamentalScans);
      expect(PromoOverlayHelper.classifyRoute('model_portfolios'), PromoRouteKind.modelPortfolios);
      expect(PromoOverlayHelper.classifyRoute('url'), PromoRouteKind.externalUrl);
    });
  });

  group('ShareInsightCardHelper — SEBI compliance & UTM URLs', () {
    test('never leaks paid stock picks or target/SL tips on shareable cards', () {
      const flaggedPick = InsightCardItem(
        id: 'paid_1',
        titleEn: 'Buy RELIANCE now',
        bodyEn: 'Entry price 2800, Target price 3200, Stop loss 2650',
        containsPaidPick: true,
      );

      final sanitized = ShareInsightCardHelper.sanitizeCardForSharing(flaggedPick);
      expect(sanitized.containsPaidPick, isFalse);
      expect(sanitized.titleEn, isNot(contains('RELIANCE')));
      expect(sanitized.bodyEn.toLowerCase(), isNot(contains('target price')));

      // Also catches unflagged text containing target/SL patterns
      const unflaggedLeak = InsightCardItem(
        id: 'leak_2',
        titleEn: 'Quick trade setup',
        bodyEn: 'Buy at 420 with target price 480 and stop loss 395',
        containsPaidPick: false,
      );
      final sanitized2 = ShareInsightCardHelper.sanitizeCardForSharing(unflaggedLeak);
      expect(sanitized2.bodyEn.toLowerCase(), isNot(contains('stop loss')));
    });

    test('preserves clean educational insight cards and builds tracked UTM referral URLs', () {
      const cleanCard = InsightCardItem(
        id: 'edu_sip_1',
        titleEn: 'Power of Step-Up SIPs',
        titleKn: 'ಸ್ಟೆಪ್-ಅಪ್ SIP ಶಕ್ತಿ',
        bodyEn: 'Increasing SIP contributions by 10% annually accelerates goal completion.',
        bodyKn: 'ಪ್ರತಿ ವರ್ಷ SIP ಅನ್ನು 10% ಹೆಚ್ಚಿಸುವುದು ಗುರಿ ತಲುಪಲು ಸಹಾಯ ಮಾಡುತ್ತದೆ.',
        takeawayEn: 'Automate your annual step-up.',
        takeawayKn: 'ವಾರ್ಷಿಕ ಸ್ಟೆಪ್-ಅಪ್ ಅನ್ನು ಆಟೋಮೇಟ್ ಮಾಡಿ.',
      );

      final sanitized = ShareInsightCardHelper.sanitizeCardForSharing(cleanCard);
      expect(sanitized.titleEn, 'Power of Step-Up SIPs');

      final urlKn = ShareInsightCardHelper.buildReferralUrl(
        card: cleanCard,
        baseUrl: 'https://tidiwealth.com/app',
        language: 'kn',
        referralCode: 'REF99',
      );
      final parsed = Uri.parse(urlKn);
      expect(parsed.queryParameters['utm_source'], 'app_share');
      expect(parsed.queryParameters['utm_medium'], 'insight_card');
      expect(parsed.queryParameters['utm_campaign'], 'edu_sip_1');
      expect(parsed.queryParameters['lang'], 'kn');
      expect(parsed.queryParameters['ref'], 'REF99');

      final captionKn = ShareInsightCardHelper.buildShareCaption(
        card: cleanCard,
        shareUrl: urlKn,
        language: 'kn',
      );
      expect(captionKn, contains('ಸ್ಟೆಪ್-ಅಪ್ SIP ಶಕ್ತಿ'));
      expect(captionKn, contains(urlKn));
    });
  });

  group('HomeWidgetService & FloatingAudioMiniPlayer helpers', () {
    test('builds localized Morning Pulse native payload with play deep link', () {
      final svc = HomeWidgetService.forTesting(
        channel: const MethodChannel('test/home_widget'),
      );
      final pulse = MorningPulseWidgetData(
        titleEn: 'Nifty Opening Cues',
        titleKn: 'ನಿಫ್ಟಿ ಆರಂಭಿಕ ಸೂಚನೆಗಳು',
        subtitleEn: 'IT & Banks lead pre-open',
        subtitleKn: 'ಐಟಿ ಮತ್ತು ಬ್ಯಾಂಕ್‌ಗಳು ಮುನ್ನಡೆ',
        niftyMood: 'bullish',
        niftyLevel: '24,850',
        niftyChangePct: '+0.65%',
        updatedAt: DateTime(2026, 12, 20, 8, 30),
      );

      final enPayload = svc.buildNativePayload(pulse, language: 'en');
      expect(enPayload['title'], 'Nifty Opening Cues');
      expect(enPayload['moodLabel'], 'BULLISH');
      expect(enPayload['playDeepLink'], 'tidiwealth://morning-pulse/play');

      final knPayload = svc.buildNativePayload(pulse, language: 'kn');
      expect(knPayload['title'], 'ನಿಫ್ಟಿ ಆರಂಭಿಕ ಸೂಚನೆಗಳು');
      expect(knPayload['subtitle'], 'ಐಟಿ ಮತ್ತು ಬ್ಯಾಂಕ್‌ಗಳು ಮುನ್ನಡೆ');
      expect(knPayload['moodLabel'], 'ಬುಲಿಶ್ (Bullish)');
    });

    test('formats mini-player durations cleanly', () {
      expect(FloatingAudioMiniPlayer.formatDuration(Duration.zero), '0:00');
      expect(FloatingAudioMiniPlayer.formatDuration(const Duration(seconds: 30)), '0:30');
      expect(FloatingAudioMiniPlayer.formatDuration(const Duration(minutes: 2, seconds: 5)), '2:05');
    });
  });
}
