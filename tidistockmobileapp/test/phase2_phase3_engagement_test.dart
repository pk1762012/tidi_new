import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';

void main() {
  group('All 10 Fundamental Scans — filter matching, specs & sorting', () {
    final sampleStocks = <FundamentalScanStock>[
      const FundamentalScanStock(
        symbol: 'HDFCBANK',
        companyName: 'HDFC Bank Ltd',
        sector: 'Banking',
        industry: 'Private Sector Bank',
        sectorGroup: 'BANK_NBFC_INSURER',
        isBankNbfc: true,
        ltp: 1742.5,
        peRatio: 19.4,
        pbRatio: 2.8,
        eps: 89.8,
        beta: 0.92,
        dividendYieldPct: 1.15,
        marketCapCr: 1325000,
        score: 92,
      ),
      const FundamentalScanStock(
        symbol: 'COALINDIA',
        companyName: 'Coal India Ltd',
        sector: 'Energy',
        industry: 'Coal & Mining',
        sectorGroup: 'NON_FINANCIAL',
        isBankNbfc: false,
        ltp: 426.0,
        peRatio: 7.4,
        pbRatio: 2.5,
        eps: 57.5,
        beta: 0.88,
        dividendYieldPct: 5.95,
        marketCapCr: 262500,
        score: 84,
      ),
      const FundamentalScanStock(
        symbol: 'MIDCAPTECH',
        companyName: 'Midcap Auto Tech Ltd',
        sector: 'IT Services',
        industry: 'Auto Engineering R&D',
        sectorGroup: 'NON_FINANCIAL',
        isBankNbfc: false,
        ltp: 980.0,
        peRatio: 38.0,
        pbRatio: 9.2,
        eps: 25.8,
        beta: 1.28,
        dividendYieldPct: 0.4,
        marketCapCr: 12400,
        score: 79,
      ),
      const FundamentalScanStock(
        symbol: 'SMALLNBFC',
        companyName: 'Small FinCorp NBFC',
        sector: 'Financial Services',
        industry: 'Housing Finance',
        sectorGroup: 'BANK_NBFC_INSURER',
        isBankNbfc: true,
        ltp: 315.0,
        peRatio: 14.2,
        pbRatio: 1.6,
        eps: 22.1,
        beta: 1.12,
        dividendYieldPct: 2.4,
        marketCapCr: 3200,
        score: 88,
      ),
    ];

    test('offline fallback exposes all 10 scans (2 Free + 8 Pro with teaser counts)', () async {
      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: MockClient((_) async => http.Response('offline', 503)),
      );
      final scans = await svc.fetchFundamentalScans();

      expect(scans.length, 10);
      expect(scans.where((s) => s.isFree).length, 2);
      expect(scans.where((s) => !s.isFree).length, 8);
      for (final proScan in scans.where((s) => !s.isFree)) {
        expect(proScan.isLockedFor(false), isTrue);
        expect(proScan.isLockedFor(true), isFalse);
        expect(proScan.teaserCount, greaterThan(0));
      }
      expect(scans.first.resolvedFilterSpecs, isNotEmpty);
      expect(scans.first.resolvedAvailableSectors, isNotEmpty);
    });

    test('filters by sectorGroup, marketCapBucket, maxPe, minDivYieldPct & query', () {
      // Sector group: Banks / NBFCs only
      final bfsi = applyFundamentalScanFilters(
        sampleStocks,
        const FundamentalScanFilterState(sectorGroup: 'BANK_NBFC_INSURER'),
      );
      expect(bfsi.map((s) => s.symbol), ['HDFCBANK', 'SMALLNBFC']);

      // Sector group: Non-Financial only
      final nonFin = applyFundamentalScanFilters(
        sampleStocks,
        const FundamentalScanFilterState(sectorGroup: 'NON_FINANCIAL'),
      );
      expect(nonFin.map((s) => s.symbol), ['COALINDIA', 'MIDCAPTECH']);

      // Market cap buckets: LARGE (>=20,000 Cr), MID (5,000–20,000 Cr), SMALL (<5,000 Cr)
      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(marketCapBucket: 'LARGE'),
        ).map((s) => s.symbol),
        ['HDFCBANK', 'COALINDIA'],
      );
      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(marketCapBucket: 'MID'),
        ).map((s) => s.symbol),
        ['MIDCAPTECH'],
      );
      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(marketCapBucket: 'SMALL'),
        ).map((s) => s.symbol),
        ['SMALLNBFC'],
      );

      // Numeric sliders: maxPe <= 20 AND minDivYieldPct >= 2.0
      final valueIncome = applyFundamentalScanFilters(
        sampleStocks,
        const FundamentalScanFilterState(
          numericFilters: {'maxPe': 20.0, 'minDivYieldPct': 2.0},
        ),
      );
      expect(valueIncome.map((s) => s.symbol), ['SMALLNBFC', 'COALINDIA']);

      // Search by industry
      final byIndustry = applyFundamentalScanFilters(
        sampleStocks,
        const FundamentalScanFilterState(query: 'housing'),
      );
      expect(byIndustry.map((s) => s.symbol), ['SMALLNBFC']);

      // Specific sector dropdown
      final bySector = applyFundamentalScanFilters(
        sampleStocks,
        const FundamentalScanFilterState(sector: 'Energy'),
      );
      expect(bySector.map((s) => s.symbol), ['COALINDIA']);
    });

    test('sorts correctly across all sortBy modes and tracks activeFilterCount', () {
      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'peAsc'),
        ).map((s) => s.symbol),
        ['COALINDIA', 'SMALLNBFC', 'HDFCBANK', 'MIDCAPTECH'],
      );

      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'pbAsc'),
        ).map((s) => s.symbol),
        ['SMALLNBFC', 'COALINDIA', 'HDFCBANK', 'MIDCAPTECH'],
      );

      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'divYieldDesc'),
        ).map((s) => s.symbol),
        ['COALINDIA', 'SMALLNBFC', 'HDFCBANK', 'MIDCAPTECH'],
      );

      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'betaAsc'),
        ).map((s) => s.symbol),
        ['COALINDIA', 'HDFCBANK', 'SMALLNBFC', 'MIDCAPTECH'],
      );

      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'epsDesc'),
        ).map((s) => s.symbol),
        ['HDFCBANK', 'COALINDIA', 'MIDCAPTECH', 'SMALLNBFC'],
      );

      expect(
        applyFundamentalScanFilters(
          sampleStocks,
          const FundamentalScanFilterState(sortBy: 'marketCap'),
        ).map((s) => s.symbol),
        ['HDFCBANK', 'COALINDIA', 'MIDCAPTECH', 'SMALLNBFC'],
      );

      const state = FundamentalScanFilterState(
        sectorGroup: 'NON_FINANCIAL',
        marketCapBucket: 'LARGE',
        numericFilters: {'maxPe': 25.0, 'minDivYieldPct': 1.5},
        sortBy: 'peAsc',
      );
      expect(state.activeFilterCount, 5);
    });
  });

  group('Phase 3 — Daily Market Pulse Poll & Streak parsing', () {
    test('parses GET /api/polls/today and posts vote updating percentages & streak', () async {
      final now = DateTime(2026, 12, 20, 9, 0);
      String? postedPath;
      String? postedOption;

      final client = MockClient((req) async {
        if (req.url.path == '/api/polls/today' && req.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'success': true,
              'data': {
                'id': 'poll_2026_12_20',
                'date': '2026-12-20',
                'questionEn': 'Will Bank Nifty outperform IT this week?',
                'questionKn': 'ಈ ವಾರ ಬ್ಯಾಂಕ್ ನಿಫ್ಟಿ ಐಟಿಗಿಂತ ಉತ್ತಮ ಪ್ರದರ್ಶನ ನೀಡುತ್ತದೆಯೇ?',
                'totalVotes': 100,
                'options': [
                  {'id': 'yes', 'labelEn': 'Yes — Banks lead', 'labelKn': 'ಹೌದು', 'votes': 60},
                  {'id': 'no', 'labelEn': 'No — IT rebounds', 'labelKn': 'ಇಲ್ಲ', 'votes': 40},
                ],
                'streak': {
                  'currentStreak': 4,
                  'longestStreak': 9,
                  'monthlyFreezesRemaining': 1,
                  'monthlyFreezesTotal': 1,
                  'votedToday': false,
                },
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/api/polls/poll_2026_12_20/vote' && req.method == 'POST') {
          postedPath = req.url.path;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          postedOption = body['optionId'] as String?;
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'success': true,
              'data': {
                'id': 'poll_2026_12_20',
                'date': '2026-12-20',
                'questionEn': 'Will Bank Nifty outperform IT this week?',
                'totalVotes': 101,
                'userVotedOptionId': 'yes',
                'options': [
                  {'id': 'yes', 'labelEn': 'Yes — Banks lead', 'votes': 61, 'percentage': 60.4},
                  {'id': 'no', 'labelEn': 'No — IT rebounds', 'votes': 40, 'percentage': 39.6},
                ],
                'streak': {
                  'currentStreak': 5,
                  'longestStreak': 9,
                  'monthlyFreezesRemaining': 1,
                  'monthlyFreezesTotal': 1,
                  'votedToday': true,
                },
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      });

      final store = MemoryAppConfigStore();
      final svc = AppConfigService.forTesting(
        store: store,
        httpClient: client,
        now: () => now,
      );

      final poll = await svc.fetchTodayPoll();
      expect(poll.id, 'poll_2026_12_20');
      expect(poll.hasVoted, isFalse);
      expect(poll.options.first.percentage, 60.0);
      expect(poll.streak.currentStreak, 4);
      expect(poll.streak.monthlyFreezesRemaining, 1);
      expect(poll.questionFor('kn'), contains('ಬ್ಯಾಂಕ್ ನಿಫ್ಟಿ'));

      final voted = await svc.voteTodayPoll(poll.id, 'yes');
      expect(postedPath, '/api/polls/poll_2026_12_20/vote');
      expect(postedOption, 'yes');
      expect(voted.hasVoted, isTrue);
      expect(voted.userVotedOptionId, 'yes');
      expect(voted.totalVotes, 101);
      expect(voted.streak.currentStreak, 5);
      expect(voted.streak.votedToday, isTrue);
    });
  });

  group('Phase 3 — Watchlist & Smart Alerts persistence and server sync', () {
    test('persists watchlist toggle & smart alerts locally and syncs when logged in', () async {
      final store = MemoryAppConfigStore();
      final requests = <String>[];
      int alertSeq = 0;

      final client = MockClient((req) async {
        requests.add('${req.method} ${req.url.path}');
        if (req.url.path == '/api/alerts' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          alertSeq += 1;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 'srv_alert_$alertSeq',
                'symbol': body['symbol'],
                'alertType': body['alertType'],
                'targetPrice': body['targetPrice'],
                'note': body['note'] ?? '',
              },
            }),
            201,
          );
        }
        return http.Response(jsonEncode({'success': true}), 200);
      });

      final svc = AppConfigService.forTesting(
        store: store,
        httpClient: client,
        tokenProvider: () async => 'user_jwt_token',
      );

      // Add & persist watchlist stock
      final added = await svc.toggleWatchlistSymbol(
        'HDFCBANK',
        companyName: 'HDFC Bank Ltd',
        sector: 'Banking',
        ltp: 1742.5,
      );
      expect(added, isTrue);
      expect(svc.isWatchlisted('hdfcbank'), isTrue);
      expect(requests, contains('POST /api/watchlist'));

      // Create Price Above & Results Filing alerts
      final a1 = await svc.createAlert(
        symbol: 'HDFCBANK',
        alertType: SmartAlertItem.typePriceAbove,
        targetPrice: 1850.0,
        note: 'Breakout level',
      );
      final a2 = await svc.createAlert(
        symbol: 'TCS',
        alertType: SmartAlertItem.typeResultsFiling,
      );
      expect(a1?.id, 'srv_alert_1');
      expect(a1?.requiresTargetPrice, isTrue);
      expect(a2?.requiresTargetPrice, isFalse);
      expect(svc.alertsNotifier.value.length, 2);

      // Simulate cold app restart offline reading same store
      final restoredSvc = AppConfigService.forTesting(
        store: store,
        httpClient: MockClient((_) async => throw Exception('offline')),
      );
      await restoredSvc.init();
      expect(restoredSvc.isWatchlisted('HDFCBANK'), isTrue);
      expect(restoredSvc.alertsNotifier.value.length, 2);

      // Remove watchlist symbol & delete alert
      final stillSaved = await svc.toggleWatchlistSymbol('HDFCBANK');
      expect(stillSaved, isFalse);
      expect(requests, contains('DELETE /api/watchlist/HDFCBANK'));

      final deleted = await svc.deleteAlert('srv_alert_1');
      expect(deleted, isTrue);
      expect(requests, contains('DELETE /api/alerts/srv_alert_1'));
      expect(svc.alertsNotifier.value.length, 1);
    });
  });

  group('Phase 3 — Ask Manoj Q&A free vs Pro gating & Chart of the Day config', () {
    test('gates free users to top 3 answered questions and restricts submit/upvote to Pro', () async {
      final fallbackItems = CommunityQaResponse.fallbackItems();
      expect(fallbackItems.length, greaterThanOrEqualTo(5));

      // Free user
      expect(AskManojQaGate.canSubmitQuestion(isPro: false), isFalse);
      expect(AskManojQaGate.canUpvoteQuestion(isPro: false), isFalse);
      final freeVisible = AskManojQaGate.visibleItems(fallbackItems, isPro: false);
      expect(freeVisible.length, 3);
      expect(freeVisible.every((q) => q.isAnswered), isTrue);
      expect(
        AskManojQaGate.lockedItemCount(fallbackItems, isPro: false),
        fallbackItems.length - 3,
      );

      // Pro user sees full queue (answered + pending) and can submit/upvote
      expect(AskManojQaGate.canSubmitQuestion(isPro: true), isTrue);
      expect(AskManojQaGate.canUpvoteQuestion(isPro: true), isTrue);
      final proVisible = AskManojQaGate.visibleItems(fallbackItems, isPro: true);
      expect(proVisible.length, fallbackItems.length);
      expect(AskManojQaGate.lockedItemCount(fallbackItems, isPro: true), 0);

      // Audio reply converts cleanly into a BriefingAudioController clip
      final audioClip = freeVisible.first.toAudioBriefing();
      expect(audioClip.titleEn, contains('Ask Manoj'));
      expect(audioClip.durationSec, greaterThan(0));

      // Submit & upvote API wiring
      final store = MemoryAppConfigStore();
      final client = MockClient((req) async {
        if (req.url.path == '/api/qa' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 'qa_srv_99',
                'questionEn': body['question'],
                'category': body['category'],
                'status': 'PENDING',
                'upvotes': 1,
                'hasUpvoted': true,
              },
            }),
            201,
          );
        }
        if (req.url.path == '/api/qa/qa_srv_99/upvote' && req.method == 'POST') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'upvotes': 2, 'hasUpvoted': true},
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final svc = AppConfigService.forTesting(store: store, httpClient: client);
      final created = await svc.submitCommunityQuestion(
        'How should I allocate between Nifty 50 and Midcap?',
        'Portfolio',
      );
      expect(created?.id, 'qa_srv_99');

      final upvoted = await svc.upvoteCommunityQuestion('qa_srv_99');
      expect(upvoted?.upvotes, 2);
    });

    test('exposes chartOfTheDay from /api/app-config with bilingual fields', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/app-config') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'success': true,
              'data': {
                'chartOfTheDay': {
                  'id': 'cotd_1',
                  'titleEn': '4:00 PM Chart: HDFCBANK Cup & Handle',
                  'titleKn': '4:00 PM ಚಾರ್ಟ್: HDFCBANK ವಿಶ್ಲೇಷಣೆ',
                  'symbol': 'HDFCBANK',
                  'videoUrl': 'https://cdn.tidiwealth.com/cotd.mp4',
                  'courseVideoUrl': 'https://cdn.tidiwealth.com/fp-course.mp4',
                },
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      });

      final svc = AppConfigService.forTesting(
        store: MemoryAppConfigStore(),
        httpClient: client,
      );
      final cfg = await svc.fetchAppConfig();
      expect(cfg.chartOfTheDay.symbol, 'HDFCBANK');
      expect(cfg.chartOfTheDay.titleFor('en'), contains('HDFCBANK'));
      expect(cfg.chartOfTheDay.titleFor('kn'), contains('ಚಾರ್ಟ್'));
      expect(cfg.chartOfTheDay.videoUrl, 'https://cdn.tidiwealth.com/cotd.mp4');
      expect(cfg.chartOfTheDay.courseVideoUrl, 'https://cdn.tidiwealth.com/fp-course.mp4');
    });
  });
}
