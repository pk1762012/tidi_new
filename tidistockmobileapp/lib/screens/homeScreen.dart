import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_feather_icons/flutter_feather_icons.dart';
import 'package:tidistockmobileapp/components/home/MarketPage.dart';
import 'package:tidistockmobileapp/components/home/profile/profilePage.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import '../components/home/AcademyPage.dart';
import '../components/home/HomeV2Sections.dart';
import '../components/home/market/ScansHub.dart';
import '../components/home/advisory/StockRecommendationScreen.dart';
import '../components/home/portfolio/ModelPortfolioListPage.dart';
import '../config/app_config.dart';
import '../service/AppConfigService.dart';
import '../service/AqApiService.dart';
import '../service/BriefingAudioController.dart';
import '../service/HomeWidgetService.dart';
import '../service/RebalanceStatusService.dart';
import '../service/SubscriptionService.dart';
import '../components/home/profile/SubscriptionPlanScreen.dart' show showSubscriptionBottomCurtain;
import '../components/home/notifications/NotificationInboxScreen.dart';
import '../service/NotificationInboxService.dart';
import '../widgets/FloatingAudioMiniPlayer.dart';
import '../widgets/PromoOverlaySheet.dart';

class HomeScreen extends StatefulWidget {
  final int currentIndex;
  final Map<String, dynamic>? userData;

  const HomeScreen({
    super.key,
    this.currentIndex = 0,
    this.userData,
  });

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  late int currentIndex;
  int _previousIndex = 0;
  String? imageUrl;
  String _firstName = '';
  String? currentMenu;
  final List<Widget> pages = const [
    MarketPage(),
    StockRecommendationScreen(),
    ScansHub(),
    AcademyPage(),
    ProfilePage(),
  ];

  static const int _scansTab = 2;
  static const int _learnTab = 3;
  static const int _profileTab = 4;

  // Mapping for menu text based on page
  final Map<int, String> _menuMap = {
    0: 'Home',
    1: 'Invest',
    2: 'Scans',
    3: 'Learn',
    4: 'Profile',
  };

  // Floating rebalance alert state
  List<PendingRebalance> _pendingRebalances = [];
  bool _alertDismissed = false;

    // Trial banner state
  bool _isTrial = false;
  int _trialDaysLeft = 0;
  bool _promoChecked = false;

  @override
  void initState() {
    super.initState();
    currentIndex = widget.currentIndex;
    imageUrl = widget.userData?['profilePicture'];
    _loadFirstName();
    currentMenu = _menuMap[currentIndex];
    _loadRebalanceAlerts();
    _loadTrialStatus();
    // Ensure AQ user exists in the background (non-blocking)
    AqApiService.ensureAqRegistration();
    NotificationInboxService.refreshUnreadCount();
    NotificationInboxService.openRequested.addListener(_handleInboxOpenRequest);
    ScansNav.request.addListener(_openScansTab);
    rebalanceStatusRefreshSignal.addListener(_showHomeTab);
    BriefingAudioController.instance.onPreviewCutoffReached = _handleAudioPreviewCutoff;
    HomeWidgetService.instance.attachDeepLinkListener();
    HomeWidgetService.instance.pendingDeepLinkNotifier.addListener(_handleWidgetDeepLink);
    AppConfigService.instance.languageNotifier.addListener(_onLanguageChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleInboxOpenRequest();
      _bootstrapPhase1And2();
    });
  }

  void _handleAudioPreviewCutoff() {
    if (!mounted) return;
    showSubscriptionBottomCurtain(context);
  }

  void _onLanguageChanged() {
    HomeWidgetService.instance.syncMorningPulse();
  }

  Future<void> _bootstrapPhase1And2() async {
    await AppConfigService.instance.fetchAppConfig();
    await AppConfigService.instance.fetchLatestBriefing();
    await HomeWidgetService.instance.syncMorningPulse();

    // Handle cold-start deep link from Home-Screen Morning Pulse widget
    final initialLink = await HomeWidgetService.instance.consumeInitialDeepLink();
    if (initialLink != null && initialLink.contains('morning-pulse')) {
      await BriefingAudioController.instance.playLatestBriefing();
    }

    // Check server-driven promotional bottom-sheet overlay once per launch
    // One-time "What's new" sheet after an update; skip the promo that launch.
    if (mounted && !_promoChecked) {
      await NewBadges.load();
      if (mounted && await showWhatsNewSheet(context)) _promoChecked = true;
    }
    if (mounted && !_promoChecked) {
      _promoChecked = true;
      await PromoOverlaySheet.maybeShow(
        context,
        onOpenAcademyTab: () {
          if (!mounted) return;
          setState(() {
            currentIndex = _learnTab;
            currentMenu = _menuMap[_learnTab];
          });
        },
      );
    }
  }

  void _openScansTab() {
    if (!mounted || ScansNav.request.value == null) return;
    setState(() {
      currentIndex = _scansTab;
      currentMenu = _menuMap[_scansTab];
    });
  }

  void _goHome() {
    if (!mounted) return;
    setState(() {
      currentIndex = 0;
      currentMenu = _menuMap[0];
    });
  }

  void _handleWidgetDeepLink() {
    final uri = HomeWidgetService.instance.pendingDeepLinkNotifier.value;
    if (uri == null || uri.isEmpty) return;
    HomeWidgetService.instance.pendingDeepLinkNotifier.value = null;
    if (uri.contains('morning-pulse')) {
      BriefingAudioController.instance.playLatestBriefing();
    }
  }

  /// "Back to Home" from an execution screen pops to this shell, which kept
  /// whatever tab was open (often the portfolio tab). Switch to the Home tab,
  /// whose rebalance card offers Retry / Repair (Tidi QA #16/#17).
  void _showHomeTab() {
    if (!mounted) return;
    setState(() {
      currentIndex = 0;
      currentMenu = _menuMap[0];
    });
    _loadRebalanceAlerts();
  }

  void _handleInboxOpenRequest() {
    if (!mounted || !NotificationInboxService.openRequested.value) return;
    NotificationInboxService.openRequested.value = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const NotificationInboxScreen()),
      ).then((_) => NotificationInboxService.refreshUnreadCount());
    });
  }

  @override
  void dispose() {
    NotificationInboxService.openRequested.removeListener(_handleInboxOpenRequest);
    ScansNav.request.removeListener(_openScansTab);
    rebalanceStatusRefreshSignal.removeListener(_showHomeTab);
    HomeWidgetService.instance.pendingDeepLinkNotifier.removeListener(_handleWidgetDeepLink);
    AppConfigService.instance.languageNotifier.removeListener(_onLanguageChanged);
    if (BriefingAudioController.instance.onPreviewCutoffReached == _handleAudioPreviewCutoff) {
      BriefingAudioController.instance.onPreviewCutoffReached = null;
    }
    super.dispose();
  }

  Future<void> _loadTrialStatus() async {
    final status = await SubscriptionService.getStatus();
    if (mounted && status.isTrial) {
      setState(() {
        _isTrial = true;
        _trialDaysLeft = status.daysLeft ?? 0;
      });
    }
  }

  Future<void> _loadRebalanceAlerts() async {
    if (AppConfig.advisoryMode != AdvisoryPortfolioMode.modelPortfolio) return;
    final email = await AqApiService.resolveUserEmail();
    if (email == null || !mounted) return;
    try {
      final connectedBroker = await RebalanceStatusService.fetchConnectedBrokerName(email);
      final pending = await RebalanceStatusService.fetchPendingRebalances(
        email,
        connectedBroker: connectedBroker,
      );
      if (mounted) setState(() => _pendingRebalances = pending);
    } catch (_) {}
  }

  Future<void> _loadFirstName() async {
    final name = (await const FlutterSecureStorage().read(key: 'first_name'))?.trim() ?? '';
    // A sign-up placeholder ("User") reads badly in a greeting.
    final clean = name.toLowerCase() == 'user' ? '' : name.split(' ').first;
    if (mounted && clean != _firstName) setState(() => _firstName = clean);
  }

  Widget _homeGreeting() => ValueListenableBuilder<String>(
        valueListenable: AppConfigService.instance.languageNotifier,
        builder: (_, lang, __) {
          final hi = lang == 'kn' ? 'ನಮಸ್ಕಾರ' : 'Hello';
          return Text(
            _firstName.isEmpty ? hi : '$hi, $_firstName',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: lightColorScheme.primary, fontSize: 18, fontWeight: FontWeight.w700),
          );
        },
      );

  Widget _langSwitch() => ValueListenableBuilder<String>(
        valueListenable: AppConfigService.instance.languageNotifier,
        builder: (_, lang, __) {
          Widget pill(String label, String code) {
            final on = lang == code;
            return GestureDetector(
              onTap: () => AppConfigService.instance.setLanguage(code),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: on ? const Color(0xFF0F172A) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: on ? Colors.white : const Color(0xFF475569))),
              ),
            );
          }

          return Center(
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [pill('EN', 'en'), pill('ಕನ್ನಡ', 'kn')]),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationInboxService.unreadCount,
      builder: (context, unreadCount, _) => PopScope(
      // Back on any other tab returns to Home instead of leaving the app.
      canPop: currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome();
      },
      child: CustomScaffold(
      allowBackNavigation: false,
      onBack: currentIndex == 0 ? null : _goHome,
      displayActions: true,
      imageUrl: imageUrl,
      // Home tab: greeting + language switch in the bar, no "Home" label.
      menu: currentIndex == 0 ? null : currentMenu,
      title: currentIndex == 0 ? _homeGreeting() : null,
      extraActions: currentIndex == 0 &&
              AppConfigService.instance.configNotifier.value.features.showLanguageToggle
          ? [_langSwitch()]
          : null,
      notificationUnreadCount: unreadCount,
      onNotificationsTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NotificationInboxScreen()),
        );
        NotificationInboxService.refreshUnreadCount();
      },
      onProfileTap: () => setState(() {
        if (currentIndex == _profileTab) {
          // Toggle back to previous tab
          currentIndex = _previousIndex;
          currentMenu = _menuMap[_previousIndex];
        } else {
          _previousIndex = currentIndex;
          currentIndex = _profileTab;
          currentMenu = _menuMap[_profileTab];
        }
      }),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            pages[currentIndex],
            // Trial banner — visible on Market tab
            if (_isTrial && currentIndex == 0)
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: _buildTrialBanner(),
              ),
            // Floating rebalance alert — only visible on Advisory tab when in Model Portfolio mode
            if (_pendingRebalances.isNotEmpty &&
                !_alertDismissed &&
                currentIndex == 1 &&
                AppConfig.advisoryMode == AdvisoryPortfolioMode.modelPortfolio)
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: _buildFloatingRebalanceAlert(),
              ),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FloatingAudioMiniPlayer(
              onUpgradeTap: () => showSubscriptionBottomCurtain(context),
            ),
            _buildBottomBar(),
          ],
        ),
      ),
      ),
      ),
    );
  }

  Widget _buildTrialBanner() {
    final daysText = _trialDaysLeft == 1 ? '1 day' : '$_trialDaysLeft days';
    return GestureDetector(
      onTap: () => showSubscriptionBottomCurtain(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.teal.shade500, Colors.teal.shade700],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.teal.withOpacity(0.3),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.star_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Free Trial: $daysText left',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'View Plans',
                style: TextStyle(
                  color: Colors.teal.shade700,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingRebalanceAlert() {
    final first = _pendingRebalances.first;
    final label = _pendingRebalances.length == 1
        ? "Rebalance: ${first.modelName}"
        : "${_pendingRebalances.length} Rebalances Pending";

    return Dismissible(
      key: const Key('rebalance_alert'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => setState(() => _alertDismissed = true),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.mediumImpact();
          if (_pendingRebalances.length == 1) {
            // Navigate directly to ModelPortfolioListPage which handles rebalance
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ModelPortfolioListPage()),
            );
          } else {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ModelPortfolioListPage()),
            );
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.orange.shade600, Colors.orange.shade800],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.orange.withOpacity(0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.sync_alt_rounded, color: Colors.white, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  "Review",
                  style: TextStyle(
                    color: Colors.orange.shade700,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => setState(() => _alertDismissed = true),
                child: const Icon(Icons.close, color: Colors.white70, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      height: 70,
      decoration: BoxDecoration(
        color: lightColorScheme.primary.withOpacity(0.06),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(
          top: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _navItem(FeatherIcons.home, 'Home', 0),
          _navItem(FeatherIcons.target, 'Invest', 1),
          _navItem(FeatherIcons.search, 'Scans', _scansTab),
          _navItem(FeatherIcons.bookOpen, 'Learn', _learnTab),
        ],
      ),
    );
  }

  Widget _navItem(IconData icon, String label, int index) {
    final bool active = currentIndex == index;

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.selectionClick();
            if (index == _scansTab) NewBadges.markSeen('scans');
            setState(() {
              currentIndex = index;
              currentMenu = _menuMap[index]; // update menu text
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        icon,
                        size: active ? 26 : 22,
                        color: active ? lightColorScheme.primary : Colors.black,
                      ),
                    ),
                    if (index == _scansTab)
                      Positioned(
                        right: -4,
                        top: -2,
                        child: ValueListenableBuilder<Set<String>>(
                          valueListenable: NewBadges.seen,
                          builder: (_, seen, __) => seen.contains('scans')
                              ? const SizedBox.shrink()
                              : Container(
                                  width: 9,
                                  height: 9,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF16A34A),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? lightColorScheme.primary : Colors.black,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
