// Home v2 (design: Figma "TIDI Wealth app — home redesign", Option A).
//
// The first screen now leads with what TIDI sells and what is new:
//   1. What's new spotlight  (swipeable, 14 days after an update, dismissible)
//   2. Model portfolios card (real plans, minimum amount, Invest)
//   3. Today's stock picks   (live count; blurred for free users)
//   4. Scan of the day       (rotates through the fundamental scans)
//   5. Explore grid          (newer features, NEW badge until first opened)
// plus a one-time "What's new" sheet after updating.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../models/model_portfolio.dart';
import '../../service/ApiService.dart';
import '../../service/AppConfigService.dart';
import '../../service/AqApiService.dart';
import 'advisory/StockRecommendationPage.dart';
import 'market/AskManojQaScreen.dart';
import 'market/FiiDiiDataPage.dart';
import 'market/ScansHub.dart' show ScansNav;
import 'market/IpoListingPage.dart';
import 'market/StockAnalysisScreen.dart';
import 'market/WatchlistAlertsScreen.dart';
import 'portfolio/ModelPortfolioDetailPage.dart';
import 'portfolio/ModelPortfolioListPage.dart';
import 'profile/SubscriptionPlanScreen.dart' show showSubscriptionBottomCurtain;

const _storage = FlutterSecureStorage();

/// Bump when a release has new features to announce.
const String kWhatsNewRelease = '3.0.69';
const Duration _kSpotlightWindow = Duration(days: 14);

const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _link = Color(0xFF2563EB);

// ─────────────────────────────────────────────────────────────────────────
// NEW badges: shown until the feature is opened once.
// ─────────────────────────────────────────────────────────────────────────
class NewBadges {
  NewBadges._();
  static final ValueNotifier<Set<String>> seen = ValueNotifier(<String>{});
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _storage.read(key: 'home_v2_seen_features') ?? '';
    seen.value = raw.split(',').where((s) => s.isNotEmpty).toSet();
  }

  static Future<void> markSeen(String key) async {
    if (seen.value.contains(key)) return;
    seen.value = {...seen.value, key};
    await _storage.write(key: 'home_v2_seen_features', value: seen.value.join(','));
  }

  static bool isNew(String key) => !seen.value.contains(key);
}

Widget _newPill({double size = 9}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFDCFCE7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(_isKn ? 'ಹೊಸ' : 'NEW',
          style: TextStyle(
              fontSize: size, fontWeight: FontWeight.w800, color: const Color(0xFF15803D))),
    );

Widget _sectionHead(String title, {String? action, VoidCallback? onAction}) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
          ),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(action,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: _link)),
            ),
        ],
      ),
    );

BoxDecoration _cardBox({Color color = Colors.white, Color border = _line}) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: border),
    );

void _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));


/// Kannada for the home cards' fixed text; English stays the source.
const Map<String, String> _kn = {
  'Fundamental Scans': 'ಮೂಲಭೂತ ಸ್ಕ್ಯಾನ್‌ಗಳು',
  '10 ready-made scans on 2,000+ stocks: Consistent Compounders, Debt Reduction, Dividend Quality…': '2,000+ ಷೇರುಗಳ ಮೇಲೆ 10 ಸಿದ್ಧ ಸ್ಕ್ಯಾನ್‌ಗಳು: ಸ್ಥಿರ ಬೆಳವಣಿಗೆ, ಸಾಲ ಕಡಿತ, ಡಿವಿಡೆಂಡ್ ಗುಣಮಟ್ಟ…',
  'Stock Charts': 'ಷೇರು ಚಾರ್ಟ್‌ಗಳು',
  'Price charts with results and ratios for any stock': 'ಯಾವುದೇ ಷೇರಿನ ಬೆಲೆ ಚಾರ್ಟ್, ಫಲಿತಾಂಶಗಳು ಮತ್ತು ಅನುಪಾತಗಳು',
  'Watchlist': 'ವಾಚ್‌ಲಿಸ್ಟ್',
  'Save stocks and follow their prices in one place': 'ಷೇರುಗಳನ್ನು ಉಳಿಸಿ, ಅವುಗಳ ಬೆಲೆಯನ್ನು ಒಂದೇ ಕಡೆ ಗಮನಿಸಿ',
  'Ask Manoj': 'ಮನೋಜ್‌ಗೆ ಕೇಳಿ',
  'Join the TIDI community and ask Manoj your questions': 'TIDI ಸಮುದಾಯ ಸೇರಿ, ನಿಮ್ಮ ಪ್ರಶ್ನೆಗಳನ್ನು ಮನೋಜ್‌ಗೆ ಕೇಳಿ',
  'IPO Analysis': 'IPO ವಿಶ್ಲೇಷಣೆ',
  'Upcoming and live IPOs': 'ಮುಂಬರುವ ಮತ್ತು ಲೈವ್ IPOಗಳು',
  'Institutional flows': 'ಸಾಂಸ್ಥಿಕ ಹೂಡಿಕೆ ಹರಿವು',
  'Analyst reports on top stocks': 'ಪ್ರಮುಖ ಷೇರುಗಳ ಕುರಿತು ವಿಶ್ಲೇಷಕರ ವರದಿಗಳು',
  'By Manoj Kumar A, SEBI-registered Research Analyst': 'ಮನೋಜ್ ಕುಮಾರ್ ಎ, SEBI ನೋಂದಾಯಿತ ಸಂಶೋಧನಾ ವಿಶ್ಲೇಷಕರು',
  'See TIDI Pro →': 'TIDI Pro ನೋಡಿ →',
  'NEW IN TIDI': 'TIDI ಯಲ್ಲಿ ಹೊಸದು',
  'Min. investment': 'ಕನಿಷ್ಠ ಹೂಡಿಕೆ',
  'Invest in Portfolios': 'ಪೋರ್ಟ್‌ಫೋಲಿಯೊಗಳಲ್ಲಿ ಹೂಡಿಕೆ',
  'Invest': 'ಹೂಡಿಕೆ',
  'Today\'s stock picks': 'ಇಂದಿನ ಷೇರು ಆಯ್ಕೆಗಳು',
  'New research calls appear here as soon as they are published.': 'ಹೊಸ ಸಂಶೋಧನಾ ಕರೆಗಳು ಪ್ರಕಟವಾದ ತಕ್ಷಣ ಇಲ್ಲಿ ಕಾಣಿಸುತ್ತವೆ.',
  'Unlock with Pro': 'Pro ಮೂಲಕ ತೆರೆಯಿರಿ',
  'Scan of the day': 'ಇಂದಿನ ಸ್ಕ್ಯಾನ್',
  'Open scan →': 'ಸ್ಕ್ಯಾನ್ ತೆರೆಯಿರಿ →',
  'Explore': 'ಅನ್ವೇಷಿಸಿ',
  'Today': 'ಇಂದು',
  'What\'s new in TIDI Wealth': 'TIDI Wealth ನಲ್ಲಿ ಹೊಸದೇನು',
  'Later': 'ನಂತರ',
  'See all': 'ಎಲ್ಲಾ ನೋಡಿ',
};

bool get _isKn => AppConfigService.instance.languageNotifier.value == 'kn';
String _t(String en) => _isKn ? (_kn[en] ?? en) : en;

// ─────────────────────────────────────────────────────────────────────────
// Feature catalogue (spotlight, explore grid, what's-new sheet)
// ─────────────────────────────────────────────────────────────────────────
class _Feature {
  const _Feature(this.key, this.title, this.blurb, this.icon, this.color, this.open,
      {this.isNew = true});
  final String key;
  final String title;
  final String blurb;
  final IconData icon;
  final Color color;
  final void Function(BuildContext) open;
  final bool isNew;
}

final List<_Feature> _features = [
  _Feature('scans', 'Fundamental Scans',
      '10 ready-made scans on 2,000+ stocks: Consistent Compounders, Debt Reduction, Dividend Quality…',
      Icons.manage_search_rounded, const Color(0xFF0EA5E9),
      (c) => ScansNav.open()),
  _Feature('charts', 'Stock Charts', 'Price charts with results and ratios for any stock',
      Icons.candlestick_chart_rounded, const Color(0xFF6366F1),
      (c) => _push(c, const StockAnalysisScreen(preloadedStocks: []))),
  _Feature('watchlist', 'Watchlist', 'Save stocks and follow their prices in one place',
      Icons.bookmark_border_rounded, const Color(0xFFF59E0B),
      (c) => _push(c, const WatchlistAlertsScreen())),
  _Feature('ask_manoj', 'Ask Manoj', 'Join the TIDI community and ask Manoj your questions',
      Icons.record_voice_over_outlined, const Color(0xFFEC4899),
      (c) => _push(c, const AskManojQaScreen())),
  _Feature('ipo', 'IPO Analysis', 'Upcoming and live IPOs', Icons.rocket_launch_outlined,
      const Color(0xFF0284C7), (c) => _push(c, const IpoListingPage()),
      isNew: false),
  _Feature('fii_dii', 'FII / DII', 'Institutional flows', Icons.account_balance_outlined,
      const Color(0xFF14B8A6), (c) => _push(c, const FiiDiiDataPage()),
      isNew: false),
];

void _openFeature(BuildContext context, _Feature f) {
  NewBadges.markSeen(f.key);
  f.open(context);
}

// ─────────────────────────────────────────────────────────────────────────
// 1. What's new spotlight
// ─────────────────────────────────────────────────────────────────────────
class WhatsNewSpotlight extends StatefulWidget {
  const WhatsNewSpotlight({super.key, this.compact = false});
  final bool compact;

  @override
  State<WhatsNewSpotlight> createState() => _WhatsNewSpotlightState();
}

class _WhatsNewSpotlightState extends State<WhatsNewSpotlight> {
  bool _visible = false;
  int _page = 0;
  final _controller = PageController();
  Timer? _auto;
  final _items = _features.where((f) => f.isNew).take(4).toList();

  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    final dismissed = await _storage.read(key: 'spotlight_dismissed_$kWhatsNewRelease');
    if (dismissed == '1') return;
    var first = await _storage.read(key: 'spotlight_first_$kWhatsNewRelease');
    if (first == null) {
      first = DateTime.now().toIso8601String();
      await _storage.write(key: 'spotlight_first_$kWhatsNewRelease', value: first);
    }
    final since = DateTime.tryParse(first) ?? DateTime.now();
    if (DateTime.now().difference(since) > _kSpotlightWindow) return;
    if (!mounted) return;
    setState(() => _visible = true);
    if (!widget.compact) {
      _auto = Timer.periodic(const Duration(seconds: 6), (_) {
        if (!_controller.hasClients) return;
        _controller.animateToPage((_page + 1) % _count,
            duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
      });
    }
  }

  Future<void> _dismiss() async {
    _auto?.cancel();
    setState(() => _visible = false);
    await _storage.write(key: 'spotlight_dismissed_$kWhatsNewRelease', value: '1');
  }

  @override
  void dispose() {
    _auto?.cancel();
    _controller.dispose();
    super.dispose();
  }

  // Same light mint look as the "High Quality Research Ideas" banner.
  static const _gradient = LinearGradient(
    colors: [Color(0xFFEFFAF5), Color(0xFFE6F1FB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const _navy = Color(0xFF0F2547);
  static final _border = Border.all(color: const Color(0xFFCFE3EC));

  int get _count => _items.length + 1;

  Widget _proSlide(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: ClipRRect(
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(20)),
            child: ShaderMask(
              // Fade the photo's left edge into the card.
              shaderCallback: (r) => const LinearGradient(
                colors: [Colors.transparent, Colors.black],
                stops: [0, 0.3],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: Image.asset('assets/images/manoj_spotlight.jpg',
                  fit: BoxFit.cover, height: 172, width: 150),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 150, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: const Color(0xFFCFE3EC)),
                    borderRadius: BorderRadius.circular(999)),
                child: const Text('TIDI PRO',
                    style: TextStyle(
                        fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF0F9D7A))),
              ),
              const SizedBox(height: 10),
              Text(_t('Analyst reports on top stocks'),
                  maxLines: 2,
                  style: TextStyle(
                      color: _navy, fontSize: 17, height: 1.15, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(_t('By Manoj Kumar A, SEBI-registered Research Analyst'),
                  maxLines: 2,
                  style: TextStyle(color: Color(0xFF475569), fontSize: 12, height: 1.3)),
              const Spacer(),
              const SizedBox(height: 10), // keep a gap even when the text is long
              GestureDetector(
                onTap: () => showSubscriptionBottomCurtain(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration:
                      BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(999)),
                  child: Text(_t('See TIDI Pro →'),
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible || _items.isEmpty) return const SizedBox.shrink();
    if (widget.compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showWhatsNewSheet(context, force: true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration:
                BoxDecoration(gradient: _gradient, border: _border, borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                const Text('NEW  ',
                    style: TextStyle(
                        color: Color(0xFF0F9D7A), fontWeight: FontWeight.w900, fontSize: 12)),
                Expanded(
                  child: Text(_items.map((f) => _t(f.title)).take(3).join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: _navy, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ),
                const Icon(Icons.arrow_forward_rounded, color: _navy, size: 18),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Container(
        height: 172,
        decoration: BoxDecoration(gradient: _gradient, border: _border, borderRadius: BorderRadius.circular(20)),
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: _count,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (context, i) {
                // First slide: TIDI Pro with Manoj (replaces the old banner row).
                if (i == 0) return _proSlide(context);
                final f = _items[i - 1];
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: const Color(0xFFCFE3EC)),
                            borderRadius: BorderRadius.circular(999)),
                        child: Text(_t('NEW IN TIDI'),
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F9D7A))),
                      ),
                      const SizedBox(height: 10),
                      Text(_t(f.title),
                          style: const TextStyle(
                              color: _navy, fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(_t(f.blurb),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF475569), fontSize: 12.5, height: 1.3)),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => _openFeature(context, f),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                              color: _navy, borderRadius: BorderRadius.circular(999)),
                          child: Text(_isKn ? '${_t(f.title)} ಪ್ರಯತ್ನಿಸಿ →' : 'Try ${f.title} →',
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: 'Hide',
                icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B), size: 20),
                onPressed: _dismiss,
              ),
            ),
            Positioned(
              right: 16,
              bottom: 18,
              child: Row(
                children: List.generate(
                  _count,
                  (i) => Container(
                    width: i == _page ? 14 : 6,
                    height: 6,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: _navy.withValues(alpha: i == _page ? 0.9 : 0.25),
                      borderRadius: BorderRadius.circular(3),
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
}

// ─────────────────────────────────────────────────────────────────────────
// 2. Model portfolios card
// ─────────────────────────────────────────────────────────────────────────
class HomePlansCard extends StatefulWidget {
  const HomePlansCard({super.key, this.subscriber = false, this.asTiles = false});
  final bool subscriber;

  /// Plans sheet: one tile per portfolio, styled like the Pro plan tiles.
  final bool asTiles;

  @override
  State<HomePlansCard> createState() => _HomePlansCardState();
}

class _HomePlansCardState extends State<HomePlansCard> {
  List<ModelPortfolio> _plans = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final email = await AqApiService.resolveUserEmail() ?? '';
    try {
      await AqApiService.instance.getCachedPortfolios(
        email: email,
        onData: (data, {required fromCache}) {
          List raw = const [];
          if (data is List) {
            raw = data;
          } else if (data is Map) {
            raw = (data['data'] ?? data['portfolios'] ?? data['models'] ?? const []) as List;
          }
          final plans = <ModelPortfolio>[];
          for (final e in raw) {
            if (e is! Map || e['draft'] == true) continue;
            try {
              final p = ModelPortfolio.fromJson(Map<String, dynamic>.from(e));
              // Skip test/placeholder plans.
              if (p.minInvestment < 1000 || p.modelName.toLowerCase() == 'test') continue;
              plans.add(p);
            } catch (_) {}
          }
          if (!mounted || (fromCache && plans.isEmpty && _plans.isNotEmpty)) return;
          setState(() => _plans = plans);
        },
      );
    } catch (_) {}
  }

  String _inr(int v) {
    final s = v.toString();
    if (s.length <= 3) return '₹$s';
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '₹${parts.join(',')},$last3';
  }

  String _meta(ModelPortfolio p) {
    // No returns here: performance is shown with its disclosures on the
    // detail page (which also withholds CAGR until it is meaningful).
    // One line only (Pratik, 22 Dec): risk and rebalance frequency are on
    // the detail page.
    return '${_t('Min. investment')} ${_inr(p.minInvestment)}';
  }

  Widget _tile(BuildContext context, ModelPortfolio p) => GestureDetector(
        onTap: () => _push(context, ModelPortfolioDetailPage(portfolio: p)),
        child: Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [
              BoxShadow(
                blurRadius: 8,
                spreadRadius: 1,
                offset: const Offset(0, 3),
                color: Colors.black.withValues(alpha: 0.07),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.modelName,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w600, color: Colors.black87)),
                    const SizedBox(height: 3),
                    Text('${_t('Min. investment')} ${_inr(p.minInvestment)}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    // Other billing periods, when a portfolio has more than one.
                    for (final f in _fees(p).skip(1))
                      Text('${_isKn ? 'ಅಥವಾ' : 'or'} ${f.$1} ${f.$2}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF2563EB))),
                  ],
                ),
              ),
              if (_fee(p) != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_fee(p)!.$1,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                    Text(_fee(p)!.$2,
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500)),
                  ],
                ),
              const SizedBox(width: 8),
              Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey.shade600),
            ],
          ),
        ),
      );

  /// Lowest subscription fee and its period, e.g. ("₹6,000", "per year").
  (String, String)? _fee(ModelPortfolio p) {
    final all = _fees(p);
    return all.isEmpty ? null : all.first;
  }

  /// Every billing period, cheapest first.
  List<(String, String)> _fees(ModelPortfolio p) {
    final entries = p.pricing.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return [
      for (final e in entries)
        (
          _inr(e.value),
          switch (e.key.toLowerCase().replaceAll(RegExp(r'[-_\s]'), '')) {
            'monthly' => _isKn ? 'ಪ್ರತಿ ತಿಂಗಳು' : 'per month',
            'quarterly' => _isKn ? 'ಪ್ರತಿ 3 ತಿಂಗಳು' : 'per 3 months',
            'halfyearly' => _isKn ? 'ಪ್ರತಿ 6 ತಿಂಗಳು' : 'per 6 months',
            'yearly' || 'annual' => _isKn ? 'ಪ್ರತಿ ವರ್ಷ' : 'per year',
            'onetime' => _isKn ? 'ಒಮ್ಮೆ ಮಾತ್ರ' : 'one-time',
            _ => e.key,
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_plans.isEmpty) return const SizedBox.shrink();
    if (widget.asTiles) {
      return Column(children: [for (final p in _plans) _tile(context, p)]);
    }
    if (widget.subscriber) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _push(context, const ModelPortfolioListPage()),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: _cardBox(),
            child: Row(
              children: [
                Expanded(
                  child: Text(_isKn ? 'TIDI ಮಾದರಿ ಪೋರ್ಟ್‌ಫೋಲಿಯೊಗಳು (${_plans.length})' : 'Explore TIDI model portfolios (${_plans.length})',
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700, color: _ink)),
                ),
                const Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
        ),
      );
    }
    final shown = _plans.take(3).toList();
    // Compact (Pratik, 22 Dec): one tight row per plan, "See all" in the header.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        decoration: _cardBox(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_t('Invest in Portfolios'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
                ),
                if (_plans.length > shown.length)
                  GestureDetector(
                    onTap: () => _push(context, const ModelPortfolioListPage()),
                    child: Text('${_t('See all')} (${_plans.length}) →',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700, color: _link)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (int i = 0; i < shown.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
              InkWell(
                onTap: () => _push(context, ModelPortfolioDetailPage(portfolio: shown[i])),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(shown[i].modelName,
                                style: const TextStyle(
                                    fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink)),
                            Text(_meta(shown[i]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, color: _muted)),
                          ],
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () =>
                            _push(context, ModelPortfolioDetailPage(portfolio: shown[i])),
                        child: Text(_t('Invest'),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// 3. Today's stock picks
// ─────────────────────────────────────────────────────────────────────────
class HomePicksCard extends StatefulWidget {
  const HomePicksCard({super.key, required this.isPaid});
  final bool isPaid;

  @override
  State<HomePicksCard> createState() => _HomePicksCardState();
}

class _HomePicksCardState extends State<HomePicksCard> {
  List _live = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await ApiService().getCachedStockRecommendations(
        limit: 10,
        offset: 0,
        status: 'LIVE',
        type: null,
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          setState(() {
            _live = data is List ? data : const [];
            _loaded = true;
          });
        },
      );
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  String _num(dynamic v) {
    final d = double.tryParse('$v');
    if (d == null) return '—';
    return d >= 100 ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final rows = _live.take(2).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _push(context, const StockRecommendationsPage()),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(_t("Today's stock picks"),
                        style: TextStyle(
                            color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  if (_live.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: const Color(0xFFF43F5E),
                          borderRadius: BorderRadius.circular(999)),
                      child: Text('${_live.length}${_live.length >= 10 ? '+' : ''} LIVE',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Text(_t('New research calls appear here as soon as they are published.'),
                    style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 12)),
              for (final r in rows)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                      color: const Color(0xFF1F2937), borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.isPaid ? '${r['stockSymbol'] ?? r['stockName'] ?? ''}' : '●●●●●●●',
                          style: TextStyle(
                              color: widget.isPaid ? Colors.white : const Color(0xFF9CA3AF),
                              fontSize: 13,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        widget.isPaid
                            ? '${r['action'] ?? 'BUY'} ₹${_num(r['triggerPrice'])} → ₹${_num(r['targetPrice'])} · SL ₹${_num(r['stopLoss'])}'
                            : '${r['action'] ?? 'BUY'} · Entry ₹••• · Target ₹••• · SL ₹•••',
                        style: TextStyle(
                            color: widget.isPaid ? const Color(0xFFD1D5DB) : const Color(0xFF6B7280),
                            fontSize: 11),
                      ),
                    ],
                  ),
                ),
              if (!widget.isPaid) ...[
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _ink,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => showSubscriptionBottomCurtain(context),
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: Text(_t('Unlock with Pro'),
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// 4. Scan of the day
// ─────────────────────────────────────────────────────────────────────────
class ScanOfTheDayCard extends StatefulWidget {
  const ScanOfTheDayCard({super.key});

  @override
  State<ScanOfTheDayCard> createState() => _ScanOfTheDayCardState();
}

class _ScanOfTheDayCardState extends State<ScanOfTheDayCard> {
  FundamentalScanItem? _scan;
  List<FundamentalScanItem> _all = const [];
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final scans = await AppConfigService.instance.fetchFundamentalScans();
      if (!mounted || scans.isEmpty) return;
      setState(() {
        _scan = FundamentalScanItem.ofTheDay(scans);
        _all = scans;
        _total = scans.length;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = _scan;
    if (s == null) return const SizedBox.shrink();
    final isKn = AppConfigService.instance.languageNotifier.value == 'kn';
    final title = isKn && (s.titleKn?.isNotEmpty ?? false) ? s.titleKn! : s.titleEn;
    // Opens the Scans tab itself, not a separate page (Pratik, 22 Dec).
    void open([String? id]) {
      NewBadges.markSeen('scans');
      ScansNav.open(id ?? s.id);
    }

    return Column(
      children: [
        // Slim (Pratik, 22 Dec): only the screener tags. Today's scan comes
        // first with its match count; no title, description or "All scans".
        _sectionHead(_t('Scan of the day')),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration:
                  _cardBox(color: const Color(0xFFEEF2FF), border: const Color(0xFFC7D2FE)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _tag(
                          title,
                          today: true,
                          locked: !s.isFree,
                          onTap: () => open(s.id),
                        ),
                        for (final o in _all.where((o) => o.id != s.id).take(4))
                          _tag(
                            isKn && (o.titleKn?.isNotEmpty ?? false) ? o.titleKn! : o.titleEn,
                            locked: !o.isFree,
                            onTap: () => open(o.id),
                          ),
                    if (_all.length > 5)
                          _tag(
                            _isKn ? 'ಇನ್ನಷ್ಟು (${_all.length - 5}) →' : '+${_all.length - 5} more →',
                            strong: true,
                            onTap: () {
                              NewBadges.markSeen('scans');
                              ScansNav.open();
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
        ),
      ],
    );
  }

  Widget _tag(String t,
          {bool locked = false, bool strong = false, bool today = false, required VoidCallback onTap}) =>
      InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: strong ? const Color(0xFF4338CA) : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: today ? const Color(0xFF4338CA) : const Color(0xFFC7D2FE),
                width: today ? 1.5 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (today) ...[
                const Icon(Icons.star_rounded, size: 13, color: Color(0xFFF59E0B)),
                const SizedBox(width: 4),
              ],
              if (locked) ...[
                const Icon(Icons.lock_outline_rounded, size: 12, color: Color(0xFF6366F1)),
                const SizedBox(width: 4),
              ],
              Text(t,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: strong ? Colors.white : const Color(0xFF312E81))),
            ],
          ),
        ),
      );

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration:
            BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(t,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF4338CA))),
      );
}

// ─────────────────────────────────────────────────────────────────────────
// 5. Explore grid
// ─────────────────────────────────────────────────────────────────────────
/// A tool tile supplied by the host page (pre-market, news, calculators…).
class ExploreTile {
  const ExploreTile(this.title, this.icon, this.color, this.onTap);
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

/// Everything you can open from Home, in one grid: new features first
/// (with NEW pills), then the everyday tools passed in as [tools].
class ExploreGrid extends StatelessWidget {
  const ExploreGrid({super.key, this.tools = const [], this.openCharts});
  final List<ExploreTile> tools;

  /// Opens Stock Charts with preloaded data when the host has it.
  final VoidCallback? openCharts;

  @override
  Widget build(BuildContext context) {
    // Scans live in their own tab; IPO and FII/DII come in via [tools].
    const skip = {'scans', 'ipo', 'fii_dii'};
    final items = _features.where((f) => !skip.contains(f.key)).toList();

    Widget tile({
      required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap,
      bool showNew = false,
    }) => InkWell(
      // Same look as the original quick tools: round icon, centred label.
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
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
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(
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
            if (showNew)
              Positioned(top: -4, right: -2, child: _newPill(size: 8.5)),
          ],
        ),
      ),
    );

    return Column(
      children: [
        _sectionHead(_t('Explore')),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: ValueListenableBuilder(
            valueListenable: NewBadges.seen,
            builder: (context, _, __) => GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.95,
              children: [
                for (final f in items)
                  tile(
                    title: _t(f.title),
                    icon: f.icon,
                    color: f.color,
                    showNew: f.isNew && NewBadges.isNew(f.key),
                    onTap: () {
                      if (f.key == 'charts' && openCharts != null) {
                        NewBadges.markSeen(f.key);
                        openCharts!();
                      } else {
                        _openFeature(context, f);
                      }
                    },
                  ),
                for (final t in tools)
                  tile(
                    title: t.title,
                    icon: t.icon,
                    color: t.color,
                    onTap: t.onTap,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget todayHeader() => _sectionHead(_t('Today'));

// ─────────────────────────────────────────────────────────────────────────
// One-time "What's new" sheet
// ─────────────────────────────────────────────────────────────────────────
/// Shows the sheet once per [kWhatsNewRelease]. Returns true if it was shown.
Future<bool> showWhatsNewSheet(BuildContext context, {bool force = false}) async {
  if (!force) {
    final seen = await _storage.read(key: 'whats_new_sheet_seen');
    if (seen == kWhatsNewRelease) return false;
    await _storage.write(key: 'whats_new_sheet_seen', value: kWhatsNewRelease);
  }
  if (!context.mounted) return false;
  final items = _features.where((f) => f.isNew).take(4).toList();
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: const Color(0xFFD1D5DB), borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          Text(_t("What's new in TIDI Wealth"),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 14),
          for (final f in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InkWell(
                onTap: () {
                  Navigator.pop(sheet);
                  _openFeature(context, f);
                },
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                          color: f.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12)),
                      child: Icon(f.icon, color: f.color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_t(f.title),
                              style: const TextStyle(
                                  fontSize: 14.5, fontWeight: FontWeight.w700, color: _ink)),
                          Text(_t(f.blurb), style: const TextStyle(fontSize: 12, color: _muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                Navigator.pop(sheet);
                _openFeature(context, items.first);
              },
              child: Text(_isKn ? '${_t(items.first.title)} ಪ್ರಯತ್ನಿಸಿ' : 'Try ${items.first.title}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: () => Navigator.pop(sheet),
              child: Text(_t('Later'), style: TextStyle(color: _muted)),
            ),
          ),
        ],
      ),
    ),
  );
  return true;
}
