import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/DataRepository.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';
import 'package:intl/intl.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import 'package:tidistockmobileapp/service/LivePriceService.dart';

import 'InvestmentModal.dart';
import 'ModelPortfolioDetailPage.dart';
import 'PendingOrdersPage.dart';
import 'canonical_rebalance_flow.dart';

class InvestedPortfoliosPage extends StatefulWidget {
  final String email;

  const InvestedPortfoliosPage({super.key, required this.email});

  @override
  State<InvestedPortfoliosPage> createState() => _InvestedPortfoliosPageState();
}

class _InvestedPortfoliosPageState extends State<InvestedPortfoliosPage> {
  List<ModelPortfolio> subscribedPortfolios = [];
  Map<String, _PortfolioSummary> summaries = {};
  Map<String, PortfolioRebalanceStatus> _rebalanceStatuses = {};
  String? _connectedBrokerName;
  bool loading = true;
  String? error;
  final _currencyFormat = NumberFormat('#,##,###');

  @override
  void initState() {
    super.initState();
    _fetchSubscribedStrategies();
  }

  Future<void> _fetchSubscribedStrategies() async {
    try {
      await AqApiService.instance.getCachedSubscribedStrategies(
        email: widget.email,
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          List<dynamic> list;
          if (data is List) {
            list = data;
          } else if (data is Map) {
            list =
                data['subscribedPortfolios'] ??
                data['data'] ??
                data['strategies'] ??
                [];
          } else {
            list = [];
          }
          debugPrint(
            '[InvestedPortfolios] parsed ${list.length} subscribed portfolios (fromCache=$fromCache)',
          );
          setState(() {
            subscribedPortfolios = list
                .map((e) => ModelPortfolio.fromJson(e))
                .toList();
            loading = false;
            error = null;
          });
          // Fetch summaries and rebalance statuses in parallel
          Future.wait([
            ...subscribedPortfolios.map(
              (p) => _fetchPortfolioSummary(p.modelName),
            ),
            _fetchRebalanceStatuses(),
          ]);
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Unable to load your investments.';
        });
      }
    }
  }

  /// Rejection statuses to filter out (same as PortfolioHoldingsPage)
  static const _rejectedStatuses = {
    'rejected',
    'cancelled',
    'failed',
    'error',
    'canceled',
  };

  double _safeDouble(dynamic value, [double fallback = 0.0]) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  Future<void> _fetchPortfolioSummary(String modelName) async {
    try {
      final response = await AqApiService.instance.getSubscriptionRawAmount(
        email: widget.email,
        modelName: modelName,
      );
      debugPrint(
        '[InvestedPortfolios] $modelName raw response (${response.statusCode}): ${response.body.length > 300 ? response.body.substring(0, 300) : response.body}',
      );
      if (response.statusCode == 200 && mounted) {
        final data = await DataRepository.parseJsonMap(response.body);
        final subData = data['data'];
        if (subData != null) {
          final rawAmounts =
              subData['subscription_amount_raw'] ??
              subData['subscriptionAmountRaw'] ??
              [];
          final userNetPf =
              subData['user_net_pf_model'] ?? subData['userNetPfModel'] ?? [];
          debugPrint(
            '[InvestedPortfolios] $modelName subData.keys=${(subData as Map).keys.toList()}, rawAmounts.length=${rawAmounts is List ? rawAmounts.length : 'N/A'}, userNetPf.length=${userNetPf is List ? userNetPf.length : 'N/A'}, user_broker=${subData['user_broker']}',
          );

          double invested = 0;
          double current = 0;
          int holdingsCount = 0;
          final List<Map<String, dynamic>> parsedHoldings = [];

          // Try to compute from user_net_pf_model order_results (most accurate)
          bool computedFromHoldings = false;
          if (userNetPf is List && userNetPf.isNotEmpty) {
            final latestH = userNetPf.last;
            List<dynamic> stockList = [];
            if (latestH is List) {
              stockList = latestH;
            } else if (latestH is Map) {
              stockList =
                  latestH['stocks'] ??
                  latestH['holdings'] ??
                  latestH['order_results'] ??
                  [];
            }

            // Compute invested/current from individual holdings
            double holdingsInvested = 0;
            double holdingsCurrent = 0;
            int validHoldings = 0;

            for (final stock in stockList) {
              if (stock is! Map<String, dynamic>) continue;

              // Filter out rejected/failed orders
              final orderStatus =
                  (stock['status'] ?? stock['order_status'] ?? '')
                      .toString()
                      .toLowerCase();
              if (_rejectedStatuses.contains(orderStatus)) continue;

              final symbol = (stock['tradingSymbol'] ?? stock['symbol'] ?? '')
                  .toString();
              final qty = _safeDouble(stock['quantity'] ?? stock['qty']);
              final avgPrice = _safeDouble(
                stock['averagePrice'] ??
                    stock['avgPrice'] ??
                    stock['avg_price'],
              );
              final ltp = _safeDouble(
                stock['ltp'] ?? stock['lastPrice'] ?? stock['close'],
                avgPrice,
              );

              if (qty > 0 && avgPrice > 0) {
                holdingsInvested += avgPrice * qty;
                holdingsCurrent += ltp * qty;
                validHoldings++;
                parsedHoldings.add({
                  'symbol': symbol,
                  'qty': qty.toInt(),
                  'avgPrice': avgPrice,
                  'ltp': ltp,
                  'pnl': (ltp - avgPrice) * qty,
                });
              }
            }

            holdingsCount = validHoldings;

            if (holdingsInvested > 0) {
              invested = holdingsInvested;
              current = holdingsCurrent;
              computedFromHoldings = true;
            }
          }

          // Fallback: Parse from subscription_amount_raw (static snapshot)
          if (!computedFromHoldings &&
              rawAmounts is List &&
              rawAmounts.isNotEmpty) {
            final latest = rawAmounts.last;
            if (latest is Map) {
              invested = _safeDouble(
                latest['totalInvestment'] ?? latest['invested'],
              );
              current = _safeDouble(
                latest['currentValue'] ?? latest['current'],
                invested,
              );
            }
          }

          // Fallback: try top-level fields in subData
          if (invested == 0 && subData.containsKey('totalInvestment')) {
            invested = _safeDouble(subData['totalInvestment']);
            current = _safeDouble(
              subData['currentValue'] ?? subData['current'],
              invested,
            );
          }

          debugPrint(
            '[InvestedPortfolios] $modelName parsed: invested=$invested, current=$current, holdingsCount=$holdingsCount, fromHoldings=$computedFromHoldings',
          );

          setState(() {
            summaries[modelName] = _PortfolioSummary(
              investedValue: invested,
              currentValue: current,
              holdingsCount: holdingsCount,
              broker: subData['user_broker'] ?? '',
              hasFinancialData: invested > 0 || current > 0,
              holdings: parsedHoldings,
            );
          });

          // Fetch live prices if holdings lack LTP (all P&L = 0)
          if (parsedHoldings.isNotEmpty &&
              parsedHoldings.every((h) => (h['pnl'] as num?)?.abs() == 0)) {
            final (liveInvested, liveCurrent) = await LivePriceService.instance
                .updateHoldingsWithLivePrices(parsedHoldings);
            if (mounted && liveInvested > 0) {
              setState(() {
                summaries[modelName] = _PortfolioSummary(
                  investedValue: liveInvested,
                  currentValue: liveCurrent,
                  holdingsCount: holdingsCount,
                  broker: subData['user_broker'] ?? '',
                  hasFinancialData: true,
                  holdings: parsedHoldings,
                );
              });
            }
          }
        }
      }
    } catch (e) {
      debugPrint(
        '[InvestedPortfolios] Summary fetch failed for $modelName: $e',
      );
    }
  }

  Future<void> _fetchRebalanceStatuses() async {
    try {
      // Fetch connected broker fresh (mirrors rgx_app's refreshBrokerStatus)
      _connectedBrokerName =
          await RebalanceStatusService.fetchConnectedBrokerName(widget.email);
      debugPrint('[InvestedPortfolios] connectedBroker: $_connectedBrokerName');

      final statuses = await RebalanceStatusService.fetchAllRebalanceStatuses(
        widget.email,
        connectedBroker: _connectedBrokerName,
      );
      if (mounted && statuses.isNotEmpty) {
        setState(() => _rebalanceStatuses = statuses);
      }
    } catch (e) {
      debugPrint('[InvestedPortfolios] _fetchRebalanceStatuses error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "My Investments",
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (loading) return const Center(child: CircularProgressIndicator());

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              Text(
                error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    loading = true;
                    error = null;
                  });
                  _fetchSubscribedStrategies();
                },
                child: const Text("Retry"),
              ),
            ],
          ),
        ),
      );
    }

    if (subscribedPortfolios.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                size: 56,
                color: Colors.grey.shade300,
              ),
              const SizedBox(height: 16),
              const Text(
                "No Investments Yet",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                "Browse model portfolios and start investing.",
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // Calculate overall P&L
    double totalInvested = 0;
    double totalCurrent = 0;
    for (final s in summaries.values) {
      totalInvested += s.investedValue;
      totalCurrent += s.currentValue;
    }
    final totalPnl = totalCurrent - totalInvested;
    final totalPnlPct = totalInvested > 0
        ? (totalPnl / totalInvested * 100)
        : 0.0;

    final hasAnyFinancialData = summaries.values.any((s) => s.hasFinancialData);

    return RefreshIndicator(
      onRefresh: () async {
        CacheService.instance.invalidateByPrefix(
          'aq/subscription-raw:${widget.email}',
        );
        CacheService.instance.invalidate(
          'aq/model-portfolio/subscribed:${widget.email}',
        );
        setState(() => loading = true);
        await _fetchSubscribedStrategies();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Overall summary card (only when real financial data exists)
          if (summaries.isNotEmpty && hasAnyFinancialData)
            _overallSummary(totalInvested, totalCurrent, totalPnl, totalPnlPct),
          const SizedBox(height: 16),

          // Individual portfolio cards
          ...subscribedPortfolios.map((p) => _portfolioCard(p)),
        ],
      ),
    );
  }

  Widget _overallSummary(
    double invested,
    double current,
    double pnl,
    double pnlPct,
  ) {
    final isProfit = pnl >= 0;
    return Container(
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
          const Text(
            "Portfolio Overview",
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Invested",
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  Text(
                    "\u20B9${_currencyFormat.format(invested.round())}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    "Current",
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  Text(
                    "\u20B9${_currencyFormat.format(current.round())}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isProfit ? Icons.trending_up : Icons.trending_down,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  "${isProfit ? '+' : ''}\u20B9${_currencyFormat.format(pnl.abs().round())} (${pnlPct.toStringAsFixed(1)}%)",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _portfolioCard(ModelPortfolio portfolio) {
    final summary = summaries[portfolio.modelName];
    final rebalanceStatus = _rebalanceStatuses[portfolio.modelName];
    final pnl = summary != null
        ? summary.currentValue - summary.investedValue
        : 0.0;
    final isProfit = pnl >= 0;

    // Card border color based on rebalance state
    Color? borderColor;
    if (rebalanceStatus != null) {
      switch (rebalanceStatus.cardState) {
        case RebalanceCardState.pending:
          borderColor = Colors.blue.shade300;
          break;
        case RebalanceCardState.executed:
          break; // no border
        case RebalanceCardState.partiallyExecuted:
          borderColor = Colors.orange.shade300;
          break;
        case RebalanceCardState.pendingVerification:
          borderColor = Colors.amber.shade300;
          break;
        case RebalanceCardState.failed:
          borderColor = Colors.red.shade300;
          break;
      }
    }

    return GestureDetector(
      onTap: () async {
        HapticFeedback.mediumImpact();
        // Route based on rebalance card state
        if (rebalanceStatus != null) {
          switch (rebalanceStatus.cardState) {
            case RebalanceCardState.pending:
            case RebalanceCardState.partiallyExecuted:
            case RebalanceCardState.failed:
              await CanonicalRebalanceFlow.open(
                context: context,
                portfolio: portfolio,
                email: widget.email,
                userBroker: rebalanceStatus.broker,
              );
              await _fetchRebalanceStatuses();
              return;
            case RebalanceCardState.pendingVerification:
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PendingOrdersPage(
                    portfolio: portfolio,
                    email: widget.email,
                    broker: rebalanceStatus.broker,
                    advisor: rebalanceStatus.advisor,
                  ),
                ),
              ).then((_) => _fetchRebalanceStatuses());
              return;
            case RebalanceCardState.executed:
              break; // fall through to default
          }
        }
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ModelPortfolioDetailPage(portfolio: portfolio),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: rebalanceStatus?.cardState == RebalanceCardState.executed
              ? Colors.grey.shade50.withOpacity(0.85)
              : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: borderColor != null
              ? Border.all(color: borderColor, width: 1.5)
              : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    portfolio.modelName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (summary != null && summary.hasFinancialData)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isProfit
                          ? Colors.green.withOpacity(0.1)
                          : Colors.red.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      "${isProfit ? '+' : ''}${(summary.investedValue > 0 ? (pnl / summary.investedValue * 100) : 0).toStringAsFixed(1)}%",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isProfit ? Colors.green : Colors.red,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
              ],
            ),
            if (summary != null && summary.hasFinancialData) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _miniStat(
                    "Invested",
                    "\u20B9${_currencyFormat.format(summary.investedValue.round())}",
                  ),
                  _miniStat(
                    "Current",
                    "\u20B9${_currencyFormat.format(summary.currentValue.round())}",
                  ),
                  _miniStat(
                    "P&L",
                    "${isProfit ? '+' : ''}\u20B9${_currencyFormat.format(pnl.abs().round())}",
                    color: isProfit ? Colors.green : Colors.red,
                  ),
                ],
              ),
              if (summary.broker.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  "via ${summary.broker}",
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ],
            ] else if (summary != null && !summary.hasFinancialData) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.hourglass_empty,
                      size: 18,
                      color: Colors.orange.shade700,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Awaiting trade data",
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.orange.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (summary.broker.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  "via ${summary.broker}",
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ],
            ] else ...[
              const SizedBox(height: 8),
              Text(
                "Loading...",
                style: TextStyle(fontSize: 13, color: Colors.grey.shade400),
              ),
            ],
            // Stock holdings list (matching prod StrategyDetailsWithPortfolioData.js)
            if (summary != null && summary.holdings.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(
                        children: [
                          Text(
                            "Stock",
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.grey.shade500,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          SizedBox(
                            width: 40,
                            child: Text(
                              "Qty",
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey.shade500,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.right,
                            ),
                          ),
                          SizedBox(
                            width: 60,
                            child: Text(
                              "P&L",
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey.shade500,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    // Stock rows
                    ...summary.holdings.map((h) {
                      final pnlVal = (h['pnl'] as num?)?.toDouble() ?? 0;
                      final isUp = pnlVal >= 0;
                      final symbol = (h['symbol'] as String? ?? '').replaceAll(
                        '-EQ',
                        '',
                      );
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                symbol,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(
                              width: 40,
                              child: Text(
                                "${h['qty']}",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade700,
                                ),
                                textAlign: TextAlign.right,
                              ),
                            ),
                            SizedBox(
                              width: 60,
                              child: Text(
                                "${isUp ? '+' : ''}\u20B9${_currencyFormat.format(pnlVal.abs().round())}",
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isUp ? Colors.green : Colors.red,
                                ),
                                textAlign: TextAlign.right,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ],
            // Modify Investment button (matching prod ModifyInvestmentModal)
            if (summary != null) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 38,
                ),
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => InvestmentModal(
                          portfolio: portfolio,
                          email: widget.email,
                          brokerName: summary.broker.isNotEmpty
                              ? summary.broker
                              : null,
                        ),
                      ),
                    ).then((_) {
                      CacheService.instance.invalidateByPrefix(
                        'aq/subscription-raw:${widget.email}:${portfolio.modelName}',
                      );
                      _fetchPortfolioSummary(portfolio.modelName);
                    });
                  },
                  icon: const Icon(Icons.edit_outlined, size: 14),
                  label: const Text(
                    "Modify Investment",
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.blue.shade700,
                    side: BorderSide(color: Colors.blue.shade300, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 12,
                    ),
                    alignment: Alignment.center,
                  ),
                ),
              ),
            ],
            // Rebalance status banner
            if (rebalanceStatus != null) ...[
              const SizedBox(height: 10),
              _rebalanceStatusBanner(rebalanceStatus),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rebalanceStatusBanner(PortfolioRebalanceStatus status) {
    Color bgColor;
    Color textColor;
    Color iconColor;
    IconData icon;
    String text;

    switch (status.cardState) {
      case RebalanceCardState.pending:
        bgColor = Colors.blue.shade50;
        textColor = Colors.blue.shade800;
        iconColor = Colors.blue.shade700;
        icon = Icons.sync;
        text = "Rebalance Pending \u2014 Review";
        break;
      case RebalanceCardState.executed:
        bgColor = Colors.grey.shade100;
        textColor = Colors.grey.shade600;
        iconColor = Colors.grey.shade500;
        icon = Icons.check_circle_outline;
        text = "No action due";
        break;
      case RebalanceCardState.partiallyExecuted:
        bgColor = Colors.orange.shade50;
        textColor = Colors.orange.shade800;
        iconColor = Colors.orange.shade700;
        icon = Icons.warning_rounded;
        text = status.noOrdersWerePlaced
            ? "Orders Not Placed \u2014 Retry"
            : "Partially Executed \u2014 Retry";
        break;
      case RebalanceCardState.pendingVerification:
        bgColor = Colors.amber.shade50;
        textColor = Colors.amber.shade900;
        iconColor = Colors.amber.shade700;
        icon = Icons.hourglass_top;
        text = "Verifying Order Status...";
        break;
      case RebalanceCardState.failed:
        bgColor = Colors.red.shade50;
        textColor = Colors.red.shade800;
        iconColor = Colors.red.shade700;
        icon = Icons.error_outline;
        text = "Action Required";
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          if (status.cardState != RebalanceCardState.executed)
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 12,
              color: textColor.withOpacity(0.6),
            ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _PortfolioSummary {
  final double investedValue;
  final double currentValue;
  final int holdingsCount;
  final String broker;
  final bool hasFinancialData;
  final List<Map<String, dynamic>> holdings;

  _PortfolioSummary({
    required this.investedValue,
    required this.currentValue,
    required this.holdingsCount,
    required this.broker,
    required this.hasFinancialData,
    this.holdings = const [],
  });
}
