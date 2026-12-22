import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:aq_mobile_sdk/aq_mobile_sdk.dart' show AqSdkScope;
import 'package:intl/intl.dart';
import 'package:tidistockmobileapp/models/held_back_legs.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/models/order_result.dart';
import 'package:tidistockmobileapp/models/sell_pending_message.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/OrderExecutionService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'BrokerAuthPage.dart';
import 'BrokerCredentialPage.dart';
import 'BrokerSelectionPage.dart';
import 'DdpiAuthPage.dart';
import 'MPStatusModal.dart';
import 'PendingOrdersPage.dart';
import 'order_status_payload.dart';
import 'PortfolioHoldingsPage.dart';
import 'RebalanceReviewPage.dart';
import 'manual_placement_sheet.dart';
import 'repair_resume_plan.dart';

class ExecutionStatusPage extends StatefulWidget {
  final ModelPortfolio portfolio;
  final String email;
  final List<Map<String, dynamic>> orders;
  final String? modelId;
  final String? modelName;
  final String? advisor;
  final List<Map<String, dynamic>>? caPendingInfo;

  // Rebalance plan freeze (docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md
  // "Rebalance Plan Freeze"). All optional/null for callers that don't come
  // from a fresh /rebalance/calculate (e.g. RebalanceNotificationScreen,
  // OrderReviewPage) — a null planId is a no-op, byte-identical to today.
  final String? frozenUniqueId;
  final String? frozenPlanId;
  final Object? frozenPlanVersion;
  final String? brokerName;

  /// Pre-computed rows returned by the guarded SDK Publisher workflow.
  /// When supplied, no order is placed from this screen.
  final Map<String, dynamic>? sdkResult;

  /// Confirmed rows from an earlier protected phase. They are merged for
  /// presentation only and are never resubmitted.
  final List<Map<String, dynamic>> priorOrderResults;

  /// BUY quantity the server held back from this basket for funds or
  /// settlement. Shown, never placed from here (Tidi QA #18).
  final List<Map<String, dynamic>> heldBackLegs;

  const ExecutionStatusPage({
    super.key,
    required this.portfolio,
    required this.email,
    required this.orders,
    this.modelId,
    this.modelName,
    this.advisor,
    this.caPendingInfo,
    this.frozenUniqueId,
    this.frozenPlanId,
    this.frozenPlanVersion,
    this.brokerName,
    this.sdkResult,
    this.priorOrderResults = const [],
    this.heldBackLegs = const [],
  });

  @override
  State<ExecutionStatusPage> createState() => _ExecutionStatusPageState();
}

class _ExecutionStatusPageState extends State<ExecutionStatusPage>
    with WidgetsBindingObserver {
  List<OrderResult> results = [];
  int completedCount = 0;

  // States: confirm, executing, zerodha_webview, recording, done, error
  String _state = 'confirm';
  bool get executing => _state == 'executing' || _state == 'recording';
  bool hasError = false;
  bool isBrokerError = false;
  String? errorMessage;

  // SDK Publisher paused with `sell_pending`: a SELL is still working at the
  // broker and every BUY is held. The banner is rebuilt from the live rows on
  // every poll (see _refreshSellPendingMessage) so it names the open sell and
  // flips to "sells complete" the moment the fill is seen.
  bool _sellPending = false;
  List<Map<String, dynamic>> _openSells = const [];

  // Rebalance plan freeze: true when the last attempt hit a 409 recompute
  // (dead plan_id) — drives a distinct "Review Again" UI instead of a
  // generic retry/reconnect action (see RecomputeRequiredException).
  bool _recomputeRequired = false;

  // Zerodha WebView state
  WebViewController? _zerodhaWebController;
  List<Map<String, dynamic>>? _zerodhaStockDetails;
  List<List<Map<String, dynamic>>>? _zerodhaBatches;
  List<List<Map<String, dynamic>>>? _zerodhaStockDetailsBatches;
  int _currentBatchIndex = 0;

  // Fyers WebView state
  WebViewController? _fyersWebController;
  List<Map<String, dynamic>>? _fyersStockDetails;
  List<List<Map<String, dynamic>>>? _fyersBatches;
  String? _zerodhaApiKey;

  // Delayed status poll timer
  Timer? _statusPollTimer;
  Timer? _sdkStatusPollTimer;
  bool _sdkStatusPollInFlight = false;
  bool _appResumed = true;
  bool _sellAuthRecoveryShown = false;
  bool _checkingRepair = false;
  String? _repairStatusMessage;
  static const _sdkStatusPollInterval = Duration(seconds: 15);

  // ── Order book polling fallback (matching prod UpdateRebalanceModal.js) ──
  // When Kite basket redirect doesn't fire, we poll the broker order book
  // to detect when new orders appear that match our stocks.
  bool _publisherProcessed = false;
  Timer? _orderPollingTimer;
  Timer? _orderPollingTimeout;
  Set<String> _baselineOrderIds = {};
  static const _pollIntervalMs = 5000; // 5 seconds
  static const _pollTimeoutMs = 240000; // 4 minutes

  // Execution date recorded when orders are placed
  final DateTime _executionDate = DateTime.now();

  // Order error details (matching alphab2b UpdateRebalanceModal.js orderErrorData)
  List<Map<String, dynamic>> _orderErrors = [];
  double? _fundsRequired;

  String get _modelName => widget.modelName ?? widget.portfolio.modelName;
  String get _advisor => widget.advisor ?? widget.portfolio.advisor;
  String get _effectiveBrokerName =>
      widget.brokerName?.trim().isNotEmpty == true
      ? widget.brokerName!.trim()
      : OrderExecutionService.instance.lastUsedBrokerName.isNotEmpty
      ? OrderExecutionService.instance.lastUsedBrokerName
      : 'DummyBroker';
  String get _modelId {
    if (widget.modelId != null && widget.modelId!.isNotEmpty)
      return widget.modelId!;
    if (widget.portfolio.rebalanceHistory.isNotEmpty) {
      return widget.portfolio.rebalanceHistory.last.modelId ??
          widget.portfolio.id;
    }
    return widget.portfolio.id;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.sdkResult != null) {
      _hydrateSdkResult(widget.sdkResult!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkRejectedSellsForEdis(results);
      });
      if (results.any((row) => !row.isSuccess && !row.isFailed)) {
        if (_isSdkPublisher) {
          _scheduleSdkStatusPoll(const Duration(seconds: 3));
        } else {
          _scheduleStatusPoll();
        }
      }
    }
    // Otherwise do not auto-execute; retain the legacy confirmation screen.
  }

  void _hydrateSdkResult(Map<String, dynamic> sdkResult) {
    final rows = (sdkResult['rows'] as List?) ?? const [];
    final recoveryRaw = sdkResult['recovery'];
    final recoveryReason = recoveryRaw is Map
        ? recoveryRaw['reason']?.toString()
        : null;
    final currentResults = rows.whereType<Map>().map((rawRow) {
      final row = Map<String, dynamic>.from(rawRow);
      final sdkStatus = (row['status'] ?? row['orderStatus'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      // A BUY the Publisher never sent is waiting/withheld, not failed.
      if (sdkStatus == 'NOT_SUBMITTED' &&
          (row['transactionType'] ?? '').toString().toUpperCase() == 'BUY') {
        if (recoveryReason == 'sell_pending') {
          const waiting =
              'Waiting for your sell to complete. This buy has not been '
              'sent to Zerodha yet.';
          row['classification'] = awaitingSellClassification;
          row['orderStatusMessage'] = waiting;
          row['rejectionReason'] = waiting;
        } else {
          row['classification'] ??= 'DEPENDENT_LEG_NOT_ATTEMPTED';
        }
      }
      // Keep the broker's raw orderStatus (for example OPEN) intact. `status`
      // is the SDK/UI classification; overwriting orderStatus here erased the
      // evidence that Upstox had already accepted a working order.
      row['status'] = switch (sdkStatus) {
        'FILLED' ||
        'COMPLETE' ||
        'COMPLETED' ||
        'EXECUTED' ||
        'TRADED' => 'complete',
        'PLACED' || 'AMO_QUEUED' => 'pending',
        'PARTIAL' || 'PARTIALLY_FILLED' || 'PARTIALLY FILLED' => 'partial',
        'REJECTED' ||
        'FAILURE' ||
        'FAILED' ||
        'CANCELLED' ||
        'NOT_ATTEMPTED' ||
        'NOT_SUBMITTED' => 'rejected',
        _ => 'pending',
      };
      return OrderResult.fromJson(row);
    }).toList();
    final priorResults = widget.priorOrderResults
        .map(OrderResult.fromJson)
        .toList();
    results = mergeRecoveryDisplayResults(priorResults, currentResults);
    completedCount = results.length;
    final recovery = sdkResult['recovery'];
    if (recovery is Map) {
      _sellPending = recoveryReason == 'sell_pending';
      _openSells = ((recovery['openSells'] as List?) ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      errorMessage = _sellPending
          ? null
          : recovery['message']?.toString();
      _refreshSellPendingMessage();
    }
    hasError =
        results.any((row) => row.isFailed) ||
        sdkResult['executionState'] == 'paused';
    _state = 'done';
  }

  void _refreshSellPendingMessage() {
    if (!_sellPending) return;
    errorMessage = sellPendingBannerText(
      results: results,
      openSells: _openSells,
      brokerName: _brokerLabel,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusPollTimer?.cancel();
    _sdkStatusPollTimer?.cancel();
    _stopOrderPolling();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (!_appResumed) {
      _sdkStatusPollTimer?.cancel();
    } else if (_isSdkPublisher && _hasUnsettledSdkOrders) {
      _scheduleSdkStatusPoll(Duration.zero);
    }
  }

  // ---------------------------------------------------------------------------
  // Cautionary listing detection
  // ---------------------------------------------------------------------------

  List<OrderResult> get _cautionaryStocks => results
      .where((r) => r.isFailed && isCautionaryListingText(r.message))
      .toList();

  bool get _hasCautionaryListingFailures => _cautionaryStocks.isNotEmpty;

  /// Failed rows that are NOT cautionary (e.g. insufficient funds). These are
  /// not fixed by placing manually, so the banner must not say they are.
  int get _nonCautionaryFailedCount => results
      .where((r) => r.isFailed && !isCautionaryListingText(r.message))
      .length;

  // Legs the customer placed in the broker app and recorded here. They must
  // never be re-sent to the broker by a retry from this screen.
  final Set<String> _manuallyPlacedKeys = {};

  String _legKey(OrderResult r) =>
      '${r.symbol.trim().toUpperCase()}|'
      '${r.transactionType.trim().toUpperCase()}|'
      '${(r.exchange ?? 'NSE').trim().toUpperCase()}';

  bool get _canRecordManualPlacement =>
      _modelId.isNotEmpty &&
      _effectiveBrokerName.toLowerCase() != 'dummybroker';

  String get _brokerLabel =>
      _effectiveBrokerName.toLowerCase() == 'dummybroker'
      ? 'your broker'
      : _effectiveBrokerName;

  Future<void> _markAsPlaced(OrderResult result) async {
    final plannedQty = result.remainingQuantity > 0
        ? result.remainingQuantity
        : result.quantity;
    final recorded = await showManualPlacementSheet(
      context: context,
      email: widget.email,
      modelId: _modelId,
      modelName: _modelName,
      broker: _effectiveBrokerName,
      symbol: result.symbol,
      exchange: result.exchange ?? 'NSE',
      side: result.transactionType,
      plannedQty: plannedQty,
      suggestedPrice: result.price,
    );
    if (!recorded || !mounted) return;
    setState(() => _manuallyPlacedKeys.add(_legKey(result)));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${result.symbol} recorded as placed in $_brokerLabel.'),
        backgroundColor: Colors.green.shade700,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Status poll
  // ---------------------------------------------------------------------------

  bool get _isSdkPublisher =>
      widget.sdkResult != null &&
      _effectiveBrokerName.toLowerCase() == 'zerodha' &&
      results.any((row) => row.publisherTag?.isNotEmpty == true);

  bool get _hasUnsettledSdkOrders =>
      results.any((row) => !row.isSuccess && !row.isFailed);

  List<Map<String, dynamic>> get _sdkPublisherLegs => [
    for (final row in results)
      if (row.publisherTag?.isNotEmpty == true)
        {
          'publisherTag': row.publisherTag,
          'symbol': row.symbol,
          'transactionType': row.transactionType.toUpperCase(),
          'quantity': row.quantity,
        },
  ];

  void _scheduleSdkStatusPoll(Duration delay) {
    _sdkStatusPollTimer?.cancel();
    if (!mounted || !_appResumed || !_hasUnsettledSdkOrders) return;
    _sdkStatusPollTimer = Timer(delay, _pollSdkPublisherStatus);
  }

  /// AlphaB2B's Publisher path checks Zerodha by exact order tag. Keep doing
  /// that while this page is visible; the one-shot portfolio snapshot can be
  /// stale and must never be used to infer a fill from a matching symbol.
  Future<void> _pollSdkPublisherStatus() async {
    if (!mounted || !_appResumed || _sdkStatusPollInFlight) return;
    _sdkStatusPollInFlight = true;
    var retryDelay = _sdkStatusPollInterval;
    try {
      final sdk = AqSdkScope.of(context);
      if (!sdk.ready) {
        retryDelay = const Duration(seconds: 30);
      } else {
        final response = await sdk.client.getPublisherStatus(
          brokerName: 'Zerodha',
          legs: _sdkPublisherLegs,
        );
        final brokerOrders =
            (response['orders'] as List?)
                ?.whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList() ??
            const <Map<String, dynamic>>[];
        if (mounted && brokerOrders.isNotEmpty) {
          setState(() {
            results = mergePublisherBrokerStatuses(results, brokerOrders);
            completedCount = results.length;
            _refreshSellPendingMessage();
          });
        }
      }
    } catch (error) {
      // Broker or network failure is not evidence that an order failed.
      debugPrint('[ExecutionStatus] exact-tag Publisher poll failed: $error');
      retryDelay = const Duration(seconds: 30);
    } finally {
      _sdkStatusPollInFlight = false;
      if (mounted && _appResumed && _hasUnsettledSdkOrders) {
        _scheduleSdkStatusPoll(retryDelay);
      }
    }
  }

  void _scheduleStatusPoll() {
    _statusPollTimer?.cancel();
    _statusPollTimer = Timer(const Duration(seconds: 5), () async {
      if (!mounted) return;
      try {
        await AqApiService.instance.addToStatusCheckQueue(
          email: widget.email,
          modelName: _modelName,
          advisor: _advisor,
          broker: _effectiveBrokerName,
        );
        await Future.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        final response = await AqApiService.instance.getLatestUserPortfolio(
          email: widget.email,
          modelName: _modelName,
          broker: _effectiveBrokerName,
        );
        debugPrint(
          '[ExecutionStatus] _scheduleStatusPoll fetch status=${response.statusCode}',
        );
        if (response.statusCode == 200 && mounted) {
          final data = jsonDecode(response.body);
          _updateResultsFromPoll(data);
        } else {
          debugPrint(
            '[ExecutionStatus] _scheduleStatusPoll fetch failed: ${response.statusCode} body=${response.body}',
          );
        }
      } catch (e) {
        debugPrint('[ExecutionStatus] _scheduleStatusPoll error: $e');
      }
    });
  }

  void _updateResultsFromPoll(dynamic data) {
    final orderList = extractOrderStatusRows(data);

    debugPrint(
      '[ExecutionStatus] _updateResultsFromPoll: found ${orderList.length} orders',
    );

    if (orderList.isEmpty) return;

    // Rebuild results from poll data (matching rgx_app MPStatusModal approach).
    // The poll data from user-portfolio/latest is the authoritative source.
    final newResults = <OrderResult>[];
    for (final order in orderList) {
      if (order is! Map) continue;
      final map = Map<String, dynamic>.from(order);
      newResults.add(OrderResult.fromJson(map));
    }

    if (newResults.isNotEmpty) {
      debugPrint(
        '[ExecutionStatus] rebuilt ${newResults.length} results from poll '
        '(success=${newResults.where((r) => r.isSuccess).length}, '
        'failed=${newResults.where((r) => r.isFailed).length}, '
        'pending=${newResults.where((r) => !r.isSuccess && !r.isFailed).length})',
      );

      // Guard: don't overwrite current execution results with stale poll data.
      // If current results are ALL failed (e.g. "Market Closed"), but the poll
      // returns old successful results from a previous execution, skip the update.
      final currentAllFailed =
          results.isNotEmpty && results.every((r) => r.isFailed);
      final pollAllSuccess = newResults.every((r) => r.isSuccess);
      if (currentAllFailed && pollAllSuccess) {
        debugPrint(
          '[ExecutionStatus] Skipping poll update — current execution failed, '
          'poll returned stale success data from previous execution',
        );
      } else {
        results =
            widget.sdkResult != null &&
                _effectiveBrokerName.toLowerCase() == 'zerodha'
            ? mergePublisherOrderResults(results, newResults)
            : mergeExecutionPollResults(results, newResults);
        completedCount = results.length;
      }
    }

    _refreshSellPendingMessage();
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Order execution
  // ---------------------------------------------------------------------------

  Future<void> _executeOrders() async {
    setState(() {
      _state = 'executing';
      hasError = false;
      isBrokerError = false;
      _recomputeRequired = false;
      errorMessage = null;
      results.clear();
      completedCount = 0;
    });

    List<OrderResult> orderResults;
    try {
      orderResults = await OrderExecutionService.instance.executeOrders(
        orders: widget.orders,
        email: widget.email,
        modelName: _modelName,
        modelId: _modelId,
        advisor: _advisor,
        caPendingInfo: widget.caPendingInfo,
        frozenUniqueId: widget.frozenUniqueId,
        planId: widget.frozenPlanId,
        planVersion: widget.frozenPlanVersion,
        onOrderUpdate: (completed, total, latest) {
          if (!mounted) return;
          setState(() {
            completedCount = completed;
            final idx = results.indexWhere((r) => r.symbol == latest.symbol);
            if (idx >= 0) {
              results[idx] = latest;
            } else {
              results.add(latest);
            }
          });
        },
      );
    } on RecomputeRequiredException catch (e) {
      debugPrint(
        '[ExecutionStatus] recompute required: ${e.message} (code=${e.code})',
      );
      if (!mounted) return;
      setState(() {
        _state = 'error';
        hasError = true;
        isBrokerError = false;
        _recomputeRequired = true;
        errorMessage = e.message;
      });
      return;
    } on ZerodhaBasketRequiredException catch (e) {
      debugPrint(
        '[ExecutionStatus:Zerodha] blocked legacy Publisher handoff (${e.batches.length} batches)',
      );
      if (!mounted) return;
      setState(() {
        _state = 'error';
        hasError = true;
        isBrokerError = false;
        _recomputeRequired = true;
        errorMessage =
            'This Zerodha rebalance needs a fresh protected review. Return to the portfolio and calculate again; no Kite basket was opened.';
      });
      return;
    } on FyersBasketRequiredException catch (e) {
      // Fyers WebView basket flow — matching web's Fyers Publisher SDK
      _fyersStockDetails = e.stockDetails;
      _fyersBatches = e.batches;
      _currentBatchIndex = 0;
      _setupFyersWebView(e.clientId, e.batches.first);
      return;
    } catch (e) {
      final errStr = e.toString();
      final brokerErr =
          errStr.contains('No connected broker') ||
          errStr.contains('No credentials found') ||
          errStr.contains('broker credentials') ||
          errStr.contains('session expired') ||
          errStr.contains('token expired') ||
          errStr.contains('Invalid token') ||
          errStr.contains('authentication') ||
          errStr.contains('unauthorized') ||
          errStr.contains('Please reconnect') ||
          errStr.contains('401');

      // Parse order errors from exception if available
      // (matching alphab2b UpdateRebalanceModal.js orderErrors capture)
      _parseOrderErrors(e);

      setState(() {
        _state = 'error';
        hasError = true;
        isBrokerError = brokerErr;
        errorMessage = brokerErr
            ? 'Broker session expired or not connected. Please reconnect your broker.'
            : errStr;
      });
      return;
    }

    // Matching web UpdateRebalanceModal.js: for normal (non-publisher) execution,
    // do NOT explicitly call update/subscriber-execution — the process-trade
    // backend handles status updates internally. Only enroll in status-check-queue
    // so the async poller can reconcile orders from the broker's order book.
    // (Publisher flows — Zerodha/Fyers — still call _updateExecutionStatus directly.)
    final brokerName = _effectiveBrokerName;

    try {
      await AqApiService.instance.addToStatusCheckQueue(
        email: widget.email,
        modelName: _modelName,
        advisor: _advisor,
        broker: brokerName,
      );
    } catch (e) {
      debugPrint('[ExecutionStatus] addToStatusCheckQueue failed: $e');
    }

    CacheService.instance.invalidatePortfolioData(widget.email, _modelName);

    // Extract per-order errors from failed results
    final failedResults = orderResults.where((r) => r.isFailed).toList();
    if (failedResults.isNotEmpty) {
      _orderErrors = failedResults
          .map(
            (r) => <String, dynamic>{
              'symbol': r.symbol,
              'transactionType': r.transactionType,
              'quantity': r.quantity,
              'message': r.message ?? 'Order rejected',
              'orderStatus': r.status,
            },
          )
          .toList();
    }

    if (mounted) {
      setState(() {
        _state = 'done';
        results = orderResults;
      });

      // Post-execution DDPI/EDIS check for rejected sell orders
      await _checkRejectedSellsForEdis(orderResults);

      if (_hasPendingOrPartialOrders || _failedCount > 0) {
        _scheduleStatusPoll();
      }
    }
  }

  /// Post-execution recovery normally follows the backend's stable
  /// classification. Portal-authorized brokers also retain the AlphaB2B
  /// fallback: every expected SELL failed with zero fill and no contradictory
  /// classification. Their APIs cannot reliably pre-check eDIS and ICICI can
  /// return only the generic enum FAILURE.
  Future<void> _checkRejectedSellsForEdis(
    List<OrderResult> orderResults,
  ) async {
    if (_sellAuthRecoveryShown) return;
    final classifiedRejectedSells = orderResults
        .where(
          (r) =>
              (r.isFailed || r.isPartial) &&
              r.remainingQuantity > 0 &&
              r.isSellAuthorizationFailure &&
              r.transactionType.toUpperCase() == 'SELL',
        )
        .toList();

    final expectedSellCount = widget.orders
        .where(
          (o) =>
              (o['transactionType'] ?? '').toString().toUpperCase() == 'SELL',
        )
        .length;
    if (expectedSellCount == 0) return;

    final portalFallback = shouldRecoverPortalSellAuthorization(
      brokerName: _effectiveBrokerName,
      expectedSellCount: expectedSellCount,
      results: orderResults,
    );
    final rejectedSells = portalFallback
        ? orderResults
              .where(
                (row) =>
                    row.transactionType.toUpperCase() == 'SELL' &&
                    row.isFailed &&
                    row.effectiveFilledQuantity == 0,
              )
              .toList()
        : classifiedRejectedSells;

    if (rejectedSells.isEmpty) return;

    debugPrint(
      '[ExecutionStatus] ${rejectedSells.length} sell order(s) need EDIS/DDPI recovery (portalFallback=$portalFallback)',
    );
    // Get the connected broker info
    final brokerName = _effectiveBrokerName;
    if (brokerName.isEmpty || brokerName == 'DummyBroker') return;

    try {
      final brokerResp = await AqApiService.instance.getConnectedBrokers(
        widget.email,
      );
      if (brokerResp.statusCode != 200 || !mounted) return;

      final brokerData = jsonDecode(brokerResp.body);
      final connections = BrokerConnection.parseApiResponse(brokerData);
      final broker = connections
          .where(
            (b) =>
                b.broker.toLowerCase() == brokerName.toLowerCase() &&
                b.isEffectivelyConnected,
          )
          .firstOrNull;

      if (broker == null || !mounted) return;
      _sellAuthRecoveryShown = true;

      // Collect sell order details for EDIS flow
      final sellOrderDetails = widget.orders
          .where(
            (o) =>
                (o['transactionType'] ?? '').toString().toUpperCase() == 'SELL',
          )
          .toList();

      final edisResult = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => DdpiAuthPage(
            broker: broker,
            sellOrders: sellOrderDetails,
            email: widget.email,
            postFailure: true,
            failedSellOrders: [
              for (final result in rejectedSells)
                {
                  'symbol': result.symbol,
                  'quantity': result.remainingQuantity,
                  'filledQuantity': result.effectiveFilledQuantity,
                  'message': result.message,
                },
            ],
          ),
        ),
      );

      if (edisResult == true && mounted) {
        // AlphaB2B parity: refresh through a new protected calculation/review.
        // The first dispatch consumed its frozen plan even though the broker
        // rejected every SELL; blindly calling _retryFailed with that plan
        // correctly 409s as PLAN_ALREADY_CONSUMED. A fresh review mints a new
        // plan and retains sell-first / dependent-BUY withholding guarantees.
        debugPrint(
          '[ExecutionStatus] EDIS auth complete — opening fresh retry review',
        );
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RebalanceReviewPage(
              portfolio: widget.portfolio,
              email: widget.email,
              brokerConnection: broker,
              priorOrderResults: [for (final row in results) row.toApiJson()],
              afterSellAuthorization: true,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[ExecutionStatus] Post-execution EDIS check error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Shared execution status update (used by BOTH publisher & non-publisher flows)
  // ---------------------------------------------------------------------------

  /// Determine execution status from order results and update the backend.
  /// Matches prod's execution status logic:
  ///   - ALL success → 'executed'
  ///   - SOME success → 'partial'
  ///   - NO success, SOME pending → 'pending'
  ///   - NO success, NO pending (all failed) → 'toExecute'
  /// Then:
  ///   1. PUT /rebalance/update/subscriber-execution
  ///   2. POST /rebalance/add-user/status-check-queue (always)
  Future<void> _updateExecutionStatus(
    List<OrderResult> orderResults,
    String broker,
  ) async {
    final successCount = orderResults.where((r) => r.isSuccess).length;
    final pendingCount = orderResults
        .where((r) => !r.isSuccess && !r.isFailed)
        .length;
    String execStatus;
    if (successCount == orderResults.length && orderResults.isNotEmpty) {
      execStatus = 'executed';
    } else if (successCount > 0) {
      execStatus = 'partial';
    } else if (pendingCount > 0) {
      execStatus = 'pending';
    } else {
      execStatus = 'toExecute';
    }
    debugPrint(
      '[ExecutionStatus] _updateExecutionStatus: $execStatus (success=$successCount, pending=$pendingCount, failed=${orderResults.length - successCount - pendingCount}, total=${orderResults.length}, broker=$broker)',
    );

    try {
      await AqApiService.instance.updateSubscriberExecution(
        email: widget.email,
        modelName: _modelName,
        advisor: _advisor,
        broker: broker,
        executionStatus: execStatus,
      );
    } catch (e) {
      debugPrint('[ExecutionStatus] updateSubscriberExecution failed: $e');
    }

    try {
      await AqApiService.instance.addToStatusCheckQueue(
        email: widget.email,
        modelName: _modelName,
        advisor: _advisor,
        broker: broker,
      );
    } catch (e) {
      debugPrint('[ExecutionStatus] addToStatusCheckQueue failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Order book polling fallback (matching prod UpdateRebalanceModal.js)
  // ---------------------------------------------------------------------------

  void _stopOrderPolling() {
    _orderPollingTimer?.cancel();
    _orderPollingTimer = null;
    _orderPollingTimeout?.cancel();
    _orderPollingTimeout = null;
  }

  /// Start polling the broker order book after the Kite basket WebView opens.
  /// Captures baseline orders, then polls every 5s for new matching orders.
  Future<void> _startOrderPolling(
    List<Map<String, dynamic>> stockDetails,
  ) async {
    final broker = OrderExecutionService.instance.lastUsedBrokerName.isNotEmpty
        ? OrderExecutionService.instance.lastUsedBrokerName
        : 'Zerodha';

    // 1. Capture baseline order book
    final baseline = await AqApiService.instance.fetchOrderBook(
      broker,
      widget.email,
    );
    _baselineOrderIds = baseline
        .map((o) => (o['orderId'] ?? o['order_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    debugPrint(
      '[OrderPolling] Baseline: ${_baselineOrderIds.length} existing orders',
    );

    // 2. Build expected symbols set (normalised, lowercase, no -EQ/-BE suffix)
    final expectedSymbols = stockDetails
        .map(
          (s) => (s['tradingSymbol'] ?? s['symbol'] ?? '')
              .toString()
              .toLowerCase()
              .replaceAll(RegExp(r'-eq$|-be$', caseSensitive: false), ''),
        )
        .where((s) => s.isNotEmpty)
        .toSet();

    // 3. Poll every 5 seconds
    _orderPollingTimer = Timer.periodic(
      const Duration(milliseconds: _pollIntervalMs),
      (_) async {
        if (_publisherProcessed || !mounted) {
          _stopOrderPolling();
          return;
        }

        final current = await AqApiService.instance.fetchOrderBook(
          broker,
          widget.email,
        );
        final newOrders = current.where((o) {
          final id = (o['orderId'] ?? o['order_id'] ?? '').toString();
          return id.isNotEmpty && !_baselineOrderIds.contains(id);
        }).toList();

        if (newOrders.isEmpty) return;

        // Check if any new orders match our expected stocks
        final matchingOrders = newOrders.where((o) {
          final sym =
              (o['tradingsymbol'] ?? o['symbol'] ?? o['tradingSymbol'] ?? '')
                  .toString()
                  .toLowerCase()
                  .replaceAll(RegExp(r'-eq$|-be$', caseSensitive: false), '');
          return expectedSymbols.contains(sym);
        }).toList();

        if (matchingOrders.isNotEmpty && !_publisherProcessed) {
          debugPrint(
            '[OrderPolling] Detected ${matchingOrders.length} new matching orders — triggering post-order flow',
          );
          _stopOrderPolling();
          // Call handler directly — it will set _publisherProcessed itself
          _handleZerodhaBasketSuccess();
        }
      },
    );

    // 4. Timeout after 4 minutes
    _orderPollingTimeout = Timer(
      const Duration(milliseconds: _pollTimeoutMs),
      () {
        if (_orderPollingTimer != null && !_publisherProcessed && mounted) {
          debugPrint('[OrderPolling] Timed out after 4 minutes');
          _stopOrderPolling();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'No new orders were detected. It seems the order was not placed in the broker window. Please try again.',
              ),
              backgroundColor: Colors.amber.shade700,
              duration: const Duration(seconds: 10),
            ),
          );
          if (mounted) {
            setState(() {
              _state = 'error';
              hasError = true;
              errorMessage = 'No orders detected from Kite. Please try again.';
            });
          }
        }
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Zerodha WebView Basket Flow
  // ---------------------------------------------------------------------------

  void _setupZerodhaWebView(
    String apiKey,
    List<Map<String, dynamic>> basketItems,
  ) {
    // Reset dedup flag for this execution attempt
    _publisherProcessed = false;

    final basketJson = jsonEncode(basketItems);
    final html =
        '''
<html>
<body>
<form id="zerodhaForm" method="POST" action="https://kite.zerodha.com/connect/basket">
  <input type="hidden" name="api_key" value="$apiKey" />
  <input type="hidden" name="data" value='$basketJson' />
  <input type="hidden" name="redirect_params" value="test=true" />
</form>
<script>document.getElementById('zerodhaForm').submit();</script>
</body>
</html>
''';

    _zerodhaWebController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_isZerodhaSuccessUrl(request.url)) {
              _handleZerodhaBasketSuccess();
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (url) {
            if (_isZerodhaSuccessUrl(url)) {
              _handleZerodhaBasketSuccess();
            }
          },
          onWebResourceError: (error) {
            if (error.url != null && _isZerodhaSuccessUrl(error.url!)) {
              _handleZerodhaBasketSuccess();
            }
          },
        ),
      )
      ..loadHtmlString(html);

    setState(() => _state = 'zerodha_webview');

    // Start order book polling as fallback (matching prod UpdateRebalanceModal.js).
    // If the Kite redirect fires first, _handleZerodhaBasketSuccess sets
    // _publisherProcessed=true and stops polling. If it doesn't, polling
    // detects new orders and triggers the same flow.
    debugPrint(
      '[OrderPolling] Kite basket WebView opened — starting order book polling',
    );
    _startOrderPolling(_zerodhaStockDetails ?? widget.orders);
  }

  bool _isZerodhaSuccessUrl(String url) {
    final advisorSubdomain = AqApiService.instance.advisorSubdomain;
    return url.contains('success') ||
        url.contains('completed') ||
        url.contains('status=success') ||
        url.contains('broker-callback') ||
        url.contains('callback_url') ||
        url.contains('postback') ||
        url.contains('connect/finish') ||
        (advisorSubdomain.isNotEmpty && url.contains(advisorSubdomain));
  }

  /// Returns the stock details for the current Zerodha batch.
  List<Map<String, dynamic>> _currentBatchStockDetails() {
    if (_zerodhaStockDetailsBatches != null &&
        _currentBatchIndex < _zerodhaStockDetailsBatches!.length) {
      return _zerodhaStockDetailsBatches![_currentBatchIndex];
    }
    return _zerodhaStockDetails ?? [];
  }

  Future<void> _handleZerodhaBasketSuccess() async {
    // Dedup: prevent double-processing if both callback AND polling fire
    if (_state == 'recording') return;
    _publisherProcessed = true;
    _stopOrderPolling();
    setState(() => _state = 'recording');

    final batchNum = _currentBatchIndex + 1;
    final totalBatches = _zerodhaBatches?.length ?? 1;
    debugPrint(
      '[ExecutionStatus:Zerodha] Recording batch $batchNum/$totalBatches',
    );

    final uniqueId =
        '${_modelId}_${DateTime.now().millisecondsSinceEpoch}_${widget.email}';

    // ── Step 1: Record publisher orders for CURRENT BATCH only ──
    // POST /zerodha/publisher/record-orders → backend fetches actual order
    // statuses from Kite order book, matches them, returns results.
    final batchStockDetails = _currentBatchStockDetails();
    try {
      final recordResp = await AqApiService.instance.recordZerodhaOrders(
        stockDetails: batchStockDetails,
        email: widget.email,
        modelId: _modelId,
        modelName: _modelName,
        advisor: _advisor,
        uniqueId: uniqueId,
      );

      debugPrint(
        '[ExecutionStatus:Zerodha] record-orders status=${recordResp.statusCode}',
      );

      if (recordResp.statusCode == 200) {
        final data = jsonDecode(recordResp.body);
        final innerData = data['data'];
        final orderData =
            data['tradeDetails'] ??
            data['response'] ??
            data['order_results'] ??
            data['results'] ??
            data['trade_details'] ??
            (innerData is List ? innerData : null) ??
            (innerData is Map
                ? (innerData['tradeDetails'] ??
                      innerData['order_results'] ??
                      innerData['results'] ??
                      [])
                : []);
        if (orderData is List && orderData.isNotEmpty) {
          for (int i = 0; i < orderData.length; i++) {
            results.add(
              OrderResult.fromJson(
                orderData[i] is Map
                    ? Map<String, dynamic>.from(orderData[i])
                    : {},
              ),
            );
          }
        } else {
          // No order data in response — create pending entries for this batch
          _addPendingResultsForOrders(
            batchStockDetails,
            'Order submitted via Zerodha Kite — awaiting confirmation',
          );
        }
      } else {
        // API returned non-200 — create pending entries for this batch
        _addPendingResultsForOrders(
          batchStockDetails,
          'Basket submitted to Zerodha Kite — check Kite app for status',
        );
      }
    } catch (e) {
      debugPrint('[ExecutionStatus:Zerodha] record-orders API failed: $e');
      for (final stock in batchStockDetails) {
        results.add(
          OrderResult(
            symbol: stock['tradingSymbol'] ?? stock['symbol'] ?? '',
            transactionType: stock['transactionType'] ?? 'BUY',
            quantity: (stock['quantity'] ?? 0) is int
                ? stock['quantity'] as int
                : int.tryParse(stock['quantity'].toString()) ?? 0,
            status: 'pending',
            message:
                'Order sent via Zerodha. Please check your Kite app for actual status.',
          ),
        );
      }

      // Matching prod: even on error, mark as "pending" so async poller checks
      try {
        await AqApiService.instance.updateSubscriberExecution(
          email: widget.email,
          modelName: _modelName,
          advisor: _advisor,
          broker: 'Zerodha',
          executionStatus: 'pending',
        );
      } catch (_) {}
    }

    // ── Check if more batches remain ──
    _currentBatchIndex++;
    if (_zerodhaBatches != null &&
        _currentBatchIndex < _zerodhaBatches!.length) {
      debugPrint(
        '[ExecutionStatus:Zerodha] Showing next batch ${_currentBatchIndex + 1}/$totalBatches',
      );
      // Reset dedup flags and show next batch WebView
      _publisherProcessed = false;
      _setupZerodhaWebView(
        _zerodhaApiKey!,
        _zerodhaBatches![_currentBatchIndex],
      );
      return;
    }

    // ── All batches done — finalize ──

    // ── Step 2: Sync user portfolio ──
    try {
      await AqApiService.instance.syncZerodhaUserPortfolio(email: widget.email);
      debugPrint('[ExecutionStatus:Zerodha] user-portfolio sync success');
    } catch (e) {
      debugPrint('[ExecutionStatus:Zerodha] user-portfolio sync failed: $e');
    }

    // ── Step 3: Determine & update execution status + enqueue status check ──
    // Uses shared method (same logic for both Zerodha and non-publisher brokers)
    await _updateExecutionStatus(results, 'Zerodha');

    // ── Step 4: Record order results in model_portfolio_user ──
    // (matching prod POST /rebalance/record-publisher-results)
    try {
      if (_modelId.isNotEmpty) {
        final orderResultsJson = results.map((r) => r.toApiJson()).toList();
        await AqApiService.instance.recordPublisherResults(
          modelName: _modelName,
          modelId: _modelId,
          uniqueId: uniqueId,
          advisor: _advisor,
          orderResults: orderResultsJson,
          email: widget.email,
          broker: 'Zerodha',
        );
        debugPrint('[ExecutionStatus:Zerodha] recordPublisherResults success');
      }
    } catch (e) {
      debugPrint('[ExecutionStatus:Zerodha] recordPublisherResults failed: $e');
    }

    // ── Step 5: Show results (matching prod setOpenSucessModal) ──
    CacheService.instance.invalidatePortfolioData(widget.email, _modelName);

    if (mounted) {
      setState(() {
        _state = 'done';
        completedCount = widget.orders.length;
      });
      _scheduleStatusPoll();
    }
  }

  // ---------------------------------------------------------------------------
  // Fyers WebView basket flow
  // ---------------------------------------------------------------------------

  /// Set up Fyers Publisher SDK WebView — loads the Fyers API Connect JS
  /// inside a WebView and invokes it with basket items.
  ///
  /// Matching web's brokerPublisher.js createPublisherInstance for Fyers:
  /// Uses `new Fyers(apiKey)` + `.add()` + `.finished()` + `.connect()`.
  ///
  /// Key fix: Overrides `window.open` BEFORE SDK loads because the SDK
  /// creates a popup via window.open — Flutter WebView blocks popups.
  /// The override navigates in-place instead.
  void _setupFyersWebView(
    String clientId,
    List<Map<String, dynamic>> basketItems,
  ) {
    _publisherProcessed = false;

    final basketJson = jsonEncode(basketItems);
    final html =
        '''
<html>
<head>
<script>
  // Override window.open BEFORE SDK loads — WebView blocks popups.
  // Fyers SDK has exactly 1 window.open call; we redirect in-place.
  window.open = function(url, target, features) {
    window.location.href = url;
    return window;
  };
  // Intercept postMessage from SDK (backup callback mechanism)
  window.addEventListener('message', function(event) {
    if (event.data && typeof event.data === 'object') {
      window.location.href = 'https://fyers-callback/status=success&data=' +
        encodeURIComponent(JSON.stringify(event.data));
    }
  });
</script>
<script src="https://api-connect-docs.fyers.in/fyers-lib.js"></script>
</head>
<body>
<div id="fyers-widget"></div>
<script>
  try {
    // Match web brokerPublisher.js: new Fyers(apiKey) + .add() + .finished() + .connect()
    var fyers = new window.Fyers("$clientId");
    var basket = $basketJson;
    for (var i = 0; i < basket.length; i++) {
      fyers.add(basket[i]);
    }
    fyers.finished(function(response) {
      window.location.href = 'https://fyers-callback/status=success&data=' +
        encodeURIComponent(JSON.stringify(response));
    });
    fyers.connect();
  } catch(e) {
    window.location.href = 'https://fyers-callback/status=error&message=' +
      encodeURIComponent(e.toString());
  }
</script>
</body>
</html>
''';

    _fyersWebController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (request.url.contains('fyers-callback')) {
              _handleFyersBasketSuccess();
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (url) {
            if (url.contains('fyers-callback') ||
                url.contains('status=success')) {
              _handleFyersBasketSuccess();
            }
          },
        ),
      )
      ..loadHtmlString(html);

    setState(() => _state = 'fyers_webview');

    // Start order book polling as fallback (same as Zerodha)
    debugPrint(
      '[OrderPolling] Fyers basket WebView opened — starting order book polling',
    );
    _startOrderPolling(_fyersStockDetails ?? widget.orders);
  }

  Future<void> _handleFyersBasketSuccess() async {
    if (_state == 'recording') return;
    _publisherProcessed = true;
    _stopOrderPolling();
    setState(() => _state = 'recording');

    // For Fyers, create pending results — actual status reconciled via poller
    for (final order in widget.orders) {
      results.add(
        OrderResult(
          symbol: order['symbol'] ?? order['tradingSymbol'] ?? '',
          transactionType: order['transactionType'] ?? 'BUY',
          quantity: order['quantity'] ?? 0,
          status: 'pending',
          message:
              'Order sent via Fyers. Please check your Fyers app for actual status.',
        ),
      );
    }

    await _updateExecutionStatus(results, 'Fyers');

    CacheService.instance.invalidatePortfolioData(widget.email, _modelName);

    if (mounted) {
      setState(() {
        _state = 'done';
        completedCount = widget.orders.length;
      });
      _scheduleStatusPoll();
    }
  }

  /// Helper: add pending result entries for a list of orders/stocks.
  void _addPendingResultsForOrders(
    List<Map<String, dynamic>> orders,
    String message,
  ) {
    for (final order in orders) {
      results.add(
        OrderResult(
          symbol: order['tradingSymbol'] ?? order['symbol'] ?? '',
          transactionType: order['transactionType'] ?? 'BUY',
          quantity: (order['quantity'] ?? 0) is int
              ? order['quantity'] as int
              : int.tryParse(order['quantity'].toString()) ?? 0,
          price: (order['price'] as num?)?.toDouble(),
          status: 'pending',
          message: message,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Retry failed orders
  // ---------------------------------------------------------------------------

  /// Show MPStatusModal for viewing/editing/confirming orders
  /// (matching alphab2b MPStatusModal.js)
  Future<void> _showMPStatusModal(String mode) async {
    final brokerName = _effectiveBrokerName;

    // Build stock data from current results
    final stockData = results
        .map(
          (r) => <String, dynamic>{
            'symbol': r.symbol,
            'transactionType': r.transactionType,
            'quantity': r.quantity,
            'filledShares': r.effectiveFilledQuantity,
            'unfilledShares': r.remainingQuantity,
            'averagePrice': r.price ?? 0,
            'averageEntryPrice': r.price ?? 0,
            'exchange': r.exchange ?? 'NSE',
            'orderStatus': r.status.toUpperCase(),
            'orderId': r.orderId ?? '',
          },
        )
        .toList();

    final result = await MPStatusModal.show(
      context,
      email: widget.email,
      modelName: _modelName,
      advisor: _advisor,
      broker: brokerName,
      stockData: stockData,
      mode: mode,
    );

    if (result != null && mounted) {
      // Update results to reflect manually confirmed orders.
      // MPStatusModal returns updated stock list — mark confirmed ones as success.
      final confirmedSymbols = <String>{};
      for (final stock in result) {
        if (stock is Map) {
          final status = (stock['orderStatus'] ?? '').toString().toLowerCase();
          if (status == 'complete' ||
              status == 'confirmed' ||
              status != 'failure' &&
                  status != 'failed' &&
                  status != 'rejected' &&
                  status != 'cancelled') {
            final sym = (stock['symbol'] ?? stock['tradingsymbol'] ?? '')
                .toString();
            if (sym.isNotEmpty) confirmedSymbols.add(sym.toUpperCase());
          }
        }
      }

      if (confirmedSymbols.isNotEmpty) {
        for (int i = 0; i < results.length; i++) {
          if (confirmedSymbols.contains(results[i].symbol.toUpperCase()) &&
              results[i].isFailed) {
            results[i] = OrderResult(
              symbol: results[i].symbol,
              transactionType: results[i].transactionType,
              quantity: results[i].quantity,
              filledQuantity: results[i].quantity,
              unfilledQuantity: 0,
              price: results[i].price,
              exchange: results[i].exchange,
              status: 'success',
              message: 'Confirmed manually',
              orderId: results[i].orderId,
            );
          }
        }
      }

      setState(() {});
    }
  }

  /// Parse order errors from an exception (matching alphab2b orderErrors/fundsRequired)
  void _parseOrderErrors(dynamic e) {
    try {
      final errStr = e.toString();
      // Try to extract JSON from error string
      final jsonStart = errStr.indexOf('{');
      final jsonEnd = errStr.lastIndexOf('}');
      if (jsonStart >= 0 && jsonEnd > jsonStart) {
        final jsonStr = errStr.substring(jsonStart, jsonEnd + 1);
        final data = jsonDecode(jsonStr);
        if (data['orderErrors'] is List) {
          _orderErrors = (data['orderErrors'] as List)
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (data['fundsRequired'] != null) {
          _fundsRequired = (data['fundsRequired'] as num).toDouble();
        }
      }
    } catch (_) {
      // Not JSON-parseable, ignore
    }
  }

  /// Show detailed order error modal
  /// (matching alphab2b UpdateRebalanceModal.js showOrderErrorModal)
  Future<void> _showOrderErrorModal() async {
    await showAppSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.75,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Title
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Colors.red.shade600,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    "Order Errors",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            if (errorMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  errorMessage!,
                  style: TextStyle(fontSize: 13, color: Colors.red.shade700),
                ),
              ),
            // Funds required
            if (_fundsRequired != null)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet,
                      color: Colors.amber.shade700,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Funds Required",
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.amber.shade800,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            "\u20B9${NumberFormat('#,##,###.##').format(_fundsRequired)}",
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            // Order errors list
            if (_orderErrors.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  itemCount: _orderErrors.length,
                  itemBuilder: (ctx, i) {
                    final err = _orderErrors[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade100),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (err['transactionType'] ?? 'BUY')
                                          .toString()
                                          .toUpperCase() ==
                                      'BUY'
                                  ? Colors.green.shade100
                                  : Colors.red.shade100,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              (err['transactionType'] ?? 'BUY')
                                  .toString()
                                  .toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color:
                                    (err['transactionType'] ?? 'BUY')
                                            .toString()
                                            .toUpperCase() ==
                                        'BUY'
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  err['symbol']?.toString() ??
                                      err['tradingSymbol']?.toString() ??
                                      '',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (err['message'] != null ||
                                    err['error'] != null)
                                  Text(
                                    (err['message'] ?? err['error']).toString(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.red.shade700,
                                      height: 1.3,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (err['quantity'] != null)
                            Text(
                              "Qty: ${err['quantity']}",
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  "No detailed error information available.",
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ),
            // Close button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 46,
                ),
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade600,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    "Close",
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _retryFailed() async {
    final failedOrders = <Map<String, dynamic>>[];
    final retrySourceResults = <OrderResult>[];
    final usedOrderIndexes = <int>{};
    for (final result in results) {
      if (!(result.isFailed || result.isPartial) ||
          result.remainingQuantity <= 0 ||
          _manuallyPlacedKeys.contains(_legKey(result))) {
        continue;
      }
      final resultSymbol = result.symbol.trim().toUpperCase();
      final resultSide = result.transactionType.trim().toUpperCase();
      var orderIndex = -1;
      for (var index = 0; index < widget.orders.length; index++) {
        if (usedOrderIndexes.contains(index)) continue;
        final order = widget.orders[index];
        final orderSymbol = (order['symbol'] ?? order['tradingSymbol'] ?? '')
            .toString()
            .trim()
            .toUpperCase();
        final orderSide = (order['transactionType'] ?? order['type'] ?? '')
            .toString()
            .trim()
            .toUpperCase();
        if (orderSymbol == resultSymbol && orderSide == resultSide) {
          orderIndex = index;
          break;
        }
      }
      if (orderIndex < 0) continue;
      usedOrderIndexes.add(orderIndex);
      failedOrders.add({
        ...widget.orders[orderIndex],
        'quantity': result.remainingQuantity,
      });
      retrySourceResults.add(result);
    }

    if (failedOrders.isEmpty) return;

    setState(() {
      _state = 'executing';
      _recomputeRequired = false;
      completedCount = 0;
    });

    try {
      final retryResults = await OrderExecutionService.instance.executeOrders(
        orders: failedOrders,
        email: widget.email,
        modelName: _modelName,
        modelId: _modelId,
        advisor: _advisor,
        // Rebalance plan freeze: same frozen fields as the initial attempt.
        // If the plan was already consumed by that attempt (or the
        // rebalance drifted meanwhile), ccxt correctly 409s here rather
        // than letting a blind retry re-execute or double-submit — the
        // catch below routes that the same way as the initial attempt.
        frozenUniqueId: widget.frozenUniqueId,
        planId: widget.frozenPlanId,
        planVersion: widget.frozenPlanVersion,
        onOrderUpdate: (completed, total, latest) {
          if (!mounted) return;
          setState(() => completedCount = completed);
        },
      );

      for (int retryIndex = 0; retryIndex < retryResults.length; retryIndex++) {
        final retry = retryResults[retryIndex];
        final previous = retrySourceResults[retryIndex];
        final idx = results.indexOf(previous);
        if (idx >= 0) {
          results[idx] = mergeRetryOrderResult(previous, retry);
        }
      }

      setState(() => _state = 'done');
    } on RecomputeRequiredException catch (e) {
      debugPrint(
        '[ExecutionStatus] retry recompute required: ${e.message} (code=${e.code})',
      );
      if (!mounted) return;
      setState(() {
        _state = 'error';
        hasError = true;
        isBrokerError = false;
        _recomputeRequired = true;
        errorMessage = e.message;
      });
    } on ZerodhaBasketRequiredException catch (e) {
      debugPrint(
        '[ExecutionStatus:Zerodha] blocked legacy retry (${e.batches.length} batches)',
      );
      if (!mounted) return;
      setState(() {
        _state = 'error';
        hasError = true;
        _recomputeRequired = true;
        errorMessage =
            'Repair must use a fresh broker-verified plan. Return to the portfolio and choose Repair again; no Kite basket was opened.';
      });
    } catch (e) {
      setState(() {
        _state = 'error';
        errorMessage = e.toString();
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Computed getters
  // ---------------------------------------------------------------------------

  int get _successCount => results.where((r) => r.isSuccess).length;
  int get _failedCount => results.where((r) => r.isFailed).length;
  int get _partialCount => results.where((r) => r.isPartial).length;
  int get _pendingCount => results.where((r) => r.status == 'pending').length;

  bool get _hasPendingOrPartialOrders {
    if (results.isEmpty) return false;
    return results.any(
      (r) =>
          r.status == 'partial' ||
          r.status == 'pending' ||
          (!r.isSuccess && !r.isFailed),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Zerodha WebView mode
    if (_state == 'zerodha_webview' && _zerodhaWebController != null) {
      return CustomScaffold(
        allowBackNavigation: true,
        displayActions: false,
        imageUrl: null,
        menu: (_zerodhaBatches != null && _zerodhaBatches!.length > 1)
            ? "Place Orders — Zerodha (${_currentBatchIndex + 1}/${_zerodhaBatches!.length})"
            : "Place Orders — Zerodha",
        child: Column(
          children: [
            Expanded(child: WebViewWidget(controller: _zerodhaWebController!)),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 50,
                  ),
                  child: ElevatedButton.icon(
                    onPressed: _handleZerodhaBasketSuccess,
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    label: const Text(
                      "I've completed placing orders",
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Fyers WebView mode
    if (_state == 'fyers_webview' && _fyersWebController != null) {
      return CustomScaffold(
        allowBackNavigation: true,
        displayActions: false,
        imageUrl: null,
        menu: "Place Orders — Fyers",
        child: Column(
          children: [
            Expanded(child: WebViewWidget(controller: _fyersWebController!)),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 50,
                  ),
                  child: ElevatedButton.icon(
                    onPressed: _handleFyersBasketSuccess,
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    label: const Text(
                      "I've completed placing orders",
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return CustomScaffold(
      allowBackNavigation: !executing && _state != 'done',
      displayActions: false,
      imageUrl: null,
      menu: "Trade Details",
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 100),
              children: [
                // Subtitle row matching RGX "All Trade Details"
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(
                    "All Trade Details",
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                ),

                // Status section (icon circle + title + subtitle)
                _statusSection(),

                // Info row: Placed On | Status | X of Y Executed + progress bar
                if (!executing && _state == 'done') _infoRow(),

                // Cautionary listing alert
                if (_hasCautionaryListingFailures && !executing)
                  _cautionaryListingAlert(),

                // Broker error message
                if (hasError && errorMessage != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.shade100),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          errorMessage!,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.red.shade700,
                          ),
                        ),
                        if (isBrokerError) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                final brokerName = OrderExecutionService
                                    .instance
                                    .lastUsedBrokerName;
                                final config = brokerName.isNotEmpty
                                    ? BrokerRegistry.getByName(brokerName)
                                    : null;

                                bool? result;
                                if (config != null &&
                                    config.authType == BrokerAuthType.oauth) {
                                  result = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => BrokerAuthPage(
                                        email: widget.email,
                                        brokerName: config.name,
                                      ),
                                    ),
                                  );
                                } else if (config != null) {
                                  result = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => BrokerCredentialPage(
                                        email: widget.email,
                                        brokerConfig: config,
                                      ),
                                    ),
                                  );
                                } else {
                                  final connection =
                                      await BrokerSelectionPage.show(
                                        context,
                                        email: widget.email,
                                      );
                                  result = connection != null;
                                }
                                if (result == true && mounted) {
                                  CacheService.instance.invalidate(
                                    'aq/user/brokers:${widget.email}',
                                  );
                                  setState(() {
                                    _state = 'executing';
                                    hasError = false;
                                    isBrokerError = false;
                                    errorMessage = null;
                                    results.clear();
                                    completedCount = 0;
                                  });
                                  _executeOrders();
                                }
                              },
                              icon: const Icon(Icons.refresh, size: 18),
                              label: const Text("Reconnect Broker"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.orange.shade700,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                // ── Confirm state: show pending order cards as preview ──
                if (_state == 'confirm')
                  ...widget.orders.map((o) => _confirmOrderCard(o)),

                // Order result cards (RGX style — full-width flat)
                if (_state != 'confirm') ...[
                  const SizedBox(height: 8),
                  ...results.map((r) => _orderResultCard(r)),
                  if (_heldBackLegs.isNotEmpty) _heldBackCard(),
                ],

                // Skeleton cards while executing
                if (executing)
                  ...List.generate(
                    widget.orders.length - results.length,
                    (i) => _pendingOrderCard(
                      widget.orders[results.length + i]['symbol'] ?? '',
                    ),
                  ),
              ],
            ),
          ),
          if (_state == 'confirm') _bottomActions(),
          if (!executing && _state == 'done') _bottomActions(),
          if (_state == 'error') _bottomActions(),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Status section — matches RGX icon circle + title + subtitle layout
  // ---------------------------------------------------------------------------

  Widget _statusSection() {
    // Confirmation state — show order summary before execution
    if (_state == 'confirm') {
      return _statusRow(
        icon: Icons.playlist_add_check_rounded,
        iconBgColor: const Color(0xFF1A237E),
        iconColor: Colors.white,
        title: "Review & Confirm Orders",
        subtitle:
            "${widget.orders.length} orders ready. Tap \"Place Order\" below to execute.",
      );
    }

    if (executing) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Color(0xFF1A237E),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                _state == 'recording'
                    ? "Recording Zerodha orders..."
                    : "Placing orders... ($completedCount/${widget.orders.length})",
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Rebalance plan freeze: dead plan_id (409 recompute) — distinct from a
    // real execution failure. No order was placed by ccxt in this case.
    if (hasError && _recomputeRequired) {
      return _statusRow(
        icon: Icons.refresh_rounded,
        iconBgColor: const Color(0xFF1A237E),
        iconColor: Colors.white,
        title: "Review Needed",
        subtitle:
            errorMessage ??
            "This rebalance is no longer current. Please review the latest "
                "recommendation and try again.",
      );
    }

    // Error, no results
    if (hasError && results.isEmpty) {
      return _statusRow(
        icon: Icons.cancel,
        iconBgColor: const Color(0xFFEF4639),
        iconColor: Colors.white,
        title: "Execution Failed",
        subtitle: errorMessage ?? "Please try again or reconnect your broker.",
      );
    }

    // No orders sent
    if (results.isEmpty) {
      return _statusRow(
        icon: Icons.cancel,
        iconBgColor: const Color(0xFFEF4639),
        iconColor: Colors.white,
        title: "No Orders Placed",
        subtitle:
            "No trades were sent to the broker. This may be because the rebalance returned no trades. Please go back and try again.",
      );
    }

    // All confirmed success
    if (_failedCount == 0 &&
        _successCount > 0 &&
        _successCount == results.length) {
      return _statusRow(
        icon: Icons.check,
        iconBgColor: const Color(0xFF29A400),
        iconColor: Colors.white,
        title: _isSdkPublisher
            ? "All Orders Filled"
            : "All Orders Placed Successfully",
        subtitle: "Please review the order details below.",
      );
    }

    // All failed
    if (_failedCount == results.length &&
        results.isNotEmpty &&
        !_hasCautionaryListingFailures) {
      final msg = results.first.message ?? '';
      return _statusRow(
        icon: Icons.cancel,
        iconBgColor: const Color(0xFFEF4639),
        iconColor: Colors.white,
        title: "Order Failed",
        subtitle: msg.isNotEmpty
            ? msg
            : "Your order could not be placed. Please contact your advisor.",
      );
    }

    // A partial fill is neither a full success nor a failure. Keep the exact
    // share count visible so the customer never retries the already-owned
    // portion.
    if (_partialCount > 0) {
      final filledShares = results.fold<int>(
        0,
        (sum, row) => sum + row.effectiveFilledQuantity,
      );
      final requestedShares = results.fold<int>(
        0,
        (sum, row) => sum + row.quantity,
      );
      return _statusRow(
        icon: Icons.timelapse_rounded,
        iconBgColor: const Color(0xFFFFCD28),
        iconColor: Colors.black,
        title: 'Some orders are partly filled',
        subtitle:
            '$filledShares of $requestedShares requested shares are filled. '
            'Review each row below; only the unfilled balance remains.',
      );
    }

    // Mixed full fills and working orders.
    if (_successCount > 0 && _pendingCount > 0) {
      final acceptedPending = results
          .where(
            (row) => row.status == 'pending' && row.orderId?.isNotEmpty == true,
          )
          .length;
      return _statusRow(
        icon: Icons.hourglass_top_rounded,
        iconBgColor: const Color(0xFFFFCD28),
        iconColor: Colors.black,
        title: '$_successCount of ${results.length} orders confirmed',
        subtitle: acceptedPending == _pendingCount
            ? '$_pendingCount order${_pendingCount == 1 ? '' : 's'} accepted by '
                  '$_effectiveBrokerName and still open. Do not place the basket again.'
            : '$_pendingCount order${_pendingCount == 1 ? '' : 's'} '
                  'still awaiting broker verification. Do not place the basket again.',
      );
    }

    if (_successCount > 0 &&
        _successCount < results.length &&
        !_hasCautionaryListingFailures) {
      return _statusRow(
        icon: Icons.warning_rounded,
        iconBgColor: const Color(0xFFFFCD28),
        iconColor: Colors.black,
        title: "Some orders are not placed",
        subtitle:
            "Please review the order details below and contact your advisor for next steps.",
      );
    }

    // An order id is positive acceptance evidence. OPEN is a working order,
    // not an unknown submission, so say exactly what the broker confirmed.
    final acceptedRows = results
        .where(
          (row) => row.status == 'pending' && row.orderId?.isNotEmpty == true,
        )
        .toList();
    if (acceptedRows.length == results.length && acceptedRows.isNotEmpty) {
      if (acceptedRows.length == 1) {
        final row = acceptedRows.single;
        final brokerStatus = (row.brokerStatus ?? 'OPEN').trim().toUpperCase();
        final price = row.price != null && row.price! > 0
            ? ' at ₹${row.price!.toStringAsFixed(2)}'
            : '';
        return _statusRow(
          icon: Icons.hourglass_top_rounded,
          iconBgColor: Colors.blueGrey,
          iconColor: Colors.white,
          title: 'Order accepted by $_effectiveBrokerName — $brokerStatus',
          subtitle:
              '${row.effectiveFilledQuantity} of ${row.quantity} filled$price. '
              'This order is live at the broker; do not place it again.',
        );
      }
      final filledShares = acceptedRows.fold<int>(
        0,
        (sum, row) => sum + row.effectiveFilledQuantity,
      );
      final requestedShares = acceptedRows.fold<int>(
        0,
        (sum, row) => sum + row.quantity,
      );
      return _statusRow(
        icon: Icons.hourglass_top_rounded,
        iconBgColor: Colors.blueGrey,
        iconColor: Colors.white,
        title: 'Orders accepted by $_effectiveBrokerName — OPEN',
        subtitle:
            '$filledShares of $requestedShares shares filled across '
            '${acceptedRows.length} working orders. Do not place them again.',
      );
    }

    // All pending / submitted without broker acceptance evidence.
    return _statusRow(
      icon: Icons.hourglass_top_rounded,
      iconBgColor: Colors.blueGrey,
      iconColor: Colors.white,
      title:
          _isSdkPublisher &&
              results.every((row) => row.orderId?.isNotEmpty == true)
          ? "Orders Accepted — Awaiting Fill"
          : "Orders Submitted — Awaiting Confirmation",
      subtitle: _isSdkPublisher
          ? "Zerodha order status refreshes automatically here. An open "
                "limit order may not fill immediately; do not place it again."
          : "Check back in a moment for the updated status.",
    );
  }

  Widget _statusRow({
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconBgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 24, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade700,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Info row — matches RGX: Placed On | Status | X of Y Executed + progress bar
  // ---------------------------------------------------------------------------

  Widget _infoRow() {
    final dateStr = DateFormat("d MMM yyyy").format(_executionDate);
    final total = results.length;
    final sc = _successCount;
    final allPendingAccepted =
        total > 0 &&
        _pendingCount == total &&
        results.every((row) => row.orderId?.isNotEmpty == true);
    final statusText = sc == total
        ? 'Placed'
        : (_partialCount > 0
              ? 'Partly Filled'
              : (sc > 0
                    ? 'Partially Placed'
                    : (_pendingCount == total
                          ? (allPendingAccepted ? 'Open' : 'Pending')
                          : 'Failed')));
    final successFraction = total > 0 ? sc / total : 0.0;
    final partialFraction = total > 0 ? _partialCount / total : 0.0;
    final failureFraction = total > 0 ? _failedCount / total : 0.0;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Colors.grey.shade200),
          bottom: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        children: [
          // Placed On
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Placed On",
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dateStr,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF464646),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 0.5, height: 36, color: Colors.grey.shade400),
          // Status
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Status",
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusText,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF464646),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 0.5, height: 36, color: Colors.grey.shade400),
          // X of Y Executed + segmented progress bar
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _partialCount > 0
                        ? "$sc filled · $_partialCount partial"
                        : "$sc of $total Executed",
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 5,
                      child: Row(
                        children: [
                          if (sc > 0)
                            Flexible(
                              flex: (successFraction * 100).round(),
                              child: Container(color: const Color(0xFF338D72)),
                            ),
                          if (_failedCount > 0)
                            Flexible(
                              flex: (failureFraction * 100).round(),
                              child: Container(color: const Color(0xFFEF344A)),
                            ),
                          if (_partialCount > 0)
                            Flexible(
                              flex: (partialFraction * 100).round(),
                              child: Container(color: const Color(0xFFFFB300)),
                            ),
                          if (sc == 0 &&
                              _failedCount == 0 &&
                              _partialCount == 0)
                            Flexible(
                              flex: 100,
                              child: Container(color: Colors.grey.shade300),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Order result card — matches RGX style
  // ---------------------------------------------------------------------------

  /// Return to Home and make its rebalance card re-read status now, so a
  /// failed/partial leg shows as Retry/Repair there (Tidi QA #16/#17).
  void _backToHome() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    requestRebalanceStatusRefresh();
  }

  List<HeldBackLeg> get _heldBackLegs => [
    for (final row in widget.heldBackLegs) HeldBackLeg.fromJson(row),
  ];

  Widget _heldBackCard() {
    final legs = _heldBackLegs;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Not placed yet: waiting for funds',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF92400E),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${describeHeldBackLegs(legs)} '
            '${legs.length == 1 ? 'was' : 'were'} held back because your '
            'broker did not yet have enough buying power. Check & Retry will '
            'offer ${legs.length == 1 ? 'it' : 'them'} once funds are '
            'available, including proceeds from today\'s sales.',
            style: const TextStyle(
              fontSize: 12,
              height: 1.45,
              color: Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderResultCard(OrderResult result) {
    final isSuccess = result.isSuccess;
    final isPending = result.status == 'pending';
    final isFailed = result.isFailed;
    final isPartial = result.isPartial;
    final isNotAttempted = result.isNotAttempted;

    final bgColor = isSuccess
        ? const Color(0xFFB6FF92) // green — confirmed placed
        : isNotAttempted
        ? const Color(0xFFF3F4F6) // grey — intentionally withheld
        : (isPending || isPartial
              ? const Color(
                  0xFFFFF9C4,
                ) // light yellow — submitted, awaiting confirmation
              : const Color(0xFFFFEBEB)); // light red — failed / rejected

    final failureReason = result.message ?? '';
    final dateStr = DateFormat("d MMM yyyy").format(_executionDate);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade300, width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Symbol + status badge + BUY/SELL pill
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      result.symbol,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.5,
                      ),
                    ),
                    if (isFailed ||
                        isPartial ||
                        (isPending && result.orderId?.isNotEmpty == true)) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isNotAttempted
                              ? const Color(0xFFE5E7EB)
                              : isPartial
                              ? const Color(0xFFFFF3CD)
                              : isPending
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          result.isAwaitingSell
                              ? 'WAITING FOR SELL'
                              : isNotAttempted
                              ? 'NOT ATTEMPTED'
                              : isPartial
                              ? 'PARTLY FILLED'
                              : isPending
                              ? (result.brokerStatus ?? 'OPEN').toUpperCase()
                              : (result.status.isNotEmpty
                                        ? result.status
                                        : 'REJECTED')
                                    .toUpperCase(),
                          style: TextStyle(
                            color: isNotAttempted
                                ? const Color(0xFF4B5563)
                                : isPartial
                                ? const Color(0xFF8A5A00)
                                : isPending
                                ? const Color(0xFF334155)
                                : const Color(0xFFDC2626),
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: result.transactionType.toUpperCase() == 'BUY'
                      ? const Color(0xFF29A400)
                      : const Color(0xFFFF2F2F),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  result.transactionType.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),

          if (result.carriedForward) ...[
            const SizedBox(height: 3),
            Text(
              'Placed in the earlier attempt · not ordered again',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: Colors.grey.shade700,
              ),
            ),
          ],

          // Row 2: requested and actually filled quantity
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                isPartial || (isPending && result.effectiveFilledQuantity > 0)
                    ? "Filled"
                    : "Qty.",
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w400,
                ),
              ),
              Text(
                isPartial || (isPending && result.effectiveFilledQuantity > 0)
                    ? " ${result.effectiveFilledQuantity} of ${result.quantity} · ${result.remainingQuantity} remaining"
                    : " ${result.quantity}",
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF15171A),
                ),
              ),
            ],
          ),

          // Row 3: Order type | Exchange + Date
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    "Ord. Type:",
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  Text(
                    " ${result.orderType ?? 'MARKET'} |",
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF15171A),
                    ),
                  ),
                  Text(
                    " ${result.exchange ?? 'NSE'}"
                    "${result.price != null && result.price! > 0 ? ' · ₹${result.price!.toStringAsFixed(2)}' : ''}",
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF15171A),
                    ),
                  ),
                ],
              ),
              Text(
                dateStr,
                style: const TextStyle(fontSize: 12, color: Color(0xFF4A4A4A)),
              ),
            ],
          ),

          // Rejection reason box (inline, matches RGX AlertCircle box)
          if (isFailed && failureReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isNotAttempted
                    ? const Color(0xFFF9FAFB)
                    : const Color(0xFFFEF2F2),
                border: Border.all(
                  color: isNotAttempted
                      ? const Color(0xFFD1D5DB)
                      : const Color(0xFFFECACA),
                ),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isNotAttempted
                        ? Icons.pause_circle_outline
                        : Icons.error_outline,
                    size: 14,
                    color: isNotAttempted
                        ? const Color(0xFF4B5563)
                        : const Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      failureReason,
                      style: TextStyle(
                        color: isNotAttempted
                            ? const Color(0xFF374151)
                            : const Color(0xFF991B1B),
                        fontSize: 11,
                        height: 1.4,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
          ],

          // Cautionary listing: the broker API will never accept this leg,
          // so offer the one way out — place it in the broker app, then
          // record it here so Repair stops offering it.
          if (isFailed &&
              isCautionaryListingText(failureReason) &&
              _canRecordManualPlacement &&
              !executing) ...[
            const SizedBox(height: 4),
            if (_manuallyPlacedKeys.contains(_legKey(result)))
              Row(
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 14,
                    color: Colors.green.shade700,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Marked as placed in $_brokerLabel',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.green.shade800,
                    ),
                  ),
                ],
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _markAsPlaced(result),
                  icon: const Icon(Icons.task_alt, size: 14),
                  label: Text('Placed it in $_brokerLabel? Mark as placed'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.green.shade800,
                    side: BorderSide(color: Colors.green.shade300),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Cautionary listing alert — matches RGX amber banner with stock badges
  // ---------------------------------------------------------------------------

  Widget _cautionaryListingAlert() {
    final stocks = _cautionaryStocks;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        border: Border.all(color: const Color(0xFFFCD34D)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  "Cautionary Listing Restriction",
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          RichText(
            text: TextSpan(
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFFB45309),
                height: 1.5,
              ),
              children: [
                TextSpan(
                  text:
                      "${_brokerLabel == 'your broker' ? 'Your broker' : _brokerLabel} does not allow stocks under ",
                ),
                const TextSpan(
                  text: "Exchange Cautionary Listing",
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const TextSpan(
                  text:
                      " to be placed through the broker API. The following stocks need to be traded directly:",
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: stocks
                .map(
                  (s) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      s.symbol,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              border: Border.all(color: const Color(0xFFBFDBFE)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 14,
                      color: Color(0xFF2563EB),
                    ),
                    SizedBox(width: 6),
                    Text(
                      "What you need to do:",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E40AF),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final step in [
                  "1. Open the $_brokerLabel app or web platform directly",
                  "2. Place the order for the above stock(s) manually",
                  "3. This is a default restriction by $_brokerLabel for cautionary listed stocks",
                  if (_canRecordManualPlacement)
                    "4. Come back here and tap \"Mark as placed\" on the stock, so Check & Retry does not send it to $_brokerLabel again",
                ])
                  Text(
                    step,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF1D4ED8),
                      height: 1.6,
                    ),
                  ),
              ],
            ),
          ),
          if (_successCount > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                border: Border.all(color: const Color(0xFFBBF7D0)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _nonCautionaryFailedCount == 0
                    ? "$_successCount of ${results.length} order(s) were placed successfully. Only the above stock(s) require manual placement."
                    : "$_successCount of ${results.length} order(s) were placed successfully. "
                          "$_nonCautionaryFailedCount other order(s) failed for a different reason; see each order below.",
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF166534),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Order preview card for 'confirm' state
  // ---------------------------------------------------------------------------

  Widget _confirmOrderCard(Map<String, dynamic> order) {
    final symbol =
        order['symbol']?.toString() ?? order['tradingSymbol']?.toString() ?? '';
    final txType = (order['transactionType'] ?? 'BUY').toString().toUpperCase();
    final qty = order['quantity']?.toString() ?? '';
    final price = order['price'];
    final isBuy = txType == 'BUY';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isBuy ? Colors.green.shade50 : Colors.red.shade50,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              txType,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: isBuy ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              symbol,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          if (qty.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                "Qty: $qty",
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
          if (price != null)
            Text(
              "\u20B9${NumberFormat('#,##,###.##').format(price)}",
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade700,
              ),
            ),
        ],
      ),
    );
  }

  // Skeleton card while executing
  // ---------------------------------------------------------------------------

  Widget _pendingOrderCard(String symbol) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.grey.shade400,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            symbol,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade500,
            ),
          ),
          const Spacer(),
          Text(
            "Pending",
            style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom actions
  // ---------------------------------------------------------------------------

  Future<void> _openBrokerVerifiedRepair() async {
    if (_checkingRepair) return;
    setState(() {
      _checkingRepair = true;
      _repairStatusMessage = null;
    });
    try {
      final resolution = await fetchRepairResumePlan(
        portfolio: widget.portfolio,
        email: widget.email,
        broker: _effectiveBrokerName,
      );
      if (!mounted) return;
      final plan = resolution.plan;
      if (plan != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RebalanceReviewPage(
              portfolio: widget.portfolio,
              email: widget.email,
              repairMode: true,
              repairTrades: plan.trades,
              repairUniqueId: plan.uniqueId,
              repairPlanId: plan.planId,
              repairPlanVersion: plan.planVersion,
              priorOrderResults: [for (final row in results) row.toApiJson()],
            ),
          ),
        );
        return;
      }
      if (resolution.recoveryReady) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RebalanceReviewPage(
              portfolio: widget.portfolio,
              email: widget.email,
              priorOrderResults: [for (final row in results) row.toApiJson()],
            ),
          ),
        );
        return;
      }
      setState(() => _repairStatusMessage = resolution.message);
    } catch (error) {
      if (mounted) {
        setState(() {
          _repairStatusMessage =
              'Could not verify broker orders. Nothing was resubmitted; check again shortly.';
        });
      }
      debugPrint('[ExecutionStatus] repair verification failed: $error');
    } finally {
      if (mounted) setState(() => _checkingRepair = false);
    }
  }

  /// Check if Indian market is currently open (9:15 AM – 3:30 PM IST, Mon–Fri).
  bool get _isMarketOpen {
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    if (now.weekday == DateTime.saturday || now.weekday == DateTime.sunday)
      return false;
    final minutes = now.hour * 60 + now.minute;
    return minutes >= 555 && minutes <= 930; // 9:15 to 15:30
  }

  /// Publisher results never enter the legacy direct-retry or manual-confirm
  /// paths. Exact-tag reconciliation decides what reached Zerodha; omitted
  /// or rejected quantities are completed through Repair.
  Widget _sdkBottomActions() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            if ((_repairStatusMessage ?? errorMessage)?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  (_repairStatusMessage ?? errorMessage)!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.orange.shade900,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: double.infinity,
                minHeight: 50,
              ),
              child: ElevatedButton.icon(
                onPressed: _checkingRepair ? null : _openBrokerVerifiedRepair,
                icon: _checkingRepair
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  _checkingRepair
                      ? 'Checking Broker Orders...'
                      : 'Check & Retry Orders',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: double.infinity,
                minHeight: 46,
              ),
              child: OutlinedButton(
                onPressed: () =>
                    _backToHome(),
                child: const Text('Back to Home'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomActions() {
    if (widget.sdkResult != null) {
      return _sdkBottomActions();
    }

    // ── Rebalance plan freeze: dead plan_id (409 recompute) ──
    // Do NOT show a retry/execute button that could resubmit the same dead
    // plan_id (docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md "Rebalance Plan
    // Freeze"). Route the user back to re-open rebalance, which re-runs
    // /rebalance/calculate and mints a fresh plan.
    if (_state == 'error' && _recomputeRequired) {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 10,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 50,
                ),
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text(
                    "Review Again",
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1A237E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 46,
                ),
                child: OutlinedButton(
                  onPressed: () =>
                      _backToHome(),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF1A237E)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    "Back to Portfolios",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A237E),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // ── Confirm state: show "Place Order" button ──
    if (_state == 'confirm') {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 10,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 52,
                ),
                child: ElevatedButton.icon(
                  onPressed: _isMarketOpen ? _executeOrders : null,
                  icon: Icon(
                    _isMarketOpen ? Icons.send_rounded : Icons.schedule,
                    size: 20,
                  ),
                  label: Text(
                    _isMarketOpen ? "Place Order" : "Market Closed",
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    disabledBackgroundColor: Colors.grey.shade400,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 46,
                ),
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF1A237E)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    "Go Back",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A237E),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Order Error Details button (matching alphab2b showOrderErrorModal)
            if (_orderErrors.isNotEmpty || _fundsRequired != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 46,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: _showOrderErrorModal,
                    icon: const Icon(Icons.error_outline, size: 18),
                    label: const Text(
                      "View Error Details",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.red.shade400),
                      foregroundColor: Colors.red.shade600,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            if (_failedCount > 0) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 46,
                  ),
                  child: OutlinedButton(
                    onPressed: _retryFailed,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.orange),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      "Retry $_failedCount Failed Orders",
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange,
                      ),
                    ),
                  ),
                ),
              ),
              // Confirm Failed Orders button (matching alphab2b MPStatusModal)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 46,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: () => _showMPStatusModal('confirmFailed'),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text(
                      "Confirm Failed Orders Manually",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.red.shade400),
                      foregroundColor: Colors.red.shade600,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            // View/Edit Orders button (matching alphab2b MPStatusModal)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 46,
                ),
                child: OutlinedButton.icon(
                  onPressed: () => _showMPStatusModal('viewing'),
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: const Text(
                    "View / Edit Orders",
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.blue.shade400),
                    foregroundColor: Colors.blue.shade600,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
            if (_hasPendingOrPartialOrders)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 46,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PendingOrdersPage(
                            portfolio: widget.portfolio,
                            email: widget.email,
                            broker:
                                OrderExecutionService
                                    .instance
                                    .lastUsedBrokerName
                                    .isNotEmpty
                                ? OrderExecutionService
                                      .instance
                                      .lastUsedBrokerName
                                : 'DummyBroker',
                            advisor: _advisor,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.hourglass_top, size: 18),
                    label: const Text(
                      "Check Order Status",
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.amber.shade700),
                      foregroundColor: Colors.amber.shade700,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: double.infinity,
                minHeight: 50,
              ),
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PortfolioHoldingsPage(
                        portfolio: widget.portfolio,
                        email: widget.email,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.visibility_rounded, size: 18),
                label: const Text(
                  "View Updated Portfolio",
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: double.infinity,
                minHeight: 46,
              ),
              child: OutlinedButton(
                onPressed: () {
                  _backToHome();
                },
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF1A237E)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  "Back to Portfolios",
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A237E),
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
