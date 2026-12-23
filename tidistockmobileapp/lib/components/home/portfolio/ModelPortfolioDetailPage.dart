import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/DataRepository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/models/portfolio_stock.dart';
import 'package:tidistockmobileapp/models/rebalance_entry.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/LivePriceService.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';
import 'package:tidistockmobileapp/models/portfolio_holding.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:tidistockmobileapp/models/broker_connection.dart';

import 'package:tidistockmobileapp/mixins/ScreenProtectionMixin.dart';

import 'BrokerSelectionPage.dart';
import 'RebalanceReviewPage.dart';
import 'canonical_rebalance_flow.dart';
import 'InvestInPlanSheet.dart';
import 'InvestmentModal.dart';
import 'PendingOrdersPage.dart';
import 'PortfolioHoldingsPage.dart';
import 'repair_resume_plan.dart';
import 'package:tidistockmobileapp/service/AppAnalytics.dart';

class ModelPortfolioDetailPage extends StatefulWidget {
  final ModelPortfolio portfolio;

  const ModelPortfolioDetailPage({super.key, required this.portfolio});

  @override
  State<ModelPortfolioDetailPage> createState() =>
      _ModelPortfolioDetailPageState();
}

class _ModelPortfolioDetailPageState extends State<ModelPortfolioDetailPage>
    with SingleTickerProviderStateMixin, ScreenProtectionMixin {
  late ModelPortfolio portfolio;
  bool _loadingStrategy = true;
  String? userEmail;

  late TabController _tabController;
  int _selectedTabIndex = 0;

  // Performance chart state
  List<Map<String, dynamic>> _performancePoints = [];
  Map<String, List<Map<String, dynamic>>> _indexData = {};
  bool _loadingPerformance = true;
  String _selectedIndex = 'Nifty 50';

  // Subscription state
  bool _isSubscribed = false;

  // Cached sorted stock composition (recomputed when portfolio changes)
  List<PortfolioStock> _sortedStocks = [];
  double _totalWeight = 0;
  double _maxPct = 1;

  // Subscribed user data
  List<PortfolioHolding> _holdings = [];
  bool _loadingHoldings = true;
  String? _selectedBroker;
  List<String> _availableBrokers = ['ALL'];
  double _totalInvested = 0;
  double _totalCurrent = 0;
  PortfolioRebalanceStatus? _rebalanceStatus;
  bool _disclaimerAccepted = false;
  bool _brokerLoading = false;

  // Repair trades (matching web master RebalanceCard.js repair flow)
  List<Map<String, dynamic>> _repairTrades = [];
  String? _bookVerificationMessage;

  static const Map<String, String> _indexSymbols = {
    'Nifty 50': '^NSEI',
    'Midcap': 'NIFTY_MID_SELECT.NS',
    'Nifty 500': '^CRSLDX',
  };

  @override
  void initState() {
    super.initState();
    portfolio = widget.portfolio;
    AppAnalytics.planViewed(
        product: 'model_portfolio', planId: portfolio.id, planName: portfolio.modelName);
    _updateSortedStocks();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      setState(() => _selectedTabIndex = _tabController.index);
    });
    _recordRecentVisit();
    _loadUserEmail();
    _loadDisclaimerStatus();
    _refreshDetails();
    _fetchPerformanceData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _updateSortedStocks() {
    _sortedStocks = List<PortfolioStock>.from(portfolio.stocks)
      ..sort((a, b) => b.weight.compareTo(a.weight));
    _totalWeight = _sortedStocks.fold(0.0, (sum, s) => sum + s.weight);
    _maxPct = _totalWeight > 0 && _sortedStocks.isNotEmpty
        ? (_sortedStocks.first.weight / _totalWeight * 100)
        : 1.0;
  }

  Future<void> _recordRecentVisit() async {
    try {
      const storage = FlutterSecureStorage();
      final raw = await storage.read(key: 'recently_visited_portfolios');
      List<dynamic> entries = [];
      if (raw != null && raw.isNotEmpty) {
        entries = json.decode(raw);
      }
      // Remove duplicate by modelName or id
      entries.removeWhere(
        (e) =>
            e is Map &&
            ((e['modelName']?.toString() ?? '') == portfolio.modelName ||
                (e['id']?.toString() ?? '') == (portfolio.id)),
      );
      // Insert current portfolio at front
      entries.insert(0, {
        'modelName': portfolio.modelName,
        'id': portfolio.id,
        'image': portfolio.image ?? '',
        'riskProfile': portfolio.riskProfile ?? '',
        'advisor': portfolio.advisor,
        'visitedAt': DateTime.now().toIso8601String(),
      });
      // Cap at 10
      if (entries.length > 10) entries = entries.sublist(0, 10);
      await storage.write(
        key: 'recently_visited_portfolios',
        value: json.encode(entries),
      );
    } catch (e) {
      debugPrint('[DetailPage] _recordRecentVisit error: $e');
    }
  }

  Future<void> _loadUserEmail() async {
    final email = await const FlutterSecureStorage().read(key: 'user_email');
    debugPrint('[DetailPage] loaded email: $email');
    if (mounted) setState(() => userEmail = email);
    await _checkSubscriptionStatus();
  }

  // Performance consent is asked on every visit (Pratik, 22 Dec): not saved.
  Future<void> _loadDisclaimerStatus() async {}

  Future<void> _acceptDisclaimer() async {
    if (mounted) setState(() => _disclaimerAccepted = true);
  }

  void _showPerformanceDisclaimer() {
    if (_disclaimerAccepted || _isSubscribed) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 24),
            SizedBox(width: 8),
            Text("Disclaimer", style: TextStyle(fontSize: 18)),
          ],
        ),
        content: const Text(
          "Past performance is not indicative of future results and should not be relied upon as the basis for making an investment decision.\n\n"
          "Investment in securities market is subject to market risks. "
          "Returns shown are historical and do not guarantee similar performance in the future. "
          "Please read all related documents carefully before investing.",
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("I Understand"),
          ),
        ],
      ),
    );
    _acceptDisclaimer();
  }

  Future<void> _checkSubscriptionStatus() async {
    debugPrint(
      '[DetailPage] _checkSubscriptionStatus called, email=$userEmail',
    );

    // Try tidi_Front_back API first (resolves master email internally)
    bool found = false;
    try {
      final response = await ApiService().getUserModelPortfolioSubscriptions();
      debugPrint(
        '[DetailPage] tidi subscriptionCheck statusCode=${response.statusCode}',
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = json.decode(response.body);
        final List<dynamic> strategies = body is List
            ? body
            : (body is Map
                  ? (body['subscriptions'] ??
                        body['subscribedPortfolios'] ??
                        body['data'] ??
                        body['strategies'] ??
                        [])
                  : []);
        debugPrint('[DetailPage] tidi strategies count=${strategies.length}');
        for (final s in strategies) {
          if (s is Map) {
            final id = s['_id']?.toString() ?? '';
            final modelName =
                (s['model_name']?.toString() ?? s['name']?.toString() ?? '')
                    .toLowerCase()
                    .trim();
            debugPrint(
              '[DetailPage] checking tidi strategy: id=$id, model_name=$modelName',
            );
            // Only match by ID if both are non-empty (avoids false positive on empty '')
            final idMatch =
                id.isNotEmpty &&
                (id == portfolio.strategyId ||
                    (portfolio.id.isNotEmpty && id == portfolio.id));
            if (idMatch ||
                modelName == portfolio.modelName.toLowerCase().trim()) {
              found = true;
              break;
            }
          }
        }
      }
    } catch (e) {
      debugPrint(
        '[DetailPage] tidi subscriptionCheck error (will fallback): $e',
      );
    }

    // Fallback: Try AlphaQuark API directly if tidi_Front_back fails
    if (!found && userEmail != null && userEmail!.isNotEmpty) {
      try {
        final response = await AqApiService.instance.getSubscribedStrategies(
          userEmail!,
        );
        debugPrint(
          '[DetailPage] AlphaQuark subscriptionCheck statusCode=${response.statusCode}',
        );
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final body = json.decode(response.body);
          final List<dynamic> strategies = body is List
              ? body
              : (body is Map
                    ? (body['subscribedPortfolios'] ??
                          body['data'] ??
                          body['strategies'] ??
                          [])
                    : []);
          for (final s in strategies) {
            if (s is Map) {
              final id = s['_id']?.toString() ?? '';
              final modelName = (s['model_name']?.toString() ?? '')
                  .toLowerCase()
                  .trim();
              final idMatch =
                  id.isNotEmpty &&
                  (id == portfolio.strategyId ||
                      (portfolio.id.isNotEmpty && id == portfolio.id));
              if (idMatch ||
                  modelName == portfolio.modelName.toLowerCase().trim()) {
                found = true;
                break;
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[DetailPage] AlphaQuark fallback error: $e');
      }
    }

    // Final fallback: check local subscriptions
    if (!found) {
      found = await _checkLocalSubscription();
    }

    debugPrint(
      '[DetailPage] subscriptionCheck: found=$found for ${portfolio.modelName}',
    );
    if (mounted) setState(() => _isSubscribed = found);
    if (found) _fetchSubscribedData();
  }

  Future<bool> _checkLocalSubscription() async {
    try {
      final raw = await const FlutterSecureStorage().read(
        key: 'local_subscribed_portfolios',
      );
      if (raw == null || raw.isEmpty) return false;
      final List<dynamic> entries = json.decode(raw);
      for (final e in entries) {
        if (e is! Map) continue;
        final sid = e['strategyId']?.toString() ?? '';
        final pid = e['planId']?.toString() ?? '';
        final name = (e['modelName']?.toString() ?? '').toLowerCase().trim();
        if (sid == portfolio.strategyId ||
            sid == portfolio.id ||
            pid == portfolio.id ||
            name == portfolio.modelName.toLowerCase().trim()) {
          debugPrint(
            '[DetailPage] found local subscription for ${portfolio.modelName}',
          );
          return true;
        }
      }
    } catch (e) {
      debugPrint('[DetailPage] _checkLocalSubscription error: $e');
    }
    return false;
  }

  Future<void> _fetchSubscribedData() async {
    await Future.wait([
      _fetchHoldings(),
      Future(() => _checkPendingRebalance()),
      _fetchRepairTrades(),
    ]);
  }

  /// Fetch repair trades for this portfolio (matching web's repair badge + retry flow).
  Future<void> _fetchRepairTrades() async {
    if (userEmail == null || userEmail!.isEmpty || portfolio.advisor.isEmpty)
      return;
    try {
      final userDetails = await AqApiService.instance.getUserDetails(
        userEmail!,
      );
      final userBroker = (userDetails?['user_broker'] ?? '').toString();
      if (userBroker.isEmpty) return;

      final resp = await AqApiService.instance.getRepairTrades(
        email: userEmail!,
        modelNames: [portfolio.modelName],
        advisor: portfolio.advisor,
        userBroker: userBroker,
      );
      if (resp.statusCode == 409 && mounted) {
        final data = jsonDecode(resp.body);
        if (data is Map && data['code'] == 'BOOK_VERIFICATION_REQUIRED') {
          setState(() {
            _repairTrades = [];
            _bookVerificationMessage =
                (data['message'] ??
                        'Portfolio ownership needs verification before trading.')
                    .toString();
          });
          return;
        }
      }
      if (resp.statusCode == 200 && mounted) {
        final data = jsonDecode(resp.body);
        final List<dynamic> items = data is List
            ? data
            : (data is Map && data['models'] is List
                  ? data['models']
                  : (data is Map && data['data'] is List ? data['data'] : []));
        _repairTrades = items
            .where((t) {
              final mId = t['modelId']?.toString();
              final modelName = (t['modelName'] ?? '')
                  .toString()
                  .trim()
                  .toLowerCase();
              return (mId == portfolio.id ||
                      mId == portfolio.strategyId ||
                      modelName == portfolio.modelName.trim().toLowerCase()) &&
                  t['failedTrades'] is List &&
                  (t['failedTrades'] as List).isNotEmpty;
            })
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) setState(() => _bookVerificationMessage = null);
      }
    } catch (e) {
      debugPrint('[DetailPage] _fetchRepairTrades error: $e');
    }
  }

  Future<void> _fetchHoldings() async {
    if (userEmail == null) {
      if (mounted) setState(() => _loadingHoldings = false);
      return;
    }
    try {
      final email = userEmail!;
      final modelName = portfolio.modelName;

      final brokersResp = await AqApiService.instance.getAvailableBrokers(
        email: email,
        modelName: modelName,
      );
      if (brokersResp.statusCode == 200) {
        final bData = await DataRepository.parseJsonMap(brokersResp.body);
        final brokerList = bData['data']?['brokers'] ?? [];
        if (brokerList is List && brokerList.isNotEmpty) {
          _availableBrokers = [
            'ALL',
            ...brokerList.map((b) => b['broker'].toString()),
          ];
        }
      }

      final response = await AqApiService.instance.getSubscriptionRawAmount(
        email: email,
        modelName: modelName,
        userBroker: _selectedBroker == 'ALL' ? null : _selectedBroker,
      );
      debugPrint(
        '[DetailPage] _fetchHoldings $modelName raw response (${response.statusCode}): ${response.body.length > 500 ? response.body.substring(0, 500) : response.body}',
      );

      if (response.statusCode == 200 && mounted) {
        final data = await DataRepository.parseJsonMap(response.body);
        final subData = data['data'];
        if (subData != null) {
          _parseHoldings(subData);
          // Always fetch live LTP for P&L — order_results only has entry price
          if (_holdings.isNotEmpty) {
            await _fetchLiveLtpBatch();
          }
        }
      }
      if (mounted) setState(() => _loadingHoldings = false);
    } catch (e) {
      debugPrint('[DetailPage] _fetchHoldings error: $e');
      if (mounted) setState(() => _loadingHoldings = false);
    }
  }

  void _parseHoldings(Map<String, dynamic> subData) {
    final userNetPf =
        subData['user_net_pf_model'] ?? subData['userNetPfModel'] ?? [];
    final List<PortfolioHolding> parsed = [];

    debugPrint(
      '[DetailPage] _parseHoldings subData.keys=${subData.keys.toList()}, userNetPf.type=${userNetPf.runtimeType}, userNetPf.length=${userNetPf is List ? userNetPf.length : 'N/A'}',
    );

    if (userNetPf is List && userNetPf.isNotEmpty) {
      final latest = userNetPf.last;
      List<dynamic> stockList = [];
      if (latest is List) {
        stockList = latest;
      } else if (latest is Map) {
        stockList =
            latest['order_results'] ??
            latest['stocks'] ??
            latest['holdings'] ??
            [];
      }
      for (final stock in stockList) {
        if (stock is Map<String, dynamic>) {
          parsed.add(PortfolioHolding.fromJson(stock));
        }
      }
    }

    // Parse totals from subscription_amount_raw
    double invested = 0;
    double current = 0;
    final rawAmounts =
        subData['subscription_amount_raw'] ??
        subData['subscriptionAmountRaw'] ??
        [];
    debugPrint(
      '[DetailPage] _parseHoldings rawAmounts.type=${rawAmounts.runtimeType}, rawAmounts.length=${rawAmounts is List ? rawAmounts.length : 'N/A'}',
    );

    if (rawAmounts is List && rawAmounts.isNotEmpty) {
      final latest = rawAmounts.last;
      if (latest is Map) {
        invested = (latest['totalInvestment'] ?? latest['invested'] ?? 0)
            .toDouble();
        current = (latest['currentValue'] ?? latest['current'] ?? invested)
            .toDouble();
      }
    }

    // Fallback: try top-level fields in subData
    if (invested == 0 && subData.containsKey('totalInvestment')) {
      invested = (subData['totalInvestment'] ?? 0).toDouble();
      current = (subData['currentValue'] ?? subData['current'] ?? invested)
          .toDouble();
    }

    // Fallback: compute from holdings if raw amounts unavailable
    if (invested == 0 && parsed.isNotEmpty) {
      for (final h in parsed) {
        invested += h.investedValue;
        current += h.currentValue;
      }
    }

    debugPrint(
      '[DetailPage] _parseHoldings final: invested=$invested, current=$current, holdings=${parsed.length}',
    );

    setState(() {
      _holdings = parsed;
      _totalInvested = invested;
      _totalCurrent = current;
    });
  }

  /// Fetch live LTP for all holdings in one batch via fetchMarketDataLtp.
  Future<void> _fetchLiveLtpBatch() async {
    if (_holdings.isEmpty) return;
    try {
      final orders = _holdings
          .where((h) => h.symbol.isNotEmpty && !h.symbol.contains('CASH'))
          .map((h) => {'symbol': h.symbol, 'exchange': h.exchange ?? 'NSE'})
          .toList();
      if (orders.isEmpty) return;

      final ltpMap = await AqApiService.instance.fetchMarketDataLtp(orders);
      debugPrint('[DetailPage] LTP batch: ${ltpMap.length} prices');
      if (ltpMap.isEmpty || !mounted) return;

      double invested = 0, current = 0;
      for (int i = 0; i < _holdings.length; i++) {
        final h = _holdings[i];
        final ltp = ltpMap[h.symbol];
        if (ltp != null && ltp > 0) {
          final pnl = (ltp - h.avgPrice) * h.quantity;
          final pnlPct = h.avgPrice > 0
              ? ((ltp - h.avgPrice) / h.avgPrice) * 100
              : 0.0;
          _holdings[i] = PortfolioHolding(
            symbol: h.symbol,
            quantity: h.quantity,
            avgPrice: h.avgPrice,
            ltp: ltp,
            pnl: pnl,
            pnlPercent: pnlPct,
            allocationPercent: h.allocationPercent,
            exchange: h.exchange,
          );
        }
        invested += _holdings[i].investedValue;
        current += _holdings[i].currentValue;
      }
      if (mounted) {
        setState(() {
          _totalInvested = invested;
          _totalCurrent = current;
        });
      }
    } catch (e) {
      debugPrint('[DetailPage] _fetchLiveLtpBatch error: $e');
    }
  }

  Future<void> _fetchLivePricesForHoldings() async {
    final symbols = _holdings
        .map((h) => h.symbol)
        .where((s) => s.isNotEmpty)
        .toList();
    final ltps = await LivePriceService.instance.fetchLtps(symbols);
    if (ltps.isEmpty || !mounted) return;

    double invested = 0, current = 0;
    for (int i = 0; i < _holdings.length; i++) {
      final h = _holdings[i];
      final ltp = ltps[h.symbol] ?? ltps[h.symbol.replaceAll('-EQ', '')];
      if (ltp != null && ltp > 0) {
        final pnl = (ltp - h.avgPrice) * h.quantity;
        final pnlPct = h.avgPrice > 0
            ? ((ltp - h.avgPrice) / h.avgPrice) * 100
            : 0.0;
        _holdings[i] = PortfolioHolding(
          symbol: h.symbol,
          quantity: h.quantity,
          avgPrice: h.avgPrice,
          ltp: ltp,
          pnl: pnl,
          pnlPercent: pnlPct,
          allocationPercent: h.allocationPercent,
          exchange: h.exchange,
        );
      }
      invested += _holdings[i].investedValue;
      current += _holdings[i].currentValue;
    }
    if (mounted) {
      setState(() {
        _totalInvested = invested;
        _totalCurrent = current;
      });
    }
  }

  void _checkPendingRebalance() async {
    if (userEmail == null) return;

    try {
      // Invalidate subscription cache so we get fresh execution status
      CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
      // Fetch connected broker for broker-match check (mirrors rgx_app)
      final connectedBroker =
          await RebalanceStatusService.fetchConnectedBrokerName(userEmail!);
      final statuses = await RebalanceStatusService.fetchAllRebalanceStatuses(
        userEmail!,
        connectedBroker: connectedBroker,
      );
      // Try exact match first, then case-insensitive
      PortfolioRebalanceStatus? status = statuses[portfolio.modelName];
      if (status == null) {
        final key = statuses.keys.firstWhere(
          (k) =>
              k.toLowerCase().trim() ==
              portfolio.modelName.toLowerCase().trim(),
          orElse: () => '',
        );
        if (key.isNotEmpty) status = statuses[key];
      }
      if (mounted) setState(() => _rebalanceStatus = status);
    } catch (e) {
      debugPrint('[DetailPage] _checkPendingRebalance error: $e');
    }
  }

  Future<void> _refreshDetails() async {
    // Invalidate cached subscription data so pull-to-refresh forces a real fetch
    if (userEmail != null) {
      CacheService.instance.invalidateByPrefix(
        'aq/subscription-raw:$userEmail:${portfolio.modelName}',
      );
    }

    try {
      await AqApiService.instance.getCachedStrategyDetails(
        modelName: portfolio.modelName,
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          final raw = data is Map
              ? data
              : (data is List && data.isNotEmpty ? data[0] : null);
          if (raw != null && raw is Map) {
            try {
              final strategyData = ModelPortfolio.fromJson(
                Map<String, dynamic>.from(raw),
              );
              setState(() {
                portfolio = portfolio.mergeStrategyData(strategyData);
                _updateSortedStocks();
                _loadingStrategy = false;
              });
            } catch (e) {
              debugPrint('[DetailPage] ModelPortfolio.fromJson failed: $e');
              if (mounted) setState(() => _loadingStrategy = false);
            }
          } else {
            debugPrint(
              '[DetailPage] _refreshDetails: unexpected data shape: ${data.runtimeType}',
            );
            if (mounted) setState(() => _loadingStrategy = false);
          }
        },
      );
    } catch (e) {
      debugPrint('[DetailPage] _refreshDetails error: $e');
      if (mounted) setState(() => _loadingStrategy = false);
    }

    // Re-fetch subscribed data after strategy refresh
    if (_isSubscribed && userEmail != null) {
      _fetchSubscribedData();
    }
  }

  Future<void> _fetchPerformanceData() async {
    try {
      debugPrint(
        '[DetailPage] _fetchPerformanceData: advisor=${portfolio.advisor}, modelName=${portfolio.modelName}',
      );
      final response = await AqApiService.instance.getPortfolioPerformance(
        advisor: portfolio.advisor,
        modelName: portfolio.modelName,
      );
      debugPrint(
        '[DetailPage] _fetchPerformanceData status=${response.statusCode}, bodyLen=${response.body.length}',
      );
      if (response.statusCode == 200) {
        final body = await DataRepository.parseJsonMap(response.body);
        final data = body['data'];
        debugPrint(
          '[DetailPage] _fetchPerformanceData data is List=${data is List}, isEmpty=${data is List ? data.isEmpty : 'N/A'}',
        );
        if (data is List && data.isNotEmpty) {
          if (mounted) {
            setState(() {
              _performancePoints = List<Map<String, dynamic>>.from(data);
              _loadingPerformance = false;
            });
          }
          _fetchIndexData();
          return;
        }
      }
    } catch (e) {
      debugPrint('[DetailPage] _fetchPerformanceData error: $e');
    }
    if (mounted) setState(() => _loadingPerformance = false);
  }

  Future<void> _fetchIndexData() async {
    if (_performancePoints.isEmpty) return;
    // Extract just the date part (YYYY-MM-DD) — strip T10:00:00 etc.
    final rawStart = _performancePoints.first['date']?.toString() ?? '';
    final rawEnd = _performancePoints.last['date']?.toString() ?? '';
    var startDate = rawStart.contains('T') ? rawStart.split('T')[0] : rawStart;
    final endDate = rawEnd.contains('T') ? rawEnd.split('T')[0] : rawEnd;
    if (startDate.isEmpty || endDate.isEmpty) return;

    // Ensure at least 30 days range so the index line has enough points
    try {
      final start = DateTime.parse(startDate);
      final end = DateTime.parse(endDate);
      if (end.difference(start).inDays < 30) {
        startDate = end
            .subtract(const Duration(days: 30))
            .toIso8601String()
            .split('T')[0];
      }
    } catch (_) {}

    debugPrint(
      '[DetailPage] _fetchIndexData: startDate=$startDate, endDate=$endDate',
    );

    // Build a set of portfolio dates for filtering index data
    final portfolioDates = <String>{};
    for (final p in _performancePoints) {
      final raw = p['date']?.toString() ?? '';
      final dateOnly = raw.contains('T') ? raw.split('T')[0] : raw;
      if (dateOnly.isNotEmpty) portfolioDates.add(dateOnly);
    }
    debugPrint(
      '[DetailPage] portfolioDates (${portfolioDates.length}): ${portfolioDates.take(5)}...',
    );

    final results = <String, List<Map<String, dynamic>>>{};
    await Future.wait(
      _indexSymbols.entries.map((entry) async {
        try {
          final response = await AqApiService.instance.getIndexData(
            symbol: entry.value,
            startDate: startDate,
            endDate: endDate,
          );
          debugPrint(
            '[DetailPage] _fetchIndexData ${entry.key} status=${response.statusCode}',
          );
          if (response.statusCode == 200) {
            final body = await DataRepository.parseJsonMap(response.body);
            final data = body['data'] ?? body;
            if (data is List && data.isNotEmpty) {
              // Normalize keys and dates. CCXT returns dates in various formats:
              // ISO: "2026-02-18T00:00:00", RFC2822: "Mon, 18 Feb 2026 00:00:00 GMT",
              // or epoch milliseconds. Normalize all to YYYY-MM-DD.
              final normalized = data
                  .map((d) {
                    final rawDate = (d['Date'] ?? d['date'] ?? '').toString();
                    String dateOnly;
                    if (rawDate.contains('T')) {
                      dateOnly = rawDate.split('T')[0];
                    } else {
                      // Try parsing RFC2822 or other formats
                      try {
                        final parsed = DateTime.parse(rawDate);
                        dateOnly = parsed.toIso8601String().split('T')[0];
                      } catch (_) {
                        try {
                          // RFC 2822: "Mon, 18 Feb 2026 00:00:00 GMT"
                          final parsed = HttpDate.parse(rawDate);
                          dateOnly = parsed.toIso8601String().split('T')[0];
                        } catch (_) {
                          dateOnly = rawDate;
                        }
                      }
                    }
                    return <String, dynamic>{
                      'date': dateOnly,
                      'close': (d['Close'] ?? d['close'] ?? 0).toDouble(),
                      'value': (d['Close'] ?? d['close'] ?? 0).toDouble(),
                    };
                  })
                  .where((d) => portfolioDates.contains(d['date']))
                  .toList();
              // If exact date filtering removed too many points, trim index data
              // to start from the portfolio's first date (not before)
              if (normalized.length < 2) {
                final allParsed = data.map((d) {
                  final rawDate = (d['Date'] ?? d['date'] ?? '').toString();
                  String dateOnly;
                  if (rawDate.contains('T')) {
                    dateOnly = rawDate.split('T')[0];
                  } else {
                    try {
                      dateOnly = DateTime.parse(
                        rawDate,
                      ).toIso8601String().split('T')[0];
                    } catch (_) {
                      try {
                        dateOnly = HttpDate.parse(
                          rawDate,
                        ).toIso8601String().split('T')[0];
                      } catch (_) {
                        dateOnly = rawDate;
                      }
                    }
                  }
                  return <String, dynamic>{
                    'date': dateOnly,
                    'close': (d['Close'] ?? d['close'] ?? 0).toDouble(),
                    'value': (d['Close'] ?? d['close'] ?? 0).toDouble(),
                  };
                }).toList();
                // Trim to start from portfolio's first date
                final trimmed = allParsed.where((d) {
                  return d['date'].toString().compareTo(startDate) >= 0;
                }).toList();
                if (trimmed.length >= 2) {
                  results[entry.key] = trimmed;
                } else if (allParsed.length >= 2) {
                  results[entry.key] = allParsed;
                }
                debugPrint(
                  '[DetailPage] _fetchIndexData ${entry.key}: filtered=${normalized.length}, trimmed=${trimmed.length}',
                );
              } else {
                results[entry.key] = normalized;
                debugPrint(
                  '[DetailPage] _fetchIndexData ${entry.key}: ${normalized.length} points',
                );
              }
            }
          }
        } catch (e) {
          debugPrint('[DetailPage] _fetchIndexData ${entry.key} error: $e');
        }
      }),
    );
    if (mounted && results.isNotEmpty) {
      setState(() {
        _indexData.addAll(results);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: null,
      child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshDetails,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                children: _isSubscribed && userEmail != null
                    ? _subscribedViewChildren()
                    : _unsubscribedViewChildren(),
              ),
            ),
          ),
          _bottomCta(),
        ],
      ),
    );
  }

  List<Widget> _unsubscribedViewChildren() {
    return [
      // One summary card: name, risk, manager, what it is, key facts.
      _summaryCard(),
      const SizedBox(height: 12),
      // Holdings stay hidden until subscribed; one quiet row, not a second CTA.
      _holdingsLockedRow(),
      const SizedBox(height: 16),
      _tabBar(),
      const SizedBox(height: 12),
      _tabContent(),
    ];
  }

  List<Widget> _subscribedViewChildren() {
    return [
      _subscribedHeader(),
      const SizedBox(height: 16),
      _subscribedStatsGrid(),
      const SizedBox(height: 16),
      _rebalanceInfoSection(),
      if (_rebalanceStatus != null &&
          _rebalanceStatus!.cardState != RebalanceCardState.executed)
        _rebalanceBanner(),
      _tabBar(),
      const SizedBox(height: 12),
      _tabContent(),
    ];
  }

  Color _riskColor(String? risk) {
    switch (risk?.toLowerCase()) {
      case 'aggressive':
        return Colors.red.shade400;
      case 'moderate':
        return Colors.orange.shade400;
      default:
        return Colors.green.shade400;
    }
  }

  // ---------------------------------------------------------------------------
  // Subscribed Header
  // ---------------------------------------------------------------------------

  Widget _subscribedHeader() {
    final riskColor = _riskColor(portfolio.riskProfile);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [riskColor.withOpacity(0.08), riskColor.withOpacity(0.03)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (portfolio.image != null && portfolio.image!.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    portfolio.image!,
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                    cacheHeight: 120,
                    errorBuilder: (_, __, ___) => _placeholderIcon(),
                  ),
                )
              else
                _placeholderIcon(),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      portfolio.modelName,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            "Subscribed",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.green.shade700,
                            ),
                          ),
                        ),
                        if (portfolio.riskProfile != null &&
                            portfolio.riskProfile!.trim().isNotEmpty)
                          _riskBadge(portfolio.riskProfile!),
                      ],
                    ),
                    if (portfolio.advisor.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          "by ${portfolio.advisor}",
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_portfolioChartTargets().isNotEmpty) ...[
                IconButton(
                  tooltip: 'Stock Charts & Fundamentals',
                  onPressed: () {
                    StockChartSheet.open(
                      context,
                      stocks: _portfolioChartTargets(),
                      title: portfolio.modelName,
                    );
                  },
                  icon: const Icon(Icons.candlestick_chart_rounded),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFEFF6FF),
                    foregroundColor: const Color(0xFF1D4ED8),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              IconButton(
                onPressed: _sharePortfolio,
                icon: const Icon(Icons.share_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.grey.shade100,
                  foregroundColor: Colors.grey.shade700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      (_rebalanceStatus?.cardState ==
                              RebalanceCardState.executed ||
                          _rebalanceStatus == null)
                      ? null
                      : () async {
                          final broker = await _ensureBrokerConnected();
                          if (broker == null || !mounted) return;
                          final prefFlag =
                              await _showRebalancePreferenceSheet();
                          if (prefFlag == null || !mounted) return;
                          // Validate broker token via fetchFunds (matching prod Step 2)
                          if (broker.broker != 'DummyBroker') {
                            try {
                              final fundsResp = await AqApiService.instance
                                  .fetchFunds(
                                    broker: broker.broker,
                                    email: userEmail!,
                                    jwtToken: broker.jwtToken,
                                    apiKey: broker.apiKey,
                                    clientCode: broker.clientCode,
                                    secretKey: broker.secretKey,
                                    sid: broker.sid,
                                    serverId: broker.serverId,
                                  );
                              if (fundsResp.statusCode == 200) {
                                final fd = jsonDecode(fundsResp.body);
                                if (fd['status'] == 1 || fd['status'] == 2) {
                                  if (mounted)
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${broker.broker} session expired. Please reconnect.',
                                        ),
                                        backgroundColor: Colors.red.shade700,
                                      ),
                                    );
                                  return;
                                }
                              }
                            } catch (_) {}
                          }
                          if (!mounted) return;
                          await CanonicalRebalanceFlow.open(
                            context: context,
                            portfolio: portfolio,
                            email: userEmail!,
                            rebalanceFlag: prefFlag,
                            brokerConnection: broker,
                          );
                          _checkPendingRebalance();
                        },
                  icon: Icon(
                    (_rebalanceStatus?.cardState ==
                                RebalanceCardState.executed ||
                            _rebalanceStatus == null)
                        ? Icons.check_circle_outline
                        : Icons.sync_rounded,
                    size: 18,
                  ),
                  label: Text(
                    (_rebalanceStatus?.cardState ==
                                RebalanceCardState.executed ||
                            _rebalanceStatus == null)
                        ? "Already Aligned"
                        : "View & Rebalance",
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor:
                        (_rebalanceStatus?.cardState ==
                                RebalanceCardState.executed ||
                            _rebalanceStatus == null)
                        ? Colors.grey.shade400
                        : const Color(0xFF1565C0),
                    side: BorderSide(
                      color:
                          (_rebalanceStatus?.cardState ==
                                  RebalanceCardState.executed ||
                              _rebalanceStatus == null)
                          ? Colors.grey.shade300
                          : const Color(0xFF1565C0),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PortfolioHoldingsPage(
                          portfolio: portfolio,
                          email: userEmail!,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                  ),
                  label: const Text("View Holdings"),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2E7D32),
                    side: const BorderSide(color: Color(0xFF2E7D32)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          if (_bookVerificationMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                border: Border.all(color: Colors.amber.shade700),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: Colors.amber.shade900,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _bookVerificationMessage!,
                      style: TextStyle(
                        color: Colors.amber.shade900,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          // Repair button (matching web master's repair flow for CA-pending failed trades)
          if (_repairTrades.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final broker = await _ensureBrokerConnected();
                  if (broker == null || !mounted) return;
                  RepairResumeResolution resolution;
                  try {
                    resolution = await fetchRepairResumePlan(
                      portfolio: portfolio,
                      email: userEmail!,
                      broker: broker.broker,
                    );
                  } catch (error) {
                    debugPrint('[DetailPage] repair refresh failed: $error');
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not verify remaining broker orders. No new basket was opened.',
                        ),
                      ),
                    );
                    return;
                  }
                  if (!mounted) return;
                  final repair = resolution.plan;
                  if (repair == null) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(resolution.message)));
                    await _fetchRepairTrades();
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RebalanceReviewPage(
                        portfolio: portfolio,
                        email: userEmail!,
                        brokerConnection: broker,
                        repairMode: true,
                        repairTrades: repair.trades,
                        repairUniqueId: repair.uniqueId,
                        repairPlanId: repair.planId,
                        repairPlanVersion: repair.planVersion,
                      ),
                    ),
                  ).then((_) {
                    _checkPendingRebalance();
                    _fetchRepairTrades();
                  });
                },
                icon: const Icon(Icons.build_rounded, size: 16),
                label: Text(
                  "Repair ${_repairTrades.fold<int>(0, (sum, rt) => sum + ((rt['failedTrades'] as List?)?.length ?? 0))} Failed Trades",
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade700,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  elevation: 0,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          // "Modify Investment" button — matching prod StrategyDetailsWithPortfolioData.js
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: 44,
            ),
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => InvestmentModal(
                      portfolio: portfolio,
                      email: userEmail!,
                      brokerName: _rebalanceStatus?.broker,
                    ),
                  ),
                ).then((_) => _refreshDetails());
              },
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text(
                "Modify Investment Amount",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.blue.shade700,
                side: BorderSide(color: Colors.blue.shade300, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 16,
                ),
                alignment: Alignment.center,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Subscribed Stats Grid
  // ---------------------------------------------------------------------------

  Widget _subscribedStatsGrid() {
    // Show informational message when no financial data is available yet
    if (!_loadingHoldings &&
        _totalInvested == 0 &&
        _totalCurrent == 0 &&
        _holdings.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.orange.shade700, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                "Investment data is being processed. This may take a few minutes after your first trade.",
                style: TextStyle(fontSize: 13, color: Colors.orange.shade800),
              ),
            ),
          ],
        ),
      );
    }

    final rawReturns = _totalInvested > 0
        ? ((_totalCurrent - _totalInvested) / _totalInvested * 100)
        : 0.0;
    final returns = rawReturns.isFinite ? rawReturns : 0.0;
    final isPositive = returns >= 0;
    final fmt = NumberFormat('#,##,###');

    return SizedBox(
      height: 110,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _statCard(
            "Invested",
            "\u20B9${fmt.format(_safeRound(_totalInvested))}",
            Icons.account_balance_wallet,
            Colors.blue,
          ),
          const SizedBox(width: 10),
          _statCard(
            "Current",
            "\u20B9${fmt.format(_safeRound(_totalCurrent))}",
            Icons.trending_up,
            Colors.teal,
          ),
          const SizedBox(width: 10),
          _statCard(
            "P&L",
            "${isPositive ? '+' : ''}${returns.toStringAsFixed(1)}%",
            Icons.show_chart,
            isPositive ? Colors.green : Colors.red,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Rebalance Banner (for subscribed view)
  // ---------------------------------------------------------------------------

  Widget _rebalanceBanner() {
    final state = _rebalanceStatus!.cardState;

    Color bgColor;
    Color borderColor;
    Color textColor;
    Color subtitleColor;
    IconData icon;
    String title;
    String subtitle;
    bool showArrow = true;

    switch (state) {
      case RebalanceCardState.pending:
        bgColor = Colors.orange.shade50;
        borderColor = Colors.orange.shade200;
        textColor = Colors.orange.shade800;
        subtitleColor = Colors.orange.shade600;
        icon = Icons.sync;
        title = "Rebalance Available";
        subtitle = "Review and execute the latest changes.";
        break;
      case RebalanceCardState.executed:
        bgColor = Colors.grey.shade100;
        borderColor = Colors.grey.shade300;
        textColor = Colors.grey.shade600;
        subtitleColor = Colors.grey.shade500;
        icon = Icons.check_circle_outline;
        title = "No action due";
        subtitle = "Rebalance executed";
        showArrow = false;
        break;
      case RebalanceCardState.partiallyExecuted:
        bgColor = Colors.orange.shade50;
        borderColor = Colors.orange.shade200;
        textColor = Colors.orange.shade800;
        subtitleColor = Colors.orange.shade600;
        icon = Icons.warning_rounded;
        title = _rebalanceStatus!.noOrdersWerePlaced
            ? "Orders Not Placed"
            : "Partially Executed";
        subtitle = _rebalanceStatus!.noOrdersWerePlaced
            ? "Broker verification found no completed orders. Review the safe retry basket."
            : (_rebalanceStatus!.message ??
                  "Broker-verified remaining orders are ready for Repair.");
        break;
      case RebalanceCardState.pendingVerification:
        bgColor = Colors.amber.shade50;
        borderColor = Colors.amber.shade200;
        textColor = Colors.amber.shade900;
        subtitleColor = Colors.amber.shade700;
        icon = Icons.hourglass_top;
        title = "Verifying Order Status...";
        subtitle =
            _rebalanceStatus!.message ??
            "Broker confirmation is still being checked. Do not resubmit.";
        break;
      case RebalanceCardState.failed:
        bgColor = Colors.red.shade50;
        borderColor = Colors.red.shade200;
        textColor = Colors.red.shade800;
        subtitleColor = Colors.red.shade600;
        icon = Icons.error_outline;
        title = _rebalanceStatus!.requiresFreshRebalance
            ? "Review Allocation"
            : "Action Required";
        subtitle = _rebalanceStatus!.requiresFreshRebalance
            ? "Holdings changed. Review a fresh broker-verified rebalance."
            : (_rebalanceStatus!.message ?? "Execution needs review.");
        break;
    }

    return GestureDetector(
      onTap: () async {
        if (state == RebalanceCardState.executed) return;
        if (state == RebalanceCardState.pendingVerification) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PendingOrdersPage(
                portfolio: portfolio,
                email: userEmail!,
                broker: _rebalanceStatus!.broker,
                advisor: _rebalanceStatus!.advisor,
              ),
            ),
          ).then((_) => _checkPendingRebalance());
        } else {
          final broker = await _ensureBrokerConnected();
          if (broker == null || !mounted) return;
          final prefFlag = await _showRebalancePreferenceSheet();
          if (prefFlag == null || !mounted) return;
          await CanonicalRebalanceFlow.open(
            context: context,
            portfolio: portfolio,
            email: userEmail!,
            rebalanceFlag: prefFlag,
            brokerConnection: broker,
          );
          _checkPendingRebalance();
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, color: textColor, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: subtitleColor),
                  ),
                ],
              ),
            ),
            if (showArrow)
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14,
                color: textColor.withOpacity(0.6),
              ),
          ],
        ),
      ),
    );
  }

  Widget _performanceGate(Widget content) {
    if (_isSubscribed || _disclaimerAccepted) return content;
    return Stack(
      children: [
        // Hidden content: blurred and not tappable.
        // Faded, not blurred: a GPU blur here crashed the Android 36 emulator
        // (Vulkan) once Razorpay opened on top, and is heavy on cheap phones.
        IgnorePointer(
          child: ExcludeSemantics(
            child: Opacity(opacity: 0.07, child: content),
          ),
        ),
        Positioned.fill(
          child: Align(
            alignment: const Alignment(0, -0.6),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 18,
                      offset: const Offset(0, 6)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: Color(0xFFEFF6FF),
                    child: Icon(Icons.insights_rounded, color: Color(0xFF2563EB)),
                  ),
                  const SizedBox(height: 10),
                  const Text('See past performance',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                  const SizedBox(height: 8),
                  const Text(
                    'Past performance is not a guarantee of future returns. '
                    'Returns shown are historical; investments in the securities '
                    'market are subject to market risks.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _acceptDisclaimer,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('I understand, show performance',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  TextButton(
                    onPressed: _showDisclaimerText,
                    child: const Text('Read the full disclaimer',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Full SEBI disclaimer on request (no automatic popup on open).
  void _showDisclaimerText() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Disclaimer", style: TextStyle(fontSize: 18)),
        content: const Text(
          "Past performance is not indicative of future results and should not be relied upon as the basis for making an investment decision.\n\n"
          "Investment in securities market is subject to market risks. "
          "Returns shown are historical and do not guarantee similar performance in the future. "
          "Please read all related documents carefully before investing.",
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Close")),
        ],
      ),
    );
  }

  Widget _summaryCard() {
    final facts = <(String, String)>[
      ("Min. investment", "₹${NumberFormat('#,##,###').format(portfolio.minInvestment)}"),
      if (portfolio.frequency != null &&
          portfolio.frequency!.isNotEmpty &&
          portfolio.frequency != "—")
        ("Rebalance", portfolio.frequency!),
      if (portfolio.pricingDisplayText.isNotEmpty) ("Fee", portfolio.pricingDisplayText),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(portfolio.modelName,
                        style: const TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (portfolio.riskProfile != null &&
                            portfolio.riskProfile!.trim().isNotEmpty)
                          _riskBadge(portfolio.riskProfile!),
                        // The research analyst who manages TIDI's portfolios.
                        const Text("Manoj Kumar A · SEBI-registered Research Analyst",
                            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Share',
                onPressed: _sharePortfolio,
                icon: const Icon(Icons.share_rounded, size: 20),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  foregroundColor: const Color(0xFF334155),
                ),
              ),
            ],
          ),
          if (portfolio.overView != null && portfolio.overView!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(portfolio.overView!.trim(),
                style: const TextStyle(fontSize: 14, height: 1.45, color: Color(0xFF334155))),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                for (int i = 0; i < facts.length; i++) ...[
                  if (i > 0) Container(width: 1, height: 32, color: const Color(0xFFE2E8F0)),
                  Expanded(
                    child: Column(
                      children: [
                        Text(facts[i].$1,
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                        const SizedBox(height: 4),
                        Text(facts[i].$2,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A))),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _holdingsLockedRow() {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _showPlanSelectionSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, size: 20, color: Color(0xFF2563EB)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                portfolio.stocks.isNotEmpty
                    ? "Holdings of ${portfolio.stocks.length} stocks and their weights unlock when you subscribe"
                    : "Stocks and their weights unlock when you subscribe",
                style: const TextStyle(fontSize: 13, color: Color(0xFF1E3A8A)),
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF2563EB)),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final riskColor = _riskColor(portfolio.riskProfile);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [riskColor.withOpacity(0.08), riskColor.withOpacity(0.03)],
        ),
      ),
      child: Row(
        children: [
          if (portfolio.image != null && portfolio.image!.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.network(
                portfolio.image!,
                width: 60,
                height: 60,
                fit: BoxFit.cover,
                cacheWidth: 120,
                cacheHeight: 120,
                errorBuilder: (_, __, ___) => _placeholderIcon(),
              ),
            )
          else
            _placeholderIcon(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  portfolio.modelName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (portfolio.riskProfile != null &&
                        portfolio.riskProfile!.trim().isNotEmpty)
                      _riskBadge(portfolio.riskProfile!),
                    if (portfolio.stocks.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "${portfolio.stocks.length} stocks",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),
                  ],
                ),
                if (portfolio.advisor.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      "by ${portfolio.advisor}",
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: _sharePortfolio,
            icon: const Icon(Icons.share_rounded),
            style: IconButton.styleFrom(
              backgroundColor: Colors.grey.shade100,
              foregroundColor: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }

  List<StockChartTarget> _portfolioChartTargets() {
    return chartableStocks([
      for (final h in _holdings)
        StockChartTarget(
          symbol: h.symbol,
          exchange: h.exchange ?? 'NSE',
          lastPrice: h.ltp ?? h.avgPrice,
        ),
      for (final s in _sortedStocks)
        StockChartTarget(
          symbol: s.symbol,
          exchange: s.exchange ?? 'NSE',
          lastPrice: s.price,
        ),
    ]);
  }

  void _sharePortfolio() {
    // TIDI Wealth's own plan page; same slug rule as tidistock-web (api.js slugify).
    final slug = portfolio.modelName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final url = 'https://tidiwealth.in/portfolios?selected=$slug';
    Share.share('Check out the ${portfolio.modelName} model portfolio on TIDI Wealth:\n$url');
  }

  Widget _placeholderIcon() {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        color: const Color(0xFFE8EAF6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Icon(
        Icons.account_balance,
        size: 28,
        color: Color(0xFF3F51B5),
      ),
    );
  }

  Widget _riskBadge(String risk) {
    if (risk.trim().isEmpty) return const SizedBox.shrink();
    final color = _riskColor(risk);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        risk,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _overviewSection() {
    return _section(
      "Overview",
      Text(
        portfolio.overView!,
        style: TextStyle(
          fontSize: 14,
          color: Colors.grey.shade700,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _statsGrid({bool showStockCount = true}) {
    final cards = <Widget>[
      _statCard(
        "Min Investment",
        "\u20B9${NumberFormat('#,##,###').format(portfolio.minInvestment)}",
        Icons.currency_rupee,
        Colors.blue,
      ),
    ];
    if (portfolio.frequency != null &&
        portfolio.frequency!.isNotEmpty &&
        portfolio.frequency != "—") {
      cards.add(
        _statCard(
          "Frequency",
          portfolio.frequency!,
          Icons.calendar_today_rounded,
          Colors.purple,
        ),
      );
    }
    // Only show stock count for subscribed users
    if (showStockCount && portfolio.stocks.isNotEmpty) {
      cards.add(
        _statCard(
          "Stocks",
          "${portfolio.stocks.length}",
          Icons.pie_chart_rounded,
          Colors.teal,
        ),
      );
    }
    if (portfolio.pricingDisplayText.isNotEmpty) {
      cards.add(
        _statCard(
          "Subscription Fee",
          portfolio.pricingDisplayText,
          Icons.card_membership,
          Colors.green,
        ),
      );
    }

    final children = <Widget>[];
    for (int i = 0; i < cards.length; i++) {
      if (i > 0) children.add(const SizedBox(width: 12));
      children.add(Expanded(child: cards[i]));
    }
    return Row(children: children);
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // Reusable paywall card for gating premium content
  Widget _paywallCard(String title, {String? description}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1565C0).withOpacity(0.2)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.lock_outline_rounded,
            size: 36,
            color: Color(0xFF1565C0),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1565C0),
            ),
            textAlign: TextAlign.center,
          ),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(
              description,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _showPlanSelectionSheet,
            icon: const Icon(Icons.subscriptions_rounded, size: 18),
            label: const Text("Subscribe Now"),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1565C0),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Widget shown to non-subscribers instead of stock composition
  Widget _subscribeToViewHoldingsPrompt() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1565C0).withOpacity(0.2)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.lock_outline_rounded,
            size: 40,
            color: Color(0xFF1565C0),
          ),
          const SizedBox(height: 12),
          const Text(
            "Subscribe to View Holdings",
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1565C0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "Stock composition and allocation details are available for subscribers only.",
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _showPlanSelectionSheet,
            icon: const Icon(Icons.subscriptions_rounded, size: 18),
            label: const Text("Subscribe Now"),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1565C0),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stockComposition() {
    if (portfolio.stocks.isEmpty) {
      if (_loadingStrategy) {
        return _section(
          "Stock Composition",
          const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    return _section(
      "Stock Composition",
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Expanded(
                  flex: 3,
                  child: Text(
                    "Symbol",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 2,
                  child: Text(
                    "Exchange",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const Expanded(
                  flex: 2,
                  child: Text(
                    "Weight",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ...List.generate(_sortedStocks.length, (index) {
            final stock = _sortedStocks[index];
            final pct = _totalWeight > 0
                ? (stock.weight / _totalWeight * 100)
                : 0.0;
            final isEven = index % 2 == 0;
            final canChart = !isIndexSymbol(stock.symbol);
            return Container(
              color: isEven ? Colors.grey.shade50 : Colors.white,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(
                            stock.symbol,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            stock.exchange ?? "NSE",
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            "${pct.toStringAsFixed(1)}%",
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                        if (canChart) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Chart & Fundamentals',
                            onPressed: () {
                              StockChartSheet.open(
                                context,
                                stocks: _portfolioChartTargets(),
                                initialSymbol: stock.symbol,
                                title: portfolio.modelName,
                              );
                            },
                            icon: const Icon(
                              Icons.candlestick_chart_rounded,
                              size: 18,
                              color: Color(0xFF1D4ED8),
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFFEFF6FF),
                              padding: const EdgeInsets.all(5),
                              minimumSize: const Size(28, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: _maxPct > 0
                          ? (pct / _maxPct).clamp(0.0, 1.0)
                          : 0,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab bar & tab content
  // ---------------------------------------------------------------------------

  Widget _tabBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorPadding: const EdgeInsets.all(4),
        labelColor: Colors.black87,
        unselectedLabelColor: Colors.grey.shade500,
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        dividerColor: Colors.transparent,
        tabs: _isSubscribed
            ? const [
                Tab(text: "Distribution"),
                Tab(text: "My Holdings"),
                Tab(text: "Research"),
              ]
            : const [
                // Order (Pratik, 22 Dec): method, then performance, then strategy.
                Tab(text: "Method"),
                Tab(text: "Performance"),
                Tab(text: "Strategy"),
              ],
      ),
    );
  }

  Widget _tabContent() {
    if (_isSubscribed) {
      switch (_selectedTabIndex) {
        case 0:
          return _subscribedDistributionTab();
        case 1:
          return _myHoldingsTab();
        case 2:
          return _researchReportsTab();
        default:
          return const SizedBox.shrink();
      }
    }
    switch (_selectedTabIndex) {
      case 0:
        return _methodologyTab();
      case 1:
        return Column(children: [_distributionTab(), _nextStepCard()]);
      case 2:
        return Column(children: [_whyStrategyTab(), _nextStepCard()]);
      default:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 0: Distribution
  // ---------------------------------------------------------------------------

  Widget _distributionTab() {
    // Show disclaimer for non-subscribers before revealing performance
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Performance: show for all users (after disclaimer consent for non-subscribers)
        // Performance stays blurred until the visitor accepts that past
        // returns don't promise future ones (SEBI); remembered per portfolio.
        if (_performancePoints.isNotEmpty ||
            _loadingPerformance ||
            portfolio.performanceData != null)
          _performanceGate(Column(
            children: [
              if (_performancePoints.isNotEmpty || _loadingPerformance)
                _performanceChartSection(),
              if (portfolio.performanceData != null)
                _performanceMetricsSectionFull(),
            ],
          )),
        _rebalanceInfoSection(),
      ],
    );
  }

  Widget _performanceMetricsSectionFull() {
    final perf = portfolio.performanceData!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _metricsCardGrouped(
          "Returns & Risk",
          [
            [
              perf.cagr != null && perf.cagr! < 10
                  ? _metricItemRaw("CAGR", "TBC")
                  : _metricItem("CAGR", perf.cagr, isPercent: true),
              _metricItem("Total Return", perf.totalReturn, isPercent: true),
            ],
            [
              _metricItem("YTD Return", perf.ytdReturn, isPercent: true),
              _metricItem("Value at Risk", perf.valueAtRisk, isPercent: true),
              _metricItem("CVaR", perf.cvar, isPercent: true),
            ],
            [
              _metricItem("Volatility", perf.volatility, isPercent: true),
              _metricItem("Max Drawdown", perf.maxDrawdown, isPercent: true),
              _metricItem("1Y Return", perf.oneYearReturn, isPercent: true),
            ],
          ],
          groupColumns: [2, 3, 3],
        ),
        _metricsCardGrouped("Ratios & Timing", [
          [
            _metricItem("Sharpe Ratio", perf.sharpeRatio),
            _metricItem("Sortino Ratio", perf.sortinoRatio),
            _metricItem("Profit Factor", perf.profitFactor),
            _metricItem("Gain to Pain", perf.gainToPain),
          ],
          [
            _metricItem("Win Rate", perf.winRate, isPercent: true),
            _metricItem("Avg Drawdown", perf.avgDrawdown, isPercent: true),
            if (perf.longestDdDays != null)
              _metricItemRaw("Longest DD", "${perf.longestDdDays} days"),
            _metricItem("Best Day", perf.bestDay, isPercent: true),
            _metricItem("Worst Day", perf.worstDay, isPercent: true),
            _metricItem("Time in Market", perf.timeInMarket, isPercent: true),
            _metricItem("Ulcer Index", perf.ulcerIndex),
          ],
        ]),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Subscribed Tab 0: Distribution (enhanced)
  // ---------------------------------------------------------------------------

  Widget _subscribedDistributionTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _performanceSummaryCards(),
        if (portfolio.performanceData != null) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              "Detailed Metrics",
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade500,
                letterSpacing: 0.5,
              ),
            ),
          ),
          _performanceMetricsSection(),
        ],
        if (_performancePoints.isNotEmpty || _loadingPerformance)
          _performanceChartSection(),
        const SizedBox(height: 16),
        _pieChartSection(),
        const SizedBox(height: 16),
        _stockComposition(),
      ],
    );
  }

  Widget _performanceSummaryCards() {
    final perf = portfolio.performanceData;
    final cagrVal = perf?.cagr;
    final sharpeVal = perf?.sharpeRatio;
    final volVal = perf?.volatility;
    final volLabel = portfolio.volatilityLabel;

    // Validate: treat garbage values as N/A
    final cagrOk = cagrVal != null && cagrVal >= -90 && !cagrVal.isNaN;
    final sharpeOk =
        sharpeVal != null && sharpeVal.abs() <= 6 && !sharpeVal.isNaN;

    // Determine volatility display and color
    String volDisplay;
    List<Color> volColors;
    if (volVal != null) {
      volDisplay = "${volVal.toStringAsFixed(1)}%";
      volColors = [Colors.amber.shade400, Colors.amber.shade700];
    } else if (volLabel != null && volLabel.isNotEmpty) {
      volDisplay = volLabel;
      volColors = volLabel == "High"
          ? [Colors.red.shade300, Colors.red.shade600]
          : volLabel == "Low"
          ? [Colors.green.shade400, Colors.green.shade700]
          : [Colors.amber.shade400, Colors.amber.shade700];
    } else {
      volDisplay = "N/A";
      volColors = [Colors.amber.shade400, Colors.amber.shade700];
    }

    return Row(
      children: [
        Expanded(
          child: _gradientMetricCard(
            "CAGR",
            cagrOk
                ? (cagrVal! < 10 ? "TBC" : "${cagrVal.toStringAsFixed(1)}%")
                : "N/A",
            Icons.timeline,
            [Colors.purple.shade400, Colors.purple.shade700],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _gradientMetricCard(
            "Sharpe",
            sharpeOk ? sharpeVal!.toStringAsFixed(2) : "N/A",
            Icons.analytics,
            sharpeOk && sharpeVal! >= 1.0
                ? [Colors.green.shade400, Colors.green.shade700]
                : sharpeOk && sharpeVal! >= 0.5
                ? [Colors.orange.shade300, Colors.orange.shade600]
                : [Colors.red.shade300, Colors.red.shade600],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _gradientMetricCard(
            "Volatility",
            volDisplay,
            Icons.speed,
            volColors,
          ),
        ),
      ],
    );
  }

  Widget _gradientMetricCard(
    String label,
    String value,
    IconData icon,
    List<Color> colors,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: Colors.white.withOpacity(0.9)),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Colors.white.withOpacity(0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pieChartSection() {
    if (_sortedStocks.isEmpty) return const SizedBox.shrink();

    const pieColors = [
      Color(0xFF1565C0),
      Color(0xFF2E7D32),
      Color(0xFFF57C00),
      Color(0xFF7B1FA2),
      Color(0xFF00838F),
      Color(0xFFC62828),
      Color(0xFF4527A0),
      Color(0xFF00695C),
      Color(0xFFEF6C00),
      Color(0xFF283593),
      Color(0xFF558B2F),
      Color(0xFFAD1457),
    ];

    // fl_chart's PieChart crashes ("Unsupported operation: Infinity or
    // NaN toInt") if any section value is non-finite — it eventually
    // pipes the value through toInt() for angle calculations. Compute
    // each pct defensively and drop non-finite entries entirely.
    final pieStocks = _sortedStocks
        .where((s) => s.weight.isFinite && s.weight > 0)
        .toList();
    final pieTotalWeight = pieStocks.fold<double>(0.0, (a, s) => a + s.weight);
    double pctFor(dynamic stock) {
      if (pieTotalWeight <= 0) return 0.0;
      final raw = (stock.weight as double) / pieTotalWeight * 100;
      return raw.isFinite ? raw : 0.0;
    }

    if (pieStocks.isEmpty) return const SizedBox.shrink();

    return _section(
      "Portfolio Allocation",
      Column(
        children: [
          SizedBox(
            height: 200,
            child: PieChart(
              PieChartData(
                sections: List.generate(pieStocks.length, (index) {
                  final stock = pieStocks[index];
                  final pct = pctFor(stock);
                  return PieChartSectionData(
                    value: pct,
                    title: pct >= 5 ? '${pct.toStringAsFixed(0)}%' : '',
                    color: pieColors[index % pieColors.length],
                    radius: 60,
                    titleStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  );
                }),
                centerSpaceRadius: 40,
                sectionsSpace: 2,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: List.generate(pieStocks.length, (index) {
              final stock = pieStocks[index];
              final pct = pctFor(stock);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: pieColors[index % pieColors.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    "${stock.symbol} (${pct.toStringAsFixed(1)}%)",
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Subscribed Tab 1: My Holdings
  // ---------------------------------------------------------------------------

  Widget _myHoldingsTab() {
    if (_loadingHoldings) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_holdings.isEmpty) {
      return _emptyTabContent("No holdings data available.");
    }

    final rawPnl = _totalCurrent - _totalInvested;
    final pnl = rawPnl.isFinite ? rawPnl : 0.0;
    final rawPnlPct = _totalInvested > 0 ? (pnl / _totalInvested * 100) : 0.0;
    final pnlPct = rawPnlPct.isFinite ? rawPnlPct : 0.0;
    final isProfit = pnl >= 0;
    final fmt = NumberFormat('#,##,###');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // P&L Summary Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isProfit
                  ? [const Color(0xFF1B5E20), const Color(0xFF2E7D32)]
                  : [Colors.red.shade700, Colors.red.shade500],
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _holdingsHeaderStat(
                    "Invested",
                    "\u20B9${fmt.format(_safeRound(_totalInvested))}",
                  ),
                  _holdingsHeaderStat(
                    "Current",
                    "\u20B9${fmt.format(_safeRound(_totalCurrent))}",
                  ),
                  _holdingsHeaderStat(
                    "P&L",
                    "${isProfit ? '+' : ''}\u20B9${fmt.format(_safeRound(pnl.abs()))}",
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "${isProfit ? '+' : ''}${pnlPct.toStringAsFixed(2)}% returns",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Broker selector
        if (_availableBrokers.length > 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _availableBrokers.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final broker = _availableBrokers[index];
                  final isSelected = (_selectedBroker ?? 'ALL') == broker;
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedBroker = broker;
                        _loadingHoldings = true;
                      });
                      _fetchHoldings();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF1A237E)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF1A237E)
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          broker,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? Colors.white
                                : Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

        // Holdings table
        _holdingsTable(),
      ],
    );
  }

  Widget _holdingsHeaderStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _holdingsTable() {
    final sorted = List<PortfolioHolding>.from(_holdings)
      ..sort((a, b) => b.currentValue.compareTo(a.currentValue));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Holdings (${_holdings.length})",
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Row(
            children: const [
              Expanded(
                flex: 3,
                child: Text(
                  "Symbol",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
              ),
              Expanded(
                flex: 1,
                child: Text(
                  "Qty",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  "Avg / LTP",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  "P&L",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          ...sorted.map((h) {
            final isProfit = (h.pnl ?? 0) >= 0;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          h.symbol,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (h.exchange != null)
                          Text(
                            h.exchange!,
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.grey.shade500,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Text(
                      "${h.quantity}",
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Column(
                      children: [
                        Text(
                          "\u20B9${h.avgPrice.toStringAsFixed(1)}",
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (h.ltp != null)
                          Text(
                            "\u20B9${h.ltp!.toStringAsFixed(1)}",
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          "${isProfit ? '+' : ''}\u20B9${(h.pnl ?? 0).abs().toStringAsFixed(0)}",
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: isProfit ? Colors.green : Colors.red,
                          ),
                        ),
                        if (h.pnlPercent != null)
                          Text(
                            "${isProfit ? '+' : ''}${h.pnlPercent!.toStringAsFixed(1)}%",
                            style: TextStyle(
                              fontSize: 11,
                              color: isProfit ? Colors.green : Colors.red,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!isIndexSymbol(h.symbol)) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Chart & Fundamentals',
                      onPressed: () {
                        StockChartSheet.open(
                          context,
                          stocks: _portfolioChartTargets(),
                          initialSymbol: h.symbol,
                          title: portfolio.modelName,
                        );
                      },
                      icon: const Icon(
                        Icons.candlestick_chart_rounded,
                        size: 17,
                        color: Color(0xFF1D4ED8),
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEFF6FF),
                        padding: const EdgeInsets.all(4),
                        minimumSize: const Size(26, 26),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Subscribed Tab 2: Research Reports
  // ---------------------------------------------------------------------------

  Widget _researchReportsTab() {
    final reports = portfolio.rebalanceHistory
        .where(
          (e) =>
              e.researchReportLink != null && e.researchReportLink!.isNotEmpty,
        )
        .toList()
        .reversed
        .toList();

    if (reports.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        alignment: Alignment.center,
        child: Column(
          children: [
            Icon(
              Icons.description_outlined,
              size: 40,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 12),
            Text(
              "No research reports available yet.",
              style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Column(
      children: reports.map((entry) {
        final dateStr = entry.rebalanceDate != null
            ? DateFormat("dd MMM yyyy").format(entry.rebalanceDate!)
            : "Unknown date";
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.description_rounded,
                color: Colors.blue.shade700,
                size: 22,
              ),
            ),
            title: const Text(
              "Research Report",
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              dateStr,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
            trailing: Icon(
              Icons.open_in_new_rounded,
              size: 20,
              color: Colors.blue.shade700,
            ),
            onTap: () async {
              final url = Uri.parse(entry.researchReportLink!);
              if (await canLaunchUrl(url)) {
                await launchUrl(url, mode: LaunchMode.externalApplication);
              }
            },
          ),
        );
      }).toList(),
    );
  }

  Widget _rebalanceInfoSection() {
    final hasInfo =
        portfolio.frequency != null ||
        portfolio.nextRebalanceDate != null ||
        portfolio.rebalanceHistory.isNotEmpty;
    if (!hasInfo) return const SizedBox.shrink();

    return _section(
      "Rebalance",
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (portfolio.frequency != null)
            _infoRow("Frequency", portfolio.frequency!),
          if (_isSubscribed) ...[
            if (portfolio.rebalanceHistory.isNotEmpty)
              _infoRow(
                "Last Rebalance",
                portfolio.rebalanceHistory.last.rebalanceDate != null
                    ? DateFormat(
                        "dd MMM yyyy",
                      ).format(portfolio.rebalanceHistory.last.rebalanceDate!)
                    : "—",
              ),
            if (portfolio.nextRebalanceDate != null)
              _infoRow(
                "Next Rebalance",
                DateFormat("dd MMM yyyy").format(portfolio.nextRebalanceDate!),
              ),
            if (portfolio.rebalanceHistory.isNotEmpty)
              _infoRow(
                "Total Rebalances",
                "${portfolio.rebalanceHistory.length}",
              ),
            if (portfolio.rebalanceHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: _showRebalanceHistory,
                child: Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: Colors.blue.shade700,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "View Rebalance History",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.blue.shade700,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: Colors.blue.shade700,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _performanceChartSection() {
    if (_loadingPerformance) {
      return _section(
        "Portfolio Performance",
        const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_performancePoints.isEmpty) return const SizedBox.shrink();

    final portfolioSpots = _normalizeToBase100(_performancePoints);
    // Resample index to match portfolio x-axis length
    final rawIndexSpots = _indexData.containsKey(_selectedIndex)
        ? _normalizeToBase100(_indexData[_selectedIndex]!)
        : <FlSpot>[];
    final indexSpots =
        rawIndexSpots.length != portfolioSpots.length &&
            rawIndexSpots.length >= 2
        ? _resampleSpots(rawIndexSpots, portfolioSpots.length)
        : rawIndexSpots;

    // Filter to finite values only — a single NaN or Infinity sneaking in
    // through a bad data row would poison reduce() (NaN compares false to
    // everything, so reduce() returns NaN) and ultimately crash fl_chart's
    // Y-axis label builder with "Unsupported operation: Infinity or NaN toInt".
    final allY = [
      ...portfolioSpots.map((s) => s.y),
      ...indexSpots.map((s) => s.y),
    ].where((y) => y.isFinite).toList();
    final minY = allY.isEmpty ? 0.0 : allY.reduce((a, b) => a < b ? a : b);
    final maxY = allY.isEmpty ? 200.0 : allY.reduce((a, b) => a > b ? a : b);
    final yPadding = (maxY - minY).abs() * 0.1;

    return _section(
      "Portfolio Performance",
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 220,
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: ((maxY - minY) / 4).clamp(
                    1,
                    double.infinity,
                  ),
                  getDrawingHorizontalLine: (value) =>
                      FlLine(color: Colors.grey.shade200, strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (value, meta) => Text(
                        value.isFinite ? value.toInt().toString() : '',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),
                borderData: FlBorderData(show: false),
                minY: minY - yPadding,
                maxY: maxY + yPadding,
                lineBarsData: [
                  LineChartBarData(
                    spots: portfolioSpots,
                    isCurved: true,
                    color: const Color(0xFF1565C0),
                    barWidth: 2.5,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: const Color(0xFF1565C0).withOpacity(0.08),
                    ),
                  ),
                  if (indexSpots.isNotEmpty)
                    LineChartBarData(
                      spots: indexSpots,
                      isCurved: true,
                      color: Colors.orange.shade400,
                      barWidth: 2,
                      isStrokeCapRound: true,
                      dotData: const FlDotData(show: false),
                      dashArray: [6, 4],
                    ),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => const Color(0xFF0D1B2A),
                    tooltipBorderRadius: BorderRadius.circular(8),
                    tooltipPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    tooltipBorder: BorderSide(
                      color: Colors.white.withOpacity(0.15),
                    ),
                    getTooltipItems: (spots) => spots.map((spot) {
                      final isPortfolio = spot.barIndex == 0;
                      // Portfolio + resampled index share the same x axis,
                      // so show the date label only on the first tooltip line.
                      final isFirst = spot == spots.first;
                      String dateLabel = '';
                      if (isFirst) {
                        final dateIdx = spot.x.round().clamp(
                          0,
                          _performancePoints.length - 1,
                        );
                        final rawDate = _performancePoints[dateIdx]['date']
                            ?.toString();
                        if (rawDate != null && rawDate.isNotEmpty) {
                          final parsed = DateTime.tryParse(rawDate);
                          dateLabel = parsed != null
                              ? DateFormat('d MMM yyyy').format(parsed)
                              : rawDate;
                        }
                      }
                      final label = isPortfolio ? 'Portfolio' : _selectedIndex;
                      final lineColor = isPortfolio
                          ? const Color(0xFF4FC3F7)
                          : Colors.orange.shade300;
                      return LineTooltipItem(
                        '$label: ${spot.y.toStringAsFixed(1)}',
                        TextStyle(
                          color: lineColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        children: dateLabel.isEmpty
                            ? null
                            : [
                                TextSpan(
                                  text: '\n$dateLabel',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.75),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Legend
          Row(
            children: [
              _legendDot(const Color(0xFF1565C0), "Portfolio"),
              if (indexSpots.isNotEmpty) ...[
                const SizedBox(width: 16),
                _legendDot(Colors.orange.shade400, _selectedIndex),
              ],
            ],
          ),
          const SizedBox(height: 12),
          // Index toggle chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _indexSymbols.keys.map((name) {
              final isSelected = _selectedIndex == name;
              return FilterChip(
                label: Text(
                  name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isSelected ? Colors.white : Colors.grey.shade700,
                  ),
                ),
                selected: isSelected,
                onSelected: (_) => setState(() => _selectedIndex = name),
                backgroundColor: Colors.grey.shade100,
                selectedColor: const Color(0xFF1565C0),
                checkmarkColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  /// Linearly resample spots to a target count, aligning x-axes.
  List<FlSpot> _resampleSpots(List<FlSpot> source, int targetCount) {
    if (source.isEmpty || targetCount <= 0) return [];
    if (source.length == 1) {
      // Single point — extend as flat line across the target range
      return List.generate(
        targetCount,
        (i) => FlSpot(i.toDouble(), source.first.y),
      );
    }
    return List.generate(targetCount, (i) {
      final t = i / (targetCount - 1); // 0.0 to 1.0
      final srcIdx = t * (source.length - 1);
      final lo = srcIdx.floor().clamp(0, source.length - 2);
      final hi = lo + 1;
      final frac = srcIdx - lo;
      final y = source[lo].y + (source[hi].y - source[lo].y) * frac;
      return FlSpot(i.toDouble(), y);
    });
  }

  /// Safely round a double to int-ish string display. Returns 0 when the
  /// input is NaN, Infinity or -Infinity. Used at every render site that
  /// pipes `_totalInvested` / `_totalCurrent` / `pnl` into `.round()`,
  /// because bad source data (a backend divide-by-zero, a non-numeric
  /// string coerced to double, a missing LTP) can silently poison the
  /// totals and crash the whole ModelPortfolioDetailPage with
  /// "Unsupported operation: Infinity or NaN toInt" on first render.
  int _safeRound(double v) => v.isFinite ? v.round() : 0;

  List<FlSpot> _normalizeToBase100(List<Map<String, dynamic>> points) {
    if (points.isEmpty) return [];
    final firstValue =
        (points.first['value'] as num?)?.toDouble() ??
        (points.first['close'] as num?)?.toDouble() ??
        1.0;
    // Reject 0, NaN, Infinity — any of these would propagate through the
    // division below into the chart's min/max/interval logic and crash
    // fl_chart's Y axis label builder at `value.toInt()`.
    if (firstValue == 0 || !firstValue.isFinite) return [];
    final out = <FlSpot>[];
    for (int i = 0; i < points.length; i++) {
      final val =
          (points[i]['value'] as num?)?.toDouble() ??
          (points[i]['close'] as num?)?.toDouble() ??
          0;
      if (!val.isFinite) continue; // skip NaN/Infinity rows
      out.add(FlSpot(i.toDouble(), (val / firstValue) * 100));
    }
    return out;
  }

  Widget _performanceMetricsSection() {
    final perf = portfolio.performanceData!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _metricsCardGrouped(
          "Returns & Risk",
          [
            [
              _metricItem("YTD Return", perf.ytdReturn, isPercent: true),
              _metricItem("Value at Risk", perf.valueAtRisk, isPercent: true),
              _metricItem("CVaR", perf.cvar, isPercent: true),
            ],
            [
              _metricItem("Max Drawdown", perf.maxDrawdown, isPercent: true),
              _metricItem("Total Return", perf.totalReturn, isPercent: true),
              _metricItem("1Y Return", perf.oneYearReturn, isPercent: true),
            ],
          ],
          groupColumns: [3, 3],
        ),
        _metricsCardGrouped("Ratios & Timing", [
          [
            _metricItem("Sortino Ratio", perf.sortinoRatio),
            _metricItem("Profit Factor", perf.profitFactor),
            _metricItem("Gain to Pain", perf.gainToPain),
            _metricItem("Win Rate", perf.winRate, isPercent: true),
          ],
          [
            _metricItem("Avg Drawdown", perf.avgDrawdown, isPercent: true),
            if (perf.longestDdDays != null)
              _metricItemRaw("Longest DD", "${perf.longestDdDays} days"),
            _metricItem("Best Day", perf.bestDay, isPercent: true),
            _metricItem("Worst Day", perf.worstDay, isPercent: true),
            _metricItem("Time in Market", perf.timeInMarket, isPercent: true),
            _metricItem("Ulcer Index", perf.ulcerIndex),
          ],
        ]),
      ],
    );
  }

  Widget _metricsCard(String title, List<Widget?> items) {
    final validItems = items.whereType<Widget>().toList();
    if (validItems.isEmpty) return const SizedBox.shrink();

    return _section(title, _metricsGrid(items));
  }

  Widget? _metricItem(String label, double? value, {bool isPercent = false}) {
    if (value == null) return null;
    // Treat garbage values as N/A
    if (value.isNaN || value.isInfinite || value < -90 || value > 1000) {
      return _metricItemRaw(label, "N/A", valueColor: Colors.grey.shade500);
    }
    final display = isPercent
        ? "${value.toStringAsFixed(2)}%"
        : value.toStringAsFixed(2);
    return _metricItemRaw(
      label,
      display,
      valueColor: value >= 0 ? Colors.green.shade700 : Colors.red.shade700,
    );
  }

  static const Map<String, String> _metricTooltips = {
    'CAGR':
        'Compound Annual Growth Rate — annualized return over the entire period.',
    'Total Return': 'Total cumulative return from inception to date.',
    'YTD Return': 'Year-to-date return — performance since Jan 1 of this year.',
    '1Y Return': 'Return over the last 12 months (252 trading days).',
    'Volatility':
        'Annualized standard deviation of daily returns — measures price fluctuation risk.',
    'Max Drawdown':
        'Largest peak-to-trough decline — worst-case loss if you bought at the peak.',
    'Value at Risk':
        'VaR (95%) — maximum expected daily loss with 95% confidence.',
    'CVaR':
        'Conditional VaR — average loss on days that exceed the VaR threshold (tail risk).',
    'Sharpe Ratio':
        'Risk-adjusted return — excess return per unit of total risk. Above 1 is good, above 2 is excellent.',
    'Sortino Ratio':
        'Like Sharpe but only penalizes downside volatility. Higher is better.',
    'Profit Factor':
        'Gross profit / gross loss. Above 1.5 indicates a profitable strategy.',
    'Gain to Pain':
        'Sum of all returns / sum of negative returns. Higher means better risk/reward.',
    'Win Rate': 'Percentage of days with positive returns.',
    'Avg Drawdown': 'Average depth of all drawdown periods.',
    'Ulcer Index':
        'Measures downside volatility based on drawdown depth and duration. Lower is better.',
    'Best Day': 'Highest single-day return.',
    'Worst Day': 'Lowest single-day return.',
    'Time in Market':
        'Percentage of time the portfolio was invested (not in cash).',
  };

  Widget _metricItemRaw(String label, String display, {Color? valueColor}) {
    final tooltip = _metricTooltips[label];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tooltip != null
            ? GestureDetector(
                onTap: () {
                  showDialog(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      content: Text(
                        tooltip,
                        style: const TextStyle(fontSize: 14, height: 1.5),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text("OK"),
                        ),
                      ],
                    ),
                  );
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.info_outline,
                      size: 12,
                      color: Colors.grey.shade400,
                    ),
                  ],
                ),
              )
            : Text(
                label,
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
              ),
        const SizedBox(height: 2),
        Text(
          display,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: valueColor ?? Colors.grey.shade800,
          ),
        ),
      ],
    );
  }

  Widget _metricsGrid(List<Widget?> items, {int columns = 2}) {
    final valid = items.whereType<Widget>().toList();
    if (valid.isEmpty) return const SizedBox.shrink();
    final rows = <Widget>[];
    for (var i = 0; i < valid.length; i += columns) {
      final rowChildren = <Widget>[];
      for (var j = 0; j < columns; j++) {
        if (j > 0) rowChildren.add(const SizedBox(width: 12));
        rowChildren.add(
          Expanded(
            child: i + j < valid.length
                ? valid[i + j]
                : const SizedBox.shrink(),
          ),
        );
      }
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rowChildren,
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _metricsCardGrouped(
    String title,
    List<List<Widget?>> groups, {
    List<int>? groupColumns,
  }) {
    final groupWidgets = <Widget>[];
    for (var i = 0; i < groups.length; i++) {
      final valid = groups[i].whereType<Widget>().toList();
      if (valid.isEmpty) continue;
      if (groupWidgets.isNotEmpty) {
        groupWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: Colors.grey.shade200),
          ),
        );
      }
      final cols = (groupColumns != null && i < groupColumns.length)
          ? groupColumns[i]
          : 2;
      groupWidgets.add(_metricsGrid(valid, columns: cols));
    }
    if (groupWidgets.isEmpty) return const SizedBox.shrink();
    return _section(
      title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: groupWidgets,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: Why this Strategy
  // ---------------------------------------------------------------------------

  Widget _whyStrategyTab() {
    final hasWhy =
        portfolio.whyThisStrategy != null &&
        portfolio.whyThisStrategy!.isNotEmpty;
    final hasStrategy = portfolio.investmentStrategy.isNotEmpty;

    if (!hasWhy && !hasStrategy) {
      return _emptyTabContent("Strategy details not available yet.");
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasWhy)
          _section("Why this strategy", _richNote(portfolio.whyThisStrategy!)),
        if (hasStrategy)
          _section(
            "How it invests",
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: portfolio.investmentStrategy
                  .map(
                    (point) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "\u2022 ",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              point,
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade700,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Methodology
  // ---------------------------------------------------------------------------

  Widget _methodologyTab() {
    final sections = <MapEntry<String, String?>>[];
    sections.add(MapEntry("Defining the Universe", portfolio.definingUniverse));
    sections.add(MapEntry("Research", portfolio.researchOverView));
    sections.add(
      MapEntry("Constituent Screening", portfolio.constituentScreening),
    );
    sections.add(MapEntry("Weighting", portfolio.weighting));
    sections.add(MapEntry("Rebalance", portfolio.rebalanceMethodologyText));
    sections.add(MapEntry("Asset Allocation", portfolio.assetAllocationText));

    final validSections = sections
        .where((e) => e.value != null && e.value!.isNotEmpty)
        .toList();
    if (validSections.isEmpty) {
      return _emptyTabContent("Methodology details not available yet.");
    }

    // Each part collapsed to its headline so the page stays scannable;
    // the first part is open.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < validSections.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: i == 0,
                shape: const RoundedRectangleBorder(),
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                leading: CircleAvatar(
                  radius: 13,
                  backgroundColor: const Color(0xFFEFF6FF),
                  child: Text('${i + 1}',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF2563EB))),
                ),
                title: Text(validSections[i].key,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                children: [_richNote(validSections[i].value!)],
              ),
            ),
          ),
        if (!_isSubscribed) _nextStepCard(),
      ],
    );
  }

  /// Renders the advisor's free-text notes (emoji headings, "A." sub-heads,
  /// one fact per line) as headings and bullet points instead of a wall of text.
  Widget _richNote(String raw) {
    final lead = RegExp(r'^[^A-Za-z0-9₹(ಀ-೿]+');
    final widgets = <Widget>[];
    for (final line0 in raw.split('\n')) {
      final line = line0.trim();
      if (line.isEmpty) continue;
      final hadEmoji = lead.hasMatch(line) && !line.startsWith('-') && !line.startsWith('•');
      final text = line.replaceFirst(lead, '').trim();
      if (text.isEmpty) continue;
      final numbered = RegExp(r'^\d+[.)]\s').hasMatch(text);
      final lettered = RegExp(r'^[A-Z][.)]\s').hasMatch(text);
      if (numbered || (hadEmoji && text.length < 70 && !text.endsWith(':') && widgets.isEmpty)) {
        widgets.add(Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 12, bottom: 6),
          child: Text(text.replaceFirst(RegExp(r'^\d+[.)]\s'), ''),
              style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
        ));
      } else if (lettered || (hadEmoji && text.length < 60)) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(text.replaceFirst(RegExp(r'^[A-Z][.)]\s'), ''),
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8))),
        ));
      } else if (text.endsWith(':') && text.length < 60) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Text(text,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
        ));
      } else {
        final body = text.replaceFirst(RegExp(r'^[-•]\s*'), '');
        final colon = body.indexOf(':');
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 7, right: 8),
                child: CircleAvatar(radius: 2.5, backgroundColor: Color(0xFF94A3B8)),
              ),
              Expanded(
                child: colon > 0 && colon < 40
                    ? Text.rich(TextSpan(children: [
                        TextSpan(
                            text: body.substring(0, colon + 1),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: body.substring(colon + 1)),
                      ]),
                        style: const TextStyle(fontSize: 13.5, height: 1.4, color: Color(0xFF334155)))
                    : Text(body,
                        style: const TextStyle(
                            fontSize: 13.5, height: 1.4, color: Color(0xFF334155))),
              ),
            ],
          ),
        ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
  }

  /// End-of-tab nudge for non-subscribers: what they get and the next step.
  Widget _nextStepCard() {
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFEFF6FF), Color(0xFFF5F3FF)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFC7D2FE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('What you get when you subscribe',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
          const SizedBox(height: 10),
          for (final t in const [
            'The full list of stocks and their weights',
            'Buy orders placed in your own broker account, in a few taps',
            'An alert every time the portfolio is rebalanced',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle_rounded, size: 17, color: Color(0xFF16A34A)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(t,
                          style: const TextStyle(fontSize: 13.5, color: Color(0xFF1E293B)))),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            "Min. investment ₹${NumberFormat('#,##,###').format(portfolio.minInvestment)}"
            "${portfolio.pricingDisplayText.isNotEmpty ? ' · Fee ${portfolio.pricingDisplayText}' : ''}",
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
          ),
        ],
      ),
    );
  }

  Widget _emptyTabContent(String message) {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 40,
            color: Colors.grey.shade300,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Rebalance History Bottom Sheet
  // ---------------------------------------------------------------------------

  void _showRebalanceHistory() {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        minChildSize: 0.3,
        builder: (_, scrollController) {
          final history = portfolio.rebalanceHistory.reversed.toList();
          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                // Handle bar
                Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 4),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Text(
                        "Rebalance History",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        "${history.length} entries",
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: history.length,
                    itemBuilder: (_, index) {
                      final entry = history[index];
                      return _rebalanceHistoryItem(
                        entry,
                        index,
                        history.length,
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _rebalanceHistoryItem(
    RebalanceHistoryEntry entry,
    int index,
    int total,
  ) {
    final dateStr = entry.rebalanceDate != null
        ? DateFormat("dd MMM yyyy").format(entry.rebalanceDate!)
        : "Unknown date";
    final isLast = index == total - 1;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Timeline
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: index == 0
                        ? const Color(0xFF1565C0)
                        : Colors.grey.shade300,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: Colors.grey.shade200),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Content
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateStr,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (entry.adviceEntries.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ...entry.adviceEntries
                        .take(5)
                        .map(
                          (stock) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  stock.symbol,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                                Text(
                                  "${stock.weight.toStringAsFixed(2)}%",
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    if (entry.adviceEntries.length > 5)
                      Text(
                        "+${entry.adviceEntries.length - 5} more",
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade500,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Common widgets
  // ---------------------------------------------------------------------------

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Rebalance Preference Sheet (Step 1 — matches prod RebalanceCard.js)
  // ---------------------------------------------------------------------------

  /// Show preference bottom sheet: full rebalance vs 2% threshold.
  /// Returns 0 (full) or 1 (2% threshold), or null if dismissed.
  Future<int?> _showRebalancePreferenceSheet() {
    return showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              "Rebalance Preference",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              "Choose how to handle small weight changes",
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 20),
            // Option 1: 2% threshold (matches prod option1 = flag 1)
            _prefOption(
              ctx: ctx,
              title: "Ignore Small Changes (2%)",
              subtitle:
                  "Rebalance only those stocks where the change in allocation is more than 2% of your capital. Avoids small changes and reduces brokerage costs.",
              icon: Icons.filter_alt_outlined,
              color: Colors.orange,
              value: 1,
            ),
            const SizedBox(height: 12),
            // Option 2: Full rebalance (matches prod option2 = flag 0)
            _prefOption(
              ctx: ctx,
              title: "Full Rebalance",
              subtitle:
                  "Rebalance the entire portfolio exactly as per the updated recommendation. Includes even small allocation changes.",
              icon: Icons.sync,
              color: Colors.blue,
              value: 0,
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _prefOption({
    required BuildContext ctx,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required int value,
  }) {
    return InkWell(
      onTap: () => Navigator.pop(ctx, value),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: color.withValues(alpha: 0.5),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Broker Connection Gate
  // ---------------------------------------------------------------------------

  /// Matching prod RebalanceCard.js handleCheckStatus → refreshBrokerStatus():
  ///   1. GET /api/user/getUser/{email} for fresh broker state
  ///   2. If broker not connected → show broker selection modal
  ///   3. If connected → return BrokerConnection built from userDetails
  /// Prod uses single primary broker — no multi-broker selection.
  Future<BrokerConnection?> _ensureBrokerConnected() async {
    if (userEmail == null) return null;

    if (mounted) setState(() => _brokerLoading = true);

    try {
      // refreshBrokerStatus: fresh getUser call (matches prod lines 78-111)
      AqApiService.instance.invalidateUserCache();
      final userDetails = await AqApiService.instance
          .getUserDetails(userEmail!)
          .timeout(const Duration(seconds: 10));

      if (!mounted) return null;

      final currentBroker = (userDetails?['user_broker'] ?? '').toString();
      final brokerStatus = (userDetails?['connect_broker_status'] ?? '')
          .toString();

      debugPrint(
        '[DetailPage] refreshBrokerStatus: broker=$currentBroker, status=$brokerStatus',
      );

      // Matching prod handleCheckStatus → refreshBrokerStatus:
      //   if (freshStatus.broker === undefined || freshStatus.brokerStatus !== "connected")
      //     → show broker connection modal
      final jwtToken = (userDetails?['jwtToken'] ?? '').toString();

      // Check token_expire from backend (broker tokens typically expire in ~1 hour)
      final tokenExpireStr = (userDetails?['token_expire'] ?? '').toString();
      final tokenExpire = tokenExpireStr.isNotEmpty
          ? DateTime.tryParse(tokenExpireStr)
          : null;
      final isTokenExpired =
          tokenExpire != null && DateTime.now().toUtc().isAfter(tokenExpire);

      debugPrint(
        '[DetailPage] refreshBrokerStatus: broker=$currentBroker, status=$brokerStatus, hasToken=${jwtToken.isNotEmpty}, tokenExpired=$isTokenExpired',
      );

      // Show broker selection if:
      //  - DummyBroker (user needs a real broker to execute)
      //  - No broker set / status not connected
      //  - Token missing or expired
      final needsBrokerConnection =
          currentBroker.isEmpty ||
          currentBroker == 'DummyBroker' ||
          brokerStatus != 'connected' ||
          jwtToken.isEmpty ||
          isTokenExpired;

      if (needsBrokerConnection) {
        debugPrint(
          '[DetailPage] Broker not ready → showing BrokerSelectionPage',
        );
        if (mounted) setState(() => _brokerLoading = false);
        if (!mounted) return null;
        final result = await BrokerSelectionPage.show(
          context,
          email: userEmail!,
        );
        return result;
      }

      // Broker is connected with valid, non-expired token — build BrokerConnection
      if (mounted) setState(() => _brokerLoading = false);
      return BrokerConnection(
        broker: currentBroker,
        jwtToken: jwtToken,
        clientCode: (userDetails?['clientCode'] ?? '').toString(),
        apiKey: (userDetails?['apiKey'] ?? '').toString(),
        secretKey: (userDetails?['secretKey'] ?? '').toString(),
        sid: (userDetails?['sid'] ?? '').toString(),
        serverId: (userDetails?['serverId'] ?? '').toString(),
        status: 'connected',
        tokenExpire: tokenExpire,
      );
    } catch (e) {
      debugPrint('[DetailPage] _ensureBrokerConnected error: $e');
      if (mounted) {
        setState(() => _brokerLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().contains('TimeoutException')
                  ? 'Broker check timed out. Please try again.'
                  : 'Could not check broker status. Please try again.',
            ),
            backgroundColor: Colors.orange.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }

    if (mounted) setState(() => _brokerLoading = false);
    return null;
  }

  void _showPlanSelectionSheet() {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: InvestInPlanSheet(
          portfolio: portfolio,
          onSubscribed: () {
            _refreshDetails();
            if (mounted) setState(() => _isSubscribed = true);
          },
        ),
      ),
    );
  }

  Widget _bottomCta() {
    String label;
    IconData icon;
    VoidCallback? onPressed;
    Color bgColor;

    final cardState = _rebalanceStatus?.cardState;

    if (_isSubscribed && userEmail != null) {
      if (cardState == RebalanceCardState.pending ||
          cardState == RebalanceCardState.failed) {
        label = "Execute Rebalance";
        icon = Icons.sync_rounded;
        bgColor = Colors.orange.shade700;
        onPressed = () async {
          final broker = await _ensureBrokerConnected();
          if (broker == null || !mounted) return;
          final prefFlag = await _showRebalancePreferenceSheet();
          if (prefFlag == null || !mounted) return;
          await CanonicalRebalanceFlow.open(
            context: context,
            portfolio: portfolio,
            email: userEmail!,
            rebalanceFlag: prefFlag,
            brokerConnection: broker,
          );
          _checkPendingRebalance();
        };
      } else if (cardState == RebalanceCardState.partiallyExecuted) {
        label = "Retry Rebalance";
        icon = Icons.refresh_rounded;
        bgColor = Colors.orange.shade700;
        onPressed = () async {
          final broker = await _ensureBrokerConnected();
          if (broker == null || !mounted) return;
          final prefFlag = await _showRebalancePreferenceSheet();
          if (prefFlag == null || !mounted) return;
          await CanonicalRebalanceFlow.open(
            context: context,
            portfolio: portfolio,
            email: userEmail!,
            rebalanceFlag: prefFlag,
            brokerConnection: broker,
          );
          _checkPendingRebalance();
        };
      } else if (cardState == RebalanceCardState.pendingVerification) {
        label = "Check Order Status";
        icon = Icons.hourglass_top;
        bgColor = Colors.amber.shade700;
        onPressed = () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PendingOrdersPage(
                portfolio: portfolio,
                email: userEmail!,
                broker: _rebalanceStatus!.broker,
                advisor: _rebalanceStatus!.advisor,
              ),
            ),
          ).then((_) => _checkPendingRebalance());
        };
      } else if (cardState == RebalanceCardState.executed) {
        // Matching prod: grey disabled button, "Rebalance Accepted"
        label = "Already Aligned";
        icon = Icons.check_circle_outline;
        bgColor = Colors.grey.shade400;
        onPressed = null; // DISABLED
      } else {
        // No rebalance status yet (null or no rebalance history) —
        // matching prod: don't offer rebalance when there's nothing to rebalance.
        label = "Up to Date";
        icon = Icons.check_circle_outline;
        bgColor = Colors.grey.shade400;
        onPressed = null; // DISABLED — no pending rebalance
      }
    } else {
      label = portfolio.pricingDisplayText.isNotEmpty
          ? "Subscribe · ${portfolio.pricingDisplayText}"
          : "Subscribe & Invest";
      icon = Icons.arrow_forward_rounded;
      bgColor = const Color(0xFF2563EB);
      onPressed = _showPlanSelectionSheet;
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withOpacity(0), Colors.white],
          stops: const [0.0, 0.3],
        ),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: double.infinity,
            minHeight: 50,
          ),
          child: ElevatedButton.icon(
            onPressed: _brokerLoading ? null : onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: bgColor,
              disabledBackgroundColor: bgColor.withOpacity(0.7),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            icon: const SizedBox.shrink(),
            label: _brokerLoading
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Connecting broker...',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(icon, color: Colors.white, size: 20),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
