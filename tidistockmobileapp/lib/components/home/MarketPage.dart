import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'market/ScansHub.dart' show ScansNav;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/BriefingAudioController.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/SubscriptionService.dart';
import 'package:tidistockmobileapp/widgets/MarketPulsePollCard.dart';
import 'package:tidistockmobileapp/widgets/PortfolioSummaryCard.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';
import 'package:tidistockmobileapp/widgets/ShareInsightCardSheet.dart';

import '../../config/app_config.dart';
import '../../screens/welcomeScreen.dart';
import 'academy/WorkshopPage.dart';
import 'advisory/StockRecommendationPage.dart';
import 'indexdetails/MarketDataWidget.dart';
import 'market/AskManojQaScreen.dart';
import 'market/BestEtfPage.dart';
import 'market/CalendarPage.dart';
import 'market/FiiDiiDataPage.dart';
import 'market/FundamentalScansScreen.dart';
import 'market/IpoListingPage.dart';
import 'market/PreMarketDialog.dart';
import 'market/StockAnalysisScreen.dart';
import 'market/StockScanner.dart';
import 'market/WatchlistAlertsScreen.dart';
import 'market/calculators/FinancialCalculatorsPage.dart';
import 'news/NewsScreen.dart';
import 'portfolio/ModelPortfolioListPage.dart';
import 'HomeV2Sections.dart';
import 'profile/SubscriptionPlanScreen.dart';

class MarketPage extends StatefulWidget {
  const MarketPage({super.key});

  @override
  MarketPageState createState() => MarketPageState();
}

class MarketPageState extends State<MarketPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _pageSlideController;
  late Animation<Offset> _pageSlideAnimation;
  late Animation<double> _pageFadeAnimation;
  static const int fcmVerifyIntervalMinutes = 15;

  final PageController _bannerController = PageController();
  int _currentBanner = 0;
  Timer? _bannerTimer;

  static const List<String> _fallbackBannerAssets = [
    "assets/images/tidi_banner1.png",
    "assets/images/tidi_banner2.png",
    // tidi_banner3 ("Enjoy Free Strategy Builder") removed: not launched yet.
  ];

  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();
  List<dynamic> stockData = [];
  bool _stockDataLoading = true;

  // Subscription
  bool isSubscribed = false;
  bool isPaidMember = false;

  int get _activeBannerCount {
    final remote = AppConfigService.instance.config.banners;
    return remote.isNotEmpty ? remote.length : _fallbackBannerAssets.length;
  }

  @override
  void initState() {
    super.initState();
    NewBadges.load();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      verifyDeviceFcmIfNeeded(context);
    });
    loadSubscriptionStatus();
    preloadStockData();
    AppConfigService.instance.fetchAppConfig();
    AppConfigService.instance.fetchLatestBriefing();
    AppConfigService.instance.fetchTodayPoll();
    AppConfigService.instance.fetchWatchlist();
    AppConfigService.instance.fetchAlerts();

    // Slide + fade animation for page content
    _pageSlideController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );

    _pageSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _pageSlideController, curve: Curves.easeOutCubic),
    );

    _pageFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pageSlideController, curve: Curves.easeIn),
    );

    _pageSlideController.forward();
    _startBannerTimer();
  }

  void _startBannerTimer() {
    _bannerTimer?.cancel();
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!_bannerController.hasClients) return;
      final count = _activeBannerCount;
      if (count <= 1) return;
      _currentBanner = (_currentBanner + 1) % count;
      _bannerController.animateToPage(
        _currentBanner,
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> loadSubscriptionStatus() async {
    final hasAccess = await SubscriptionService.hasAccess();
    final hasPaid = await SubscriptionService.hasPaidAccess();
    if (!mounted) return;
    setState(() {
      isSubscribed = hasAccess;
      isPaidMember = hasPaid;
    });
  }

  Future<void> verifyDeviceFcmIfNeeded(BuildContext context) async {
    try {
      final now = DateTime.now();
      final lastCheckStr = await secureStorage.read(key: 'last_fcm_verify_at');

      if (lastCheckStr != null) {
        final lastCheck = DateTime.parse(lastCheckStr);
        final diff = now.difference(lastCheck).inMinutes;

        if (diff < fcmVerifyIntervalMinutes) {
          return;
        }
      }

      await _verifyDeviceFcm();

      await secureStorage.write(
        key: 'last_fcm_verify_at',
        value: now.toIso8601String(),
      );
    } catch (e) {
      debugPrint("FCM time-gated check failed: $e");
    }
  }

  Future<void> _verifyDeviceFcm() async {
    try {
      final currentFcm = await ApiService.getFcmTokenSafely();
      if (currentFcm == null) return;

      final response = await ApiService()
          .getSavedDeviceFcm()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;

      final savedFcm = jsonDecode(response.body)['FCM'];

      if (savedFcm != currentFcm) {
        await logout();
      }
    } catch (e) {
      debugPrint('[MarketPage] FCM verification skipped (network error): $e');
    }
  }

  Future<void> logout() async {
    ApiService.invalidateTokenCache();
    await CacheService.instance.clearAll();
    await secureStorage.deleteAll();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => WelcomeScreen()),
      (Route<dynamic> route) => false,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _bannerTimer?.cancel();
      _bannerTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      _startBannerTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageSlideController.dispose();
    _bannerTimer?.cancel();
    _bannerController.dispose();
    super.dispose();
  }

  Future<void> preloadStockData() async {
    if (mounted) {
      setState(() {
        _stockDataLoading = true;
      });
    }
    try {
      await ApiService().getCachedFNOStockAnalysis(
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          setState(() {
            stockData = data is List ? data : [];
            _stockDataLoading = false;
          });
        },
      );
    } catch (e) {
      debugPrint('[MarketPage] FNO stock load failed: $e — trying Nifty50 fallback');
      try {
        await ApiService().getCachedNifty50StockAnalysis(
          onData: (data, {required fromCache}) {
            if (!mounted) return;
            setState(() {
              stockData = data is List ? data : [];
              _stockDataLoading = false;
            });
          },
        );
      } catch (e2) {
        debugPrint('[MarketPage] Nifty50 fallback also failed: $e2');
        if (mounted) {
          setState(() {
            _stockDataLoading = false;
          });
        }
      }
    }
  }

  Future<void> _handleBannerTap(AppBannerConfig banner) async {
    AppConfigService.instance.postUserAttribution(
      source: 'home_banner',
      medium: banner.actionType,
      campaign: banner.id,
      referralCode: banner.couponCode,
    );

    switch (banner.actionType.toLowerCase()) {
      case 'subscription':
      case 'plans':
      case 'pro':
        showSubscriptionBottomCurtain(
          context,
          prefilledCoupon: banner.couponCode,
        );
        break;
      case 'model_portfolios':
      case 'portfolios':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ModelPortfolioListPage()),
        );
        break;
      case 'recommendations':
      case 'stock_recommendations':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const StockRecommendationsPage()),
        );
        break;
      case 'fundamental_scans':
      case 'scans':
        ScansNav.open();
        break;
      case 'workshop':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const WorkshopPage()),
        );
        break;
      case 'briefing':
        await BriefingAudioController.instance.playLatestBriefing();
        break;
      case 'url':
      case 'web':
        final target = banner.actionTarget;
        if (target != null && target.isNotEmpty) {
          final uri = Uri.tryParse(target);
          if (uri != null && await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        }
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        return ValueListenableBuilder<AppRemoteConfig>(
          valueListenable: AppConfigService.instance.configNotifier,
          builder: (context, remoteConfig, _) {
            final orderedSections = _orderForMember(remoteConfig.orderedVisibleSectionKeys());

            return Scaffold(
              backgroundColor: Colors.transparent,
              body: SlideTransition(
                position: _pageSlideAnimation,
                child: FadeTransition(
                  opacity: _pageFadeAnimation,
                  child: RefreshIndicator(
                    onRefresh: () async {
                      await Future.wait([
                        AppConfigService.instance.fetchAppConfig(forceRefresh: true),
                        AppConfigService.instance.fetchLatestBriefing(),
                        AppConfigService.instance.fetchTodayPoll(),
                        AppConfigService.instance.fetchWatchlist(),
                        loadSubscriptionStatus(),
                      ]);
                    },
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            // Keyed by language: the home cards are const
                            // widgets and must rebuild when it changes.
                            key: ValueKey('home-$lang'),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                          const SizedBox(height: 6),
                          for (final sectionKey in orderedSections)
                            ..._buildSection(
                              sectionKey,
                              remoteConfig,
                              lang,
                              orderedSections,
                            ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Subscribers see their portfolio and today's picks first; the plans
  /// card drops below (as "Explore TIDI model portfolios").
  List<String> _orderForMember(List<String> keys) {
    if (!isPaidMember) return keys;
    const top = ['market_pulse', 'portfolio_summary', 'picks', 'whats_new'];
    final out = <String>[
      for (final k in top) if (keys.contains(k)) k,
      for (final k in keys) if (!top.contains(k) && k != 'plans') k,
    ];
    if (keys.contains('plans')) {
      var at = out.indexOf('explore');
      if (at < 0) at = out.indexOf('quick_tools');
      out.insert(at >= 0 ? at : out.length, 'plans');
    }
    return out;
  }

  List<Widget> _buildSection(
    String key,
    AppRemoteConfig config,
    String lang,
    List<String> allOrderedSections,
  ) {
    final hasExplicitPoll = allOrderedSections.contains('daily_poll');
    final hasExplicitChart = allOrderedSections.contains('chart_of_the_day');
    final hasExplicitEngagement = allOrderedSections.contains('community_engagement');

    switch (key) {
      case 'whats_new':
        return [WhatsNewSpotlight(key: ValueKey('wn$isPaidMember'), compact: isPaidMember)];
      case 'plans':
        return [HomePlansCard(key: ValueKey('pl$isPaidMember'), subscriber: isPaidMember)];
      case 'picks':
        return [HomePicksCard(key: ValueKey('pk$isPaidMember'), isPaid: isPaidMember)];
      case 'scan_of_day':
        if (!config.features.showFundamentalScans) return const [];
        return [const ScanOfTheDayCard()];
      case 'explore':
        return [
          ExploreGrid(
            tools: _exploreTools(context, config.features, lang),
            openCharts: () => _openStockAnalysis(context),
          ),
        ];
      case 'banners':
        // Removed (Pratik, 22 Dec): the Pro offer with Manoj's photo is now
        // the first slide of the "New in TIDI" card.
        return const [];
      case 'advisory_teasers':
        if (!config.features.showAdvisoryTeasers) return const [];
        return [_buildAdvisoryTeasersSection(context, lang)];
      case 'morning_briefing':
        if (!config.features.showMorningBriefing) return const [];
        return [
          if (allOrderedSections.contains('scan_of_day')) todayHeader(),
          _buildMorningBriefingCard(context, lang, config.features.showInsightShare),
          if (!hasExplicitPoll) const MarketPulsePollCard(),
        ];
      case 'daily_poll':
        return [const MarketPulsePollCard()];
      case 'market_pulse':
        return [
          RepaintBoundary(
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              child: const MarketDataWidget(strip: true),
            ),
          ),
        ];
      case 'portfolio_summary':
        if (AppConfig.advisoryMode != AdvisoryPortfolioMode.modelPortfolio) {
          return const [];
        }
        return [const PortfolioSummaryCard()];
      case 'fundamental_scans':
        return [
          if (config.features.showFundamentalScans)
            _buildFundamentalScansEntryCard(context, lang),
          if (!hasExplicitEngagement) _buildPhase3EntryCardsRow(context, lang),
        ];
      case 'community_engagement':
        return [_buildPhase3EntryCardsRow(context, lang)];
      case 'chart_of_the_day':
        // Removed from Home (Pratik, 22 Dec): Scan of the day lists the scans.
        return const [];
      case 'quick_tools':
        // Folded into Explore; kept for server layouts without 'explore'.
        if (allOrderedSections.contains('explore')) return const [];
        return [_buildQuickToolsGrid(context, config.features, lang)];
      case 'sebi_footer':
        return [
          const SebiComplianceFooter(
            padding: EdgeInsets.fromLTRB(12, 6, 12, 20),
          ),
        ];
      default:
        return const [];
    }
  }

  /// Language switch, right-aligned above the index cards.
  Widget _buildLanguageRow(String lang) {
    final isKn = lang == 'kn';
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 4),
      child: Row(
        children: [
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _langPill('EN', !isKn, () => AppConfigService.instance.setLanguage('en')),
                _langPill('ಕನ್ನಡ', isKn, () => AppConfigService.instance.setLanguage('kn')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _langPill(String label, bool active, VoidCallback onTap, {bool onDark = false}) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? (onDark ? Colors.white : const Color(0xFF0F172A))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active
                ? (onDark ? const Color(0xFF0B3B8C) : Colors.white)
                : (onDark ? Colors.white : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _autoScrollingBanner(
    BuildContext context,
    List<AppBannerConfig> remoteBanners,
    String lang,
  ) {
    final useRemote = remoteBanners.isNotEmpty;
    final itemCount = useRemote ? remoteBanners.length : _fallbackBannerAssets.length;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      height: 164,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: PageView.builder(
          controller: _bannerController,
          itemCount: itemCount,
          onPageChanged: (index) => _currentBanner = index,
          itemBuilder: (context, index) {
            if (!useRemote) {
              return Image.asset(
                _fallbackBannerAssets[index],
                fit: BoxFit.cover,
                width: double.infinity,
              );
            }

            final banner = remoteBanners[index];
            final title = banner.titleFor(lang);
            final subtitle = banner.subtitleFor(lang);
            final cta = banner.ctaLabelFor(lang);

            return InkWell(
              onTap: () => _handleBannerTap(banner),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (banner.imageUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: banner.imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => Container(color: const Color(0xFF0F172A)),
                      errorWidget: (_, __, ___) => Image.asset(
                        _fallbackBannerAssets[index % _fallbackBannerAssets.length],
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                  if (title.isNotEmpty || subtitle.isNotEmpty || cta.isNotEmpty)
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomLeft,
                          end: Alignment.topRight,
                          colors: [
                            Colors.black.withValues(alpha: 0.78),
                            Colors.black.withValues(alpha: 0.15),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (title.isNotEmpty)
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (cta.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                cta,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Pinned near the top of Home: Model Portfolios & Stock Recommendations
  /// blurred-preview teaser cards for high-intent discovery.
  Widget _buildAdvisoryTeasersSection(BuildContext context, String lang) {
    final isKn = lang == 'kn';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Row(
        children: [
          if (AppConfig.advisoryMode == AdvisoryPortfolioMode.modelPortfolio) ...[
            Expanded(
              child: _advisoryTeaserCard(
                title: isKn ? 'ಮಾಡೆಲ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ' : 'Model Portfolios',
                badge: isKn ? 'SEBI RA ಕ್ಯುರೇಟೆಡ್' : 'SEBI RA Curated',
                previewText: isKn
                    ? '4 ಕ್ಯುರೇಟೆಡ್ ಪೋರ್ಟ್‌ಫೋಲಿಯೊ • ಮರುಸಮತೋಲನ'
                    : '4 Curated Portfolios • Rebalance Alerts',
                accent: const Color(0xFF6366F1),
                icon: Icons.account_balance_wallet_outlined,
                locked: !isPaidMember,
                ctaLabel: isKn ? 'ವೀಕ್ಷಿಸಿ' : (isPaidMember ? 'Open' : 'Preview'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ModelPortfolioListPage()),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: _advisoryTeaserCard(
              title: isKn ? 'ಷೇರು ಶಿಫಾರಸುಗಳು' : 'Stock Picks',
              badge: isKn ? 'ಲೈವ್ ಕರೆಗಳು' : 'Live Research',
              previewText: 'High-Conviction • Entry & SL',
              accent: const Color(0xFF0EA5E9),
              icon: Icons.auto_graph_rounded,
              locked: !isPaidMember,
              ctaLabel: isKn ? 'ವೀಕ್ಷಿಸಿ' : (isPaidMember ? 'Open' : 'Preview'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StockRecommendationsPage()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _advisoryTeaserCard({
    required String title,
    required String badge,
    required String previewText,
    required Color accent,
    required IconData icon,
    required bool locked,
    required String ctaLabel,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.25)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: accent.withValues(alpha: 0.12),
                  child: Icon(icon, size: 17, color: accent),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: locked
                        ? const Color(0xFFFEF3C7)
                        : const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (locked)
                        const Icon(Icons.lock_rounded, size: 10, color: Color(0xFFB45309)),
                      if (locked) const SizedBox(width: 3),
                      Text(
                        ctaLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: locked
                              ? const Color(0xFFB45309)
                              : const Color(0xFF166534),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              badge,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
            const SizedBox(height: 8),
            // Blurred teaser strip for non-subscribers
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: locked ? 3.5 : 0.0,
                  sigmaY: locked ? 3.5 : 0.0,
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  color: const Color(0xFFF8FAFC),
                  child: Text(
                    previewText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Compact Morning Briefing Card (8:30 AM Voice Note + 1-Tap Share Insight).
  Widget _buildMorningBriefingCard(
    BuildContext context,
    String lang,
    bool showInsightShare,
  ) {
    final isKn = lang == 'kn';
    return ValueListenableBuilder<MorningBriefing?>(
      valueListenable: AppConfigService.instance.latestBriefingNotifier,
      builder: (context, fetchedBriefing, _) {
        // Only a real, recent note: no placeholder card promising audio.
        final published = fetchedBriefing?.publishedAt;
        if (fetchedBriefing == null ||
            (published != null &&
                DateTime.now().difference(published) > const Duration(days: 3))) {
          return const SizedBox.shrink();
        }
        final briefing = fetchedBriefing;

        return ValueListenableBuilder<BriefingPlaybackState>(
          valueListenable: BriefingAudioController.instance.stateNotifier,
          builder: (context, playback, _) {
            final isThisPlaying =
                playback.currentBriefing?.id == briefing.id && playback.isPlaying;

            return Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isKn ? '🎙️ 8:30 AM ವಾಯ್ಸ್ ನೋಟ್' : '🎙️ 8:30 AM VOICE NOTE',
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (showInsightShare)
                        InkWell(
                          onTap: () => ShareInsightCardSheet.show(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.share_rounded,
                                  size: 13,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isKn ? 'ಹಂಚಿಕೊಳ್ಳಿ' : 'Share Card',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              briefing.titleFor(lang),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (briefing.summaryFor(lang).isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                briefing.summaryFor(lang),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      InkWell(
                        onTap: () => BriefingAudioController.instance.playBriefing(briefing),
                        borderRadius: BorderRadius.circular(28),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: Color(0xFF10B981),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isThisPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Compact Fundamental Scans entry card linking to [FundamentalScansScreen].
  Widget _buildFundamentalScansEntryCard(BuildContext context, String lang) {
    final isKn = lang == 'kn';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: InkWell(
        onTap: () => ScansNav.open(),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FDF4),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFBBF7D0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFF15803D),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.filter_alt_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isKn
                          ? 'ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು (2 ಉಚಿತ + 8 Pro)'
                          : 'Fundamental Scans (2 Free + 8 Pro)',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF14532D),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isKn
                          ? '10 ಲೈವ್ ಸ್ಕ್ಯಾನ್ • ಫಿಲ್ಟರ್‌ಗಳು, ಚಾರ್ಟ್ & 3-ಷೇರು ಹೋಲಿಕೆ'
                          : '10 live screeners • filters, charts & compare up to 4',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF166534),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: Color(0xFF15803D),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Phase 3 entry cards: Watchlist + Ask Manoj.
  Widget _buildPhase3EntryCardsRow(BuildContext context, String lang) {
    final isKn = lang == 'kn';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: ValueListenableBuilder<List<WatchlistItem>>(
        valueListenable: AppConfigService.instance.watchlistNotifier,
        builder: (context, watchlist, _) {
          return ValueListenableBuilder<List<SmartAlertItem>>(
            valueListenable: AppConfigService.instance.alertsNotifier,
            builder: (context, alerts, _) {
              final savedBadge = watchlist.isEmpty
                  ? (isKn ? 'ಷೇರು ಸೇವ್ ಮಾಡಿ' : 'Save stocks to follow')
                  : '${watchlist.length} ${isKn ? 'ಷೇರು' : 'saved'}';

              return Row(
                children: [
                  Expanded(
                    child: _phase3EntryCard(
                      icon: Icons.bookmarks_rounded,
                      accent: const Color(0xFFD97706),
                      bg: const Color(0xFFFFFBEB),
                      borderColor: const Color(0xFFFDE68A),
                      title: isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್' : 'Watchlist',
                      subtitle: savedBadge,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const WatchlistAlertsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _phase3EntryCard(
                      icon: Icons.forum_rounded,
                      accent: const Color(0xFF2563EB),
                      bg: const Color(0xFFEFF6FF),
                      borderColor: const Color(0xFFBFDBFE),
                      image: 'assets/images/manoj_face.jpg',
                      title: isKn ? 'ಮನೋಜ್‌ಗೆ ಕೇಳಿ' : 'Ask Manoj',
                      subtitle: isKn ? 'ಸಮುದಾಯ ಸೇರಿ, ಪ್ರಶ್ನೆ ಕೇಳಿ' : 'Join the community, ask your question',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AskManojQaScreen(),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _phase3EntryCard({
    required IconData icon,
    required Color accent,
    required Color bg,
    required Color borderColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    String? image,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            image != null
                ? CircleAvatar(
                    radius: 19,
                    backgroundColor: accent,
                    child: CircleAvatar(radius: 17.5, backgroundImage: AssetImage(image)),
                  )
                : CircleAvatar(
                    radius: 17,
                    backgroundColor: accent.withValues(alpha: 0.14),
                    child: Icon(icon, size: 18, color: accent),
                  ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openStockAnalysis(BuildContext context) async {
    if (stockData.isEmpty && !_stockDataLoading) {
      await preloadStockData();
    }
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockAnalysisScreen(preloadedStocks: stockData),
      ),
    );
  }

  /// Everyday tools shown in the Explore grid after the new features.
  /// Stock charts and scans are not repeated here (charts is a feature
  /// tile; scans have their own tab).
  List<ExploreTile> _exploreTools(
    BuildContext context,
    HomeFeatureFlags features,
    String lang,
  ) {
    final isKn = lang == 'kn';
    void go(Widget page) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return [
      ExploreTile(
        isKn ? 'ಪ್ರೀ-ಮಾರ್ಕೆಟ್' : 'Pre-Market',
        Icons.settings_input_antenna,
        Colors.blue,
        () => PreMarketDialog.show(context),
      ),
      ExploreTile(
        isKn ? 'ತಾಜಾ ಸುದ್ದಿ' : 'Latest News',
        Icons.live_tv,
        Colors.deepPurple,
        () => go(NewsScreen()),
      ),
      ExploreTile(
        isKn ? 'ಕ್ಯಾಲೆಂಡರ್' : 'Calendar',
        Icons.calendar_month_outlined,
        Colors.orange,
        () => go(const CalendarPage()),
      ),
      ExploreTile(
        isKn ? 'ಕ್ಯಾಲ್ಕುಲೇಟರ್' : 'Calculators',
        Icons.calculate_outlined,
        Colors.teal,
        () => go(const FinancialCalculatorsPage()),
      ),
      ExploreTile(
        isKn ? 'IPO ವಿಶ್ಲೇಷಣೆ' : 'IPO Analysis',
        Icons.rocket_launch_outlined,
        const Color(0xFF0284C7),
        () => go(const IpoListingPage()),
      ),
      ExploreTile(
        isKn ? 'FII / DII ಹರಿವು' : 'FII / DII',
        Icons.account_balance_outlined,
        const Color(0xFF14B8A6),
        () => go(const FiiDiiDataPage()),
      ),
      ExploreTile(
        isKn ? 'ಅತ್ಯುತ್ತಮ ETF' : 'Best ETFs',
        Icons.pie_chart_outline,
        Colors.teal.shade700,
        () => go(const BestEtfPage()),
      ),
      if (features.showInsightShare)
        ExploreTile(
          isKn ? 'ಒಳನೋಟ ಹಂಚಿ' : 'Share Insight',
          Icons.qr_code_2_rounded,
          const Color(0xFF0F172A),
          () => ShareInsightCardSheet.show(context),
        ),
    ];
  }

  Widget _buildQuickToolsGrid(
    BuildContext context,
    HomeFeatureFlags features,
    String lang,
  ) {
    final isKn = lang == 'kn';
    final items = <Map<String, dynamic>>[
      {
        'title': isKn ? 'ಪ್ರೀ-ಮಾರ್ಕೆಟ್' : 'Pre-Market',
        'icon': Icons.settings_input_antenna,
        'color': Colors.blue,
        'onTap': () => PreMarketDialog.show(context),
      },
      {
        'title': isKn ? 'ಷೇರು ವಿಶ್ಲೇಷಣೆ' : 'Stock Analysis',
        'icon': Icons.stacked_bar_chart,
        'color': Colors.lime.shade700,
        'onTap': () async {
          if (stockData.isEmpty && !_stockDataLoading) {
            await preloadStockData();
          }
          if (!context.mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StockAnalysisScreen(preloadedStocks: stockData),
            ),
          );
        },
      },
      {
        'title': isKn ? 'ತಾಜಾ ಸುದ್ದಿ' : 'Latest News',
        'icon': Icons.live_tv,
        'color': Colors.deepPurple,
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => NewsScreen()),
            ),
      },
      {
        'title': isKn ? 'ಕ್ಯಾಲೆಂಡರ್' : 'Calendar',
        'icon': Icons.calendar_month_outlined,
        'color': Colors.orange,
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CalendarPage()),
            ),
      },
      {
        'title': isKn ? 'ಕ್ಯಾಲ್ಕುಲೇಟರ್' : 'Calculators',
        'icon': Icons.calculate_outlined,
        'color': Colors.teal,
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FinancialCalculatorsPage()),
            ),
      },
      if (features.showIpo)
        {
          'title': 'IPO',
          'icon': Icons.new_label_outlined,
          'color': Colors.pinkAccent,
          'onTap': () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const IpoListingPage()),
              ),
        },
      {
        'title': 'FII DII',
        'icon': Icons.cast_for_education,
        'color': Colors.green.shade700,
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FiiDiiDataPage()),
            ),
      },
      {
        'title': isKn ? 'ಅತ್ಯುತ್ತಮ ETF' : 'Best ETFs',
        'icon': Icons.pie_chart_outline,
        'color': Colors.teal.shade700,
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const BestEtfPage()),
            ),
      },
      {
        'title': isKn ? 'ಷೇರು ಸ್ಕ್ಯಾನರ್' : 'Stock Scanner',
        'icon': Icons.radar,
        'color': Colors.indigo,
        'onTap': () async {
          if (stockData.isEmpty && !_stockDataLoading) {
            await preloadStockData();
          }
          if (!context.mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StockScanner(preloadedStocks: stockData),
            ),
          );
        },
      },
      if (features.showFundamentalScans)
        {
          'title': isKn ? 'ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್' : 'Fundamental Scans',
          'icon': Icons.fact_check_outlined,
          'color': const Color(0xFF15803D),
          'onTap': () => ScansNav.open(),
        },
      if (features.showInsightShare)
        {
          'title': isKn ? 'ಒಳನೋಟ ಹಂಚಿ' : 'Share Insight',
          'icon': Icons.qr_code_2_rounded,
          'color': const Color(0xFF0F172A),
          'onTap': () => ShareInsightCardSheet.show(context),
        },
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        childAspectRatio: 0.95,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildDashboardIcon(
          title: item['title'] as String,
          icon: item['icon'] as IconData,
          color: item['color'] as Color,
          onTap: item['onTap'] as VoidCallback,
        );
      },
    );
  }

  Widget _buildDashboardIcon({
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
          border: Border.all(color: Colors.grey.shade200, width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              flex: 2,
              child: CircleAvatar(
                radius: 26,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, size: 26, color: color),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              flex: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
