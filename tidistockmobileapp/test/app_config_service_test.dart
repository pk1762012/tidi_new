import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/BriefingAudioController.dart';

void main() {
  group('AppConfigService — remote config, caching & fallback', () {
    test('returns safe defaults when /api/app-config returns 404 or network fails', () async {
      final store = MemoryAppConfigStore();
      final client = MockClient((req) async => http.Response('Not Found', 404));
      final svc = AppConfigService.forTesting(store: store, httpClient: client);

      final cfg = await svc.fetchAppConfig();
      expect(cfg.fromServer, isFalse);
      expect(cfg.banners, isEmpty);
      expect(cfg.features.showIpo, isTrue);
      expect(cfg.features.showStrategyBuilder, isFalse);
      // Home v2: what's new, plans and picks lead; footer stays last.
      expect(cfg.orderedVisibleSectionKeys().take(5).toList(),
          ['market_pulse', 'whats_new', 'plans', 'picks', 'banners']);
      expect(cfg.orderedVisibleSectionKeys(), contains('morning_briefing'));
      expect(cfg.orderedVisibleSectionKeys(), contains('scan_of_day'));
      expect(cfg.orderedVisibleSectionKeys(), contains('explore'));
      expect(cfg.orderedVisibleSectionKeys().last, 'sebi_footer');
    });

    test('parses server-driven banners, section ordering, and feature flags and caches to store', () async {
      final store = MemoryAppConfigStore();
      final payload = {
        'success': true,
        'data': {
          'banners': [
            {
              'id': 'b2',
              'imageUrl': 'https://cdn.tidiwealth.com/b2.png',
              'titleEn': 'Second Banner',
              'titleKn': 'ಎರಡನೇ ಬ್ಯಾನರ್',
              'actionType': 'workshop',
              'priority': 2,
            },
            {
              'id': 'b1',
              'imageUrl': 'https://cdn.tidiwealth.com/b1.png',
              'titleEn': 'First Banner',
              'titleKn': 'ಮೊದಲ ಬ್ಯಾನರ್',
              'actionType': 'subscription',
              'couponCode': 'TIDI20',
              'priority': 1,
            },
          ],
          'homeSections': [
            {'key': 'advisory_teasers', 'visible': true, 'order': 1},
            {'key': 'banners', 'visible': true, 'order': 2},
            {'key': 'morning_briefing', 'visible': true, 'order': 3},
            {'key': 'portfolio_summary', 'visible': false, 'order': 4},
          ],
          'features': {
            'showIpo': false,
            'showStrategyBuilder': false,
            'showFundamentalScans': true,
          },
          'briefingEntitlement': {
            'freeTrialDays': 3,
            'previewCutoffSec': 30,
          },
        },
      };

      final client = MockClient((req) async {
        expect(req.url.path, '/api/app-config');
        return http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final svc = AppConfigService.forTesting(store: store, httpClient: client);
      final cfg = await svc.fetchAppConfig();

      expect(cfg.fromServer, isTrue);
      expect(cfg.banners.length, 2);
      expect(cfg.banners.first.id, 'b1');
      expect(cfg.banners.first.couponCode, 'TIDI20');
      expect(cfg.banners.first.titleFor('kn'), 'ಮೊದಲ ಬ್ಯಾನರ್');
      expect(cfg.features.showIpo, isFalse);
      expect(cfg.features.showStrategyBuilder, isFalse);

      final ordered = cfg.orderedVisibleSectionKeys();
      expect(ordered, ['advisory_teasers', 'banners', 'morning_briefing', 'sebi_footer']);

      // Re-instantiate with failing network to verify cached config restores offline
      final offlineSvc = AppConfigService.forTesting(
        store: store,
        httpClient: MockClient((_) async => throw Exception('offline')),
      );
      await offlineSvc.init();
      expect(offlineSvc.config.banners.length, 2);
      expect(offlineSvc.config.features.showIpo, isFalse);
    });

    test('persists bilingual language preference (en / kn) and localizes briefing audio URL', () async {
      final store = MemoryAppConfigStore();
      final client = MockClient((_) async => http.Response('{}', 404));
      final svc = AppConfigService.forTesting(store: store, httpClient: client);

      await svc.init();
      expect(svc.language, 'en');

      await svc.toggleLanguage();
      expect(svc.language, 'kn');
      expect(svc.isKannada, isTrue);

      // New service reading same store restores Kannada
      final svc2 = AppConfigService.forTesting(store: store, httpClient: client);
      await svc2.init();
      expect(svc2.language, 'kn');

      const briefing = MorningBriefing(
        id: 'b_today',
        titleEn: 'Morning Note',
        titleKn: 'ಮುಂಜಾನೆಯ ನೋಟ್',
        audioUrlEn: 'https://cdn.tidiwealth.com/en.mp3',
        audioUrlKn: 'https://cdn.tidiwealth.com/kn.mp3',
      );
      expect(briefing.titleFor('en'), 'Morning Note');
      expect(briefing.titleFor('kn'), 'ಮುಂಜಾನೆಯ ನೋಟ್');
      expect(briefing.audioUrlFor('en'), 'https://cdn.tidiwealth.com/en.mp3');
      expect(briefing.audioUrlFor('kn'), 'https://cdn.tidiwealth.com/kn.mp3');
    });
  });

  group('AppConfigService — 3-day free -> 30s preview cutoff entitlement', () {
    test('grants full access to paid subscribers regardless of age', () {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final firstSeen = DateTime(2026, 1, 1);
      final day30 = DateTime(2026, 1, 31);

      final decision = svc.evaluateBriefingAccess(
        hasPaidSubscription: true,
        firstSeenAt: firstSeen,
        now: day30,
      );
      expect(decision.fullAccess, isTrue);
      expect(decision.cutoffSec, isNull);
    });

    test('grants full access to non-subscribers during days 0..2 and enforces 30s cutoff from day 3+', () {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final firstSeen = DateTime(2026, 12, 1, 8, 30);

      // Day 0 (12 hours after install)
      final day0 = svc.evaluateBriefingAccess(
        hasPaidSubscription: false,
        firstSeenAt: firstSeen,
        now: firstSeen.add(const Duration(hours: 12)),
      );
      expect(day0.fullAccess, isTrue);
      expect(day0.isFreeTrialWindow, isTrue);
      expect(day0.cutoffSec, isNull);

      // Day 2 (60 hours after install — still < 72h)
      final day2 = svc.evaluateBriefingAccess(
        hasPaidSubscription: false,
        firstSeenAt: firstSeen,
        now: firstSeen.add(const Duration(hours: 60)),
      );
      expect(day2.fullAccess, isTrue);
      expect(day2.trialDaysRemaining, 1);
      expect(day2.cutoffSec, isNull);

      // Day 3+ (72 hours after install)
      final day3 = svc.evaluateBriefingAccess(
        hasPaidSubscription: false,
        firstSeenAt: firstSeen,
        now: firstSeen.add(const Duration(hours: 72)),
      );
      expect(day3.fullAccess, isFalse);
      expect(day3.isFreeTrialWindow, isFalse);
      expect(day3.cutoffSec, 30);

      // Verify audio position cutoff helper
      expect(
        shouldTriggerPreviewCutoff(
          position: const Duration(seconds: 29),
          cutoffSec: day3.cutoffSec,
          alreadyTriggered: false,
        ),
        isFalse,
      );
      expect(
        shouldTriggerPreviewCutoff(
          position: const Duration(seconds: 30),
          cutoffSec: day3.cutoffSec,
          alreadyTriggered: false,
        ),
        isTrue,
      );
      expect(
        shouldTriggerPreviewCutoff(
          position: const Duration(seconds: 31),
          cutoffSec: day3.cutoffSec,
          alreadyTriggered: true,
        ),
        isFalse,
      );
    });
  });

  group('AppConfigService — Promo Overlay frequency cap & dismissal', () {
    test('respects frequencyHours cooldown, permanent dismissal, and subscriber targeting', () async {
      DateTime fakeNow = DateTime(2026, 12, 20, 10, 0);
      final store = MemoryAppConfigStore();
      final client = MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'data': {
                'promoOverlays': [
                  {
                    'id': 'diwali_pro',
                    'titleEn': 'Unlock TIDI Pro',
                    'titleKn': 'TIDI Pro ಅನ್‌ಲಾಕ್ ಮಾಡಿ',
                    'bodyEn': 'Save 20% today',
                    'ctaRoute': 'subscription',
                    'couponCode': 'FEST20',
                    'frequencyHours': 24,
                    'onlyForNonSubscribers': true,
                    'priority': 10,
                  },
                ],
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));

      final svc = AppConfigService.forTesting(
        store: store,
        httpClient: client,
        now: () => fakeNow,
      );
      await svc.fetchAppConfig();

      // Paid subscriber should NOT see non-subscriber promo
      expect(svc.selectEligiblePromoOverlay(isSubscribed: true, now: fakeNow), isNull);

      // Free user sees promo initially
      final first = svc.selectEligiblePromoOverlay(isSubscribed: false, now: fakeNow);
      expect(first?.id, 'diwali_pro');

      // Record shown -> blocked for 24 hours
      await svc.recordPromoOverlayShown('diwali_pro', now: fakeNow);
      expect(
        svc.selectEligiblePromoOverlay(
          isSubscribed: false,
          now: fakeNow.add(const Duration(hours: 23)),
        ),
        isNull,
      );

      // After 24h cooldown -> eligible again
      expect(
        svc.selectEligiblePromoOverlay(
          isSubscribed: false,
          now: fakeNow.add(const Duration(hours: 24)),
        )?.id,
        'diwali_pro',
      );

      // Permanent dismissal blocks forever
      await svc.dismissPromoOverlay('diwali_pro', permanent: true, now: fakeNow);
      expect(
        svc.selectEligiblePromoOverlay(
          isSubscribed: false,
          now: fakeNow.add(const Duration(days: 365)),
        ),
        isNull,
      );
    });
  });

  group('AppConfigService — fundamental scans, pulse & attribution endpoints', () {
    test('falls back to 10 core Manoj scans (2 free + 8 Pro) when offline', () async {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('unavailable', 503)),
      );

      final scans = await svc.fetchFundamentalScans();
      expect(scans.length, 10);
      expect(scans.where((s) => s.isFree).length, 2);
      expect(scans.where((s) => !s.isFree).length, 8);
      expect(scans.any((s) => s.isBankNbfcAware), isTrue);
    });

    test('posts user attribution to /api/user/attribution', () async {
      Map<String, dynamic>? capturedBody;
      final client = MockClient((req) async {
        if (req.url.path == '/api/user/attribution' && req.method == 'POST') {
          capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'success': true}), 200);
        }
        return http.Response('{}', 404);
      });

      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: client,
      );
      final ok = await svc.postUserAttribution(
        source: 'insight_card_share',
        medium: 'whatsapp',
        campaign: 'daily_1',
        referralCode: 'MANOJ10',
      );

      expect(ok, isTrue);
      expect(capturedBody?['source'], 'insight_card_share');
      expect(capturedBody?['referralCode'], 'MANOJ10');
    });
  });

  group('free notes then 60% preview', () {
    test('first 2 notes full, then 60% of each note', () {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final a = svc.evaluateNoteAccess(
          hasPaidSubscription: false, briefingId: 'n1', freeNoteIds: const [], durationSec: 100);
      expect(a.fullAccess, isTrue);
      expect(a.trialDaysRemaining, 1);
      final again = svc.evaluateNoteAccess(
          hasPaidSubscription: false, briefingId: 'n2', freeNoteIds: const ['n1', 'n2'], durationSec: 100);
      expect(again.fullAccess, isTrue);
      final third = svc.evaluateNoteAccess(
          hasPaidSubscription: false, briefingId: 'n3', freeNoteIds: const ['n1', 'n2'], durationSec: 100);
      expect(third.fullAccess, isFalse);
      expect(third.cutoffSec, 60);
      final paid = svc.evaluateNoteAccess(
          hasPaidSubscription: true, briefingId: 'n3', freeNoteIds: const ['n1', 'n2'], durationSec: 100);
      expect(paid.cutoffSec, isNull);
    });

    test('claimBriefingAccess remembers the free notes', () async {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      for (final id in ['n1', 'n2']) {
        expect((await svc.claimBriefingAccess(
                hasPaidSubscription: false, briefingId: id, durationSec: 90))
            .fullAccess, isTrue);
      }
      expect((await svc.claimBriefingAccess(
              hasPaidSubscription: false, briefingId: 'n1', durationSec: 90))
          .fullAccess, isTrue);
      final n3 = await svc.claimBriefingAccess(
          hasPaidSubscription: false, briefingId: 'n3', durationSec: 90);
      expect(n3.fullAccess, isFalse);
      expect(n3.cutoffSec, 54);
    });
  });

  test('signed-in listeners: the server decides the free notes', () async {
    final svc = AppConfigService.forTesting(
      store: MemoryAppConfigStore(),
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/briefing/free-listen') {
          return http.Response(
              '{"status":true,"data":{"fullAccess":false,"freeNotesLeft":0,"previewPercent":60}}', 200);
        }
        return http.Response('{}', 200);
      }),
      tokenProvider: () async => 'token',
    );
    final d = await svc.claimBriefingAccess(
        hasPaidSubscription: false, briefingId: 'n1', durationSec: 100);
    expect(d.fullAccess, isFalse);
    expect(d.cutoffSec, 60);
  });
}
