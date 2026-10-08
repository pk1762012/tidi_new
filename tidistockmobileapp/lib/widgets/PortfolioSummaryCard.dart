import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';

import '../components/home/portfolio/BrokerSelectionPage.dart';
import '../components/home/portfolio/ModelPortfolioDetailPage.dart';
import '../components/home/portfolio/ModelPortfolioListPage.dart';
import '../components/home/portfolio/PendingOrdersPage.dart';
import '../components/home/portfolio/canonical_rebalance_flow.dart';
import '../models/broker_connection.dart';
import '../models/model_portfolio.dart';
import '../service/RebalanceStatusService.dart';

/// Shows each subscribed portfolio as an individual card on the Market page,
/// with a color-coded rebalance action button.
///
/// Self-contained: resolves user email internally (same as ModelPortfolioListPage).
class PortfolioSummaryCard extends StatefulWidget {
  const PortfolioSummaryCard({super.key});

  @override
  State<PortfolioSummaryCard> createState() => _PortfolioSummaryCardState();
}

class _PortfolioSummaryCardState extends State<PortfolioSummaryCard>
    with WidgetsBindingObserver {
  bool _loading = true;
  String? _userEmail;
  Map<String, PortfolioRebalanceStatus> _rebalanceStatusMap = {};
  Timer? _statusRefreshTimer;
  bool _statusRefreshInFlight = false;

  // All portfolios from API + subscribed IDs/names (mirrors ModelPortfolioListPage)
  List<ModelPortfolio> _allPortfolios = [];
  Set<String> _subscribedStrategyIds = {};
  Set<String> _subscribedModelNames = {};

  List<ModelPortfolio> get _subscribedPortfolios =>
      _allPortfolios.where((p) => _isSubscribed(p)).toList();

  bool _isSubscribed(ModelPortfolio p) {
    if (_subscribedStrategyIds.contains(p.strategyId)) return true;
    if (_subscribedStrategyIds.contains(p.id)) return true;
    if (_subscribedModelNames.contains(p.modelName.toLowerCase().trim()))
      return true;
    if (_userEmail != null && p.isSubscribedBy(_userEmail!)) return true;
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    rebalanceStatusRefreshSignal.addListener(_refreshLiveRebalanceStatus);
    _loadData();
    _statusRefreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshLiveRebalanceStatus(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    rebalanceStatusRefreshSignal.removeListener(_refreshLiveRebalanceStatus);
    _statusRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshLiveRebalanceStatus();
    }
  }

  Future<void> _refreshLiveRebalanceStatus() async {
    if (_statusRefreshInFlight || _userEmail == null) return;
    _statusRefreshInFlight = true;
    try {
      await _fetchRebalanceStatuses();
    } finally {
      _statusRefreshInFlight = false;
    }
  }

  Future<void> _loadData() async {
    // ── Step 0: Resolve email (same as ModelPortfolioListPage) ──
    try {
      final email = await AqApiService.resolveUserEmail();
      if (mounted && email != null) {
        setState(() => _userEmail = email);
      }
      debugPrint('[PortfolioSummaryCard] resolved email=$email');
    } catch (e) {
      debugPrint('[PortfolioSummaryCard] resolveUserEmail error: $e');
    }

    // ── Step 1: Load local subscriptions first (for instant display) ──
    await _loadLocalSubscriptions();

    // ── Step 2: Wait for AQ registration to complete before fetching portfolios ──
    try {
      await AqApiService.ensureAqRegistration().timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          debugPrint(
            '[PortfolioSummaryCard] AQ registration timed out, proceeding anyway',
          );
        },
      );
    } catch (e) {
      debugPrint(
        '[PortfolioSummaryCard] AQ registration error (proceeding): $e',
      );
    }

    // ── Step 3: Fetch all data in parallel with a global timeout ──
    try {
      await Future.wait([
        _fetchAllPortfolios(),
        _fetchSubscribedStrategies(),
        _fetchRebalanceStatuses(),
      ]).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          debugPrint(
            '[PortfolioSummaryCard] API calls timed out, showing what we have',
          );
          return [null, null, null];
        },
      );
    } catch (e) {
      debugPrint('[PortfolioSummaryCard] Future.wait error: $e');
    }

    if (mounted) {
      final subscribed = _subscribedPortfolios;
      debugPrint(
        '[PortfolioSummaryCard] FINAL: allPortfolios=${_allPortfolios.length}, '
        'subscribedIds=$_subscribedStrategyIds, subscribedNames=$_subscribedModelNames, '
        'matched=${subscribed.length}',
      );
      setState(() => _loading = false);
    }
  }

  /// Fetch ALL available portfolios — same approach as ModelPortfolioListPage._fetchPortfolios
  Future<void> _fetchAllPortfolios() async {
    try {
      await AqApiService.instance.getCachedPortfolios(
        email: _userEmail ?? '',
        onData: (data, {required fromCache}) {
          if (!mounted) return;

          List<dynamic> list;
          String extractionPath;
          if (data is List) {
            list = data;
            extractionPath = 'top-level List';
          } else if (data is Map) {
            if (data['data'] is List) {
              list = data['data'];
              extractionPath = 'data key';
            } else if (data['portfolios'] is List) {
              list = data['portfolios'];
              extractionPath = 'portfolios key';
            } else if (data['models'] is List) {
              list = data['models'];
              extractionPath = 'models key';
            } else {
              list = data.values.whereType<List>().firstOrNull ?? [];
              extractionPath = 'fallback first List value';
            }
          } else {
            list = [];
            extractionPath = 'empty (unknown type)';
          }

          list = list.where((e) => e is Map && e['draft'] != true).toList();

          debugPrint(
            '[PortfolioSummaryCard] portfolios: ${list.length} via $extractionPath (fromCache=$fromCache)',
          );

          // Don't overwrite existing data with empty cache results
          if (fromCache && list.isEmpty && _allPortfolios.isNotEmpty) return;

          setState(() {
            _allPortfolios = list
                .map((e) => ModelPortfolio.fromJson(e))
                .toList();
          });
        },
      );
    } catch (e) {
      debugPrint('[PortfolioSummaryCard] _fetchAllPortfolios error: $e');
    }
  }

  /// Fetch subscribed strategy IDs/names — same dual-API approach as
  /// ModelPortfolioListPage._fetchSubscribedStrategies
  Future<void> _fetchSubscribedStrategies() async {
    // ── 1. Try tidi_Front_back API first (resolves email from JWT internally) ──
    bool tidiApiSuccess = false;
    try {
      final response = await ApiService()
          .getUserModelPortfolioSubscriptions()
          .timeout(const Duration(seconds: 10));
      debugPrint(
        '[PortfolioSummaryCard] tidi_subscriptions status=${response.statusCode}',
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = json.decode(response.body);
        debugPrint(
          '[PortfolioSummaryCard] tidi_subscriptions body type=${body.runtimeType}',
        );
        final List<dynamic> strategies = body is List
            ? body
            : (body is Map
                  ? (body['subscriptions'] ??
                        body['subscribedPortfolios'] ??
                        body['data'] ??
                        body['strategies'] ??
                        [])
                  : []);
        debugPrint(
          '[PortfolioSummaryCard] tidi strategies count=${strategies.length}',
        );
        if (strategies.isNotEmpty) {
          tidiApiSuccess = true;
          final ids = <String>{};
          final names = <String>{};
          for (final s in strategies) {
            if (s is Map) {
              final id = s['_id']?.toString() ?? s['strategyId']?.toString();
              if (id != null && id.isNotEmpty) ids.add(id);
              final modelId =
                  s['model_id']?.toString() ?? s['modelId']?.toString();
              if (modelId != null && modelId.isNotEmpty) ids.add(modelId);
              final modelName =
                  s['model_name']?.toString() ?? s['name']?.toString();
              if (modelName != null && modelName.isNotEmpty) {
                names.add(modelName.toLowerCase().trim());
              }
            } else if (s is String && s.isNotEmpty) {
              ids.add(s);
            }
          }
          debugPrint(
            '[PortfolioSummaryCard] tidi subscribedIds=$ids, names=$names',
          );
          if (mounted) {
            setState(() {
              _subscribedStrategyIds = ids;
              _subscribedModelNames = names;
            });
          }
          return; // Success — no need to fall back
        }
      }
    } catch (e) {
      debugPrint(
        '[PortfolioSummaryCard] tidi_subscriptions error (will fallback): $e',
      );
    }

    // ── 2. Fallback: AlphaQuark API if tidi_Front_back failed or returned empty ──
    if (!tidiApiSuccess && _userEmail != null && _userEmail!.isNotEmpty) {
      debugPrint('[PortfolioSummaryCard] falling back to AlphaQuark API');
      try {
        final response = await AqApiService.instance
            .getSubscribedStrategies(_userEmail!)
            .timeout(const Duration(seconds: 10));
        debugPrint(
          '[PortfolioSummaryCard] AQ subscribedStrategies status=${response.statusCode}',
        );
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final body = json.decode(response.body);
          debugPrint('[PortfolioSummaryCard] AQ body type=${body.runtimeType}');
          final List<dynamic> strategies = body is List
              ? body
              : (body is Map
                    ? (body['subscribedPortfolios'] ??
                          body['data'] ??
                          body['strategies'] ??
                          [])
                    : []);
          debugPrint(
            '[PortfolioSummaryCard] AQ strategies count=${strategies.length}',
          );
          final ids = <String>{};
          final names = <String>{};
          for (final s in strategies) {
            if (s is Map) {
              final id = s['_id']?.toString() ?? s['strategyId']?.toString();
              if (id != null && id.isNotEmpty) ids.add(id);
              final modelId =
                  s['model_id']?.toString() ?? s['modelId']?.toString();
              if (modelId != null && modelId.isNotEmpty) ids.add(modelId);
              final modelName =
                  s['model_name']?.toString() ?? s['name']?.toString();
              if (modelName != null && modelName.isNotEmpty) {
                names.add(modelName.toLowerCase().trim());
              }
            } else if (s is String && s.isNotEmpty) {
              ids.add(s);
            }
          }
          debugPrint(
            '[PortfolioSummaryCard] AQ subscribedIds=$ids, names=$names',
          );
          if (mounted) {
            setState(() {
              _subscribedStrategyIds = ids;
              _subscribedModelNames = names;
            });
          }
        }
      } catch (e) {
        debugPrint('[PortfolioSummaryCard] AQ fallback error: $e');
      }
    }
  }

  /// Load locally-saved subscriptions so they appear immediately even before
  /// the backend APIs reflect them.
  Future<void> _loadLocalSubscriptions() async {
    try {
      final raw = await const FlutterSecureStorage().read(
        key: 'local_subscribed_portfolios',
      );
      if (raw == null || raw.isEmpty) return;
      final List<dynamic> entries = json.decode(raw);
      if (entries.isEmpty) return;

      final localIds = <String>{};
      final localNames = <String>{};
      for (final e in entries) {
        if (e is Map) {
          final sid = e['strategyId']?.toString();
          final pid = e['planId']?.toString();
          final name = e['modelName']?.toString();
          if (sid != null && sid.isNotEmpty) localIds.add(sid);
          if (pid != null && pid.isNotEmpty) localIds.add(pid);
          if (name != null && name.isNotEmpty) {
            localNames.add(name.toLowerCase().trim());
          }
        }
      }
      if (localIds.isEmpty && localNames.isEmpty) return;

      debugPrint(
        '[PortfolioSummaryCard] local subscriptions: ids=$localIds, names=$localNames',
      );
      if (mounted) {
        setState(() {
          _subscribedStrategyIds = {..._subscribedStrategyIds, ...localIds};
          _subscribedModelNames = {..._subscribedModelNames, ...localNames};
        });
      }
    } catch (e) {
      debugPrint('[PortfolioSummaryCard] _loadLocalSubscriptions error: $e');
    }
  }

  Future<void> _fetchRebalanceStatuses() async {
    if (_userEmail == null || _userEmail!.isEmpty) return;
    try {
      // Invalidate subscription cache so we get fresh execution status
      CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
      final connectedBroker =
          await RebalanceStatusService.fetchConnectedBrokerName(
            _userEmail!,
          ).timeout(const Duration(seconds: 10), onTimeout: () => null);
      final statuses =
          await RebalanceStatusService.fetchAllRebalanceStatuses(
            _userEmail!,
            connectedBroker: connectedBroker,
          ).timeout(
            const Duration(seconds: 10),
            onTimeout: () => <String, PortfolioRebalanceStatus>{},
          );
      if (mounted) {
        setState(() {
          _rebalanceStatusMap = statuses;
          _reconnectBroker =
              connectedBroker != null &&
                  RebalanceStatusService.brokerReconnectNeeded(
                    _userEmail!,
                    connectedBroker,
                  )
              ? connectedBroker
              : null;
        });
      }
    } catch (e) {
      debugPrint('[PortfolioSummaryCard] fetchRebalanceStatuses error: $e');
    }
  }

  /// Broker the server last asked us to reconnect, or null.
  String? _reconnectBroker;

  Widget _reconnectHint() {
    final broker = _reconnectBroker;
    if (broker == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Row(
        children: [
          const Icon(Icons.link_off, size: 14, color: Colors.orangeAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Reconnect $broker to check your latest orders.',
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 80,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final subscribed = _subscribedPortfolios;
    if (subscribed.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header row
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Row(
            children: [
              Icon(
                Icons.dashboard_rounded,
                color: Colors.indigo.shade800,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "My Portfolios (${subscribed.length})",
                  style: TextStyle(
                    color: Colors.indigo.shade900,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ModelPortfolioListPage(),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    "View All",
                    style: TextStyle(
                      color: Colors.indigo.shade700,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Individual portfolio cards
        ...subscribed.map((p) => _portfolioCard(p)),
      ],
    );
  }

  /// Card gradient matching prod RebalanceCard.js (lines 1350-1361).
  List<Color> _cardGradient(RebalanceCardState? state) {
    switch (state) {
      case RebalanceCardState.executed:
        // Web: from-gray-400 (#9CA3AF) to-gray-500 (#6B7280)
        return [const Color(0xFF9CA3AF), const Color(0xFF6B7280)];
      case RebalanceCardState.pendingVerification:
        // Web: from-[#2a2a2a] to-[#D4A843]
        return [const Color(0xFF2A2A2A), const Color(0xFFD4A843)];
      case RebalanceCardState.partiallyExecuted:
      case RebalanceCardState.failed:
        // Web: from-[#2a2a2a] to-[#DE8846]
        return [const Color(0xFF2A2A2A), const Color(0xFFDE8846)];
      case RebalanceCardState.pending:
      case null:
        // Web: from-blue-950 (#172554) to-[#1E40AF]
        return [const Color(0xFF172554), const Color(0xFF1E40AF)];
    }
  }

  Widget _portfolioCard(ModelPortfolio portfolio) {
    final status =
        _rebalanceStatusMap[portfolio.modelName] ??
        _rebalanceStatusMap[portfolio.modelName.toLowerCase()];
    final gradientColors = _cardGradient(status?.cardState);
    final isExecuted = status?.cardState == RebalanceCardState.executed;

    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ModelPortfolioDetailPage(portfolio: portfolio),
          ),
        ).then((_) => _fetchRebalanceStatuses());
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: gradientColors),
          borderRadius: BorderRadius.circular(14),
          // Web: opacity-75 for executed state
          // Applied via Opacity widget wrapping is less clean; use color opacity instead
          boxShadow: [
            BoxShadow(
              color: gradientColors.first.withOpacity(0.2),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        // Web: opacity-75 for executed state
        child: Opacity(
          opacity: isExecuted ? 0.75 : 1.0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _reconnectHint(),
              // Portfolio name + risk badge + stock count
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        portfolio.modelName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (portfolio.riskProfile != null &&
                        portfolio.riskProfile!.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _riskColor(
                            portfolio.riskProfile,
                          ).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          portfolio.riskProfile!,
                          style: TextStyle(
                            color: _riskColor(portfolio.riskProfile),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (portfolio.stocks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          "${portfolio.stocks.length} stocks",
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Rebalance action row
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: _rebalanceActionRow(portfolio),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rebalanceActionRow(ModelPortfolio portfolio) {
    final status =
        _rebalanceStatusMap[portfolio.modelName] ??
        _rebalanceStatusMap[portfolio.modelName.toLowerCase()];

    String label;
    Color color;
    IconData icon;

    if (status == null) {
      label = 'View Portfolio';
      color = Colors.white70;
      icon = Icons.chevron_right;
    } else if (status.requiresFreshRebalance) {
      // AlphaB2B gives a superseding model publication precedence over old
      // failed legs. It is a fresh allocation review, not an old Repair.
      label = 'Review Allocation';
      color = const Color(0xFFDE8846);
      icon = Icons.sync;
    } else {
      // Matching prod RebalanceCard.js button text & badge colors (lines 1456-1487)
      switch (status.cardState) {
        case RebalanceCardState.pending:
          // Web: "Accept Rebalance" (white button)
          label = 'Accept Rebalance';
          color = Colors.white;
          icon = Icons.sync;
          break;
        case RebalanceCardState.partiallyExecuted:
          // Web: "Retry Rebalance" in #DE8846
          label = status.noOrdersWerePlaced
              ? 'Orders Not Placed — Retry'
              : 'Partially Executed — Retry';
          color = const Color(0xFFDE8846);
          icon = Icons.warning_rounded;
          break;
        case RebalanceCardState.failed:
          // Web: "Repair Portfolio" in #DE8846
          label = 'Repair Portfolio';
          color = const Color(0xFFDE8846);
          icon = Icons.error_outline;
          break;
        case RebalanceCardState.pendingVerification:
          // Web: "Check Order Status" (border-yellow-400)
          label = 'Verifying Order Status...';
          color = const Color(0xFFD4A843);
          icon = Icons.hourglass_top;
          break;
        case RebalanceCardState.executed:
          // Web: "Rebalance Accepted" (bg-gray-300 text-gray-500 disabled)
          label = 'No actions required';
          color = const Color(0xFF6B7280); // gray-500
          icon = Icons.check_circle_outline;
          break;
      }
    }

    return GestureDetector(
      onTap: () async {
        HapticFeedback.mediumImpact();
        if (_userEmail == null) return;
        if (status != null && status.cardState == RebalanceCardState.executed) {
          // Already aligned → go to detail page, not rebalance flow
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ModelPortfolioDetailPage(portfolio: portfolio),
            ),
          );
        } else if (status != null &&
            status.cardState == RebalanceCardState.pendingVerification) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PendingOrdersPage(
                portfolio: portfolio,
                email: _userEmail!,
                broker: status.broker,
                advisor: status.advisor,
              ),
            ),
          );
        } else {
          // Pending/partial/failed → broker check first, then rebalance flow
          // Matching prod RebalanceCard.js: handleCheckStatus checks broker FIRST
          BrokerConnection? broker;
          try {
            AqApiService.instance.invalidateUserCache();
            final userDetails = await AqApiService.instance.getUserDetails(
              _userEmail!,
            );
            final currentBroker = (userDetails?['user_broker'] ?? '')
                .toString();
            final primaryBroker = (userDetails?['primary_broker'] ?? '')
                .toString();
            final brokerStatus = (userDetails?['connect_broker_status'] ?? '')
                .toString();
            final activeBroker = currentBroker.isNotEmpty
                ? currentBroker
                : primaryBroker;

            if (activeBroker == 'DummyBroker') {
              // DummyBroker is a valid selection — proceed without credentials
              broker = BrokerConnection(
                broker: 'DummyBroker',
                status: 'connected',
              );
            } else if (activeBroker.isEmpty || brokerStatus != 'connected') {
              // No broker → show broker selection
              if (!context.mounted) return;
              final result = await BrokerSelectionPage.show(
                context,
                email: _userEmail!,
              );
              if (result == null) return; // user cancelled
              broker = result;
              // If user chose "Continue without broker" → DummyBroker
              if (broker.broker == 'DummyBroker') {
                broker = BrokerConnection(
                  broker: 'DummyBroker',
                  status: 'connected',
                );
              }
              AqApiService.instance.invalidateUserCache();
            } else {
              broker = BrokerConnection(
                broker: activeBroker,
                jwtToken: (userDetails?['jwtToken'] ?? '').toString(),
                clientCode: (userDetails?['clientCode'] ?? '').toString(),
                sid: (userDetails?['sid'] ?? '').toString(),
                serverId: (userDetails?['serverId'] ?? '').toString(),
              );
            }
          } catch (e) {
            debugPrint('[PortfolioSummaryCard] broker check error: $e');
          }

          if (!context.mounted) return;
          await CanonicalRebalanceFlow.open(
            context: context,
            portfolio: portfolio,
            email: _userEmail!,
            brokerConnection: broker,
            userBroker: broker?.broker ?? status?.broker,
          );
        }
        // Refresh status on return; a reconnect may have happened there.
        RebalanceStatusService.clearAllRepairBackoff(_userEmail);
        await _fetchRebalanceStatuses();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: color.withOpacity(0.7)),
          ],
        ),
      ),
    );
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
}
