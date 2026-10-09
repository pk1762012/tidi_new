import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:aq_mobile_sdk/aq_mobile_sdk.dart'
    show AqSdkScope, OrchestrationError, SdkRequestError;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:tidistockmobileapp/models/held_back_legs.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/dhan_edis_authorization.dart';
import 'package:tidistockmobileapp/utils/market_hours.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/models/portfolio_stock.dart';
import 'package:tidistockmobileapp/models/rebalance_entry.dart';
import 'package:tidistockmobileapp/models/rebalance_funding_review.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/OrderExecutionService.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import 'BrokerSelectionPage.dart';
import 'DdpiAuthPage.dart';
import 'ExecutionStatusPage.dart';
import 'InvestmentModal.dart';
import 'fund_pending_gap.dart';
import 'manual_placement_sheet.dart';
import 'repair_resume_plan.dart';

class RebalanceReviewPage extends StatefulWidget {
  final ModelPortfolio portfolio;
  final String email;

  /// When non-null, skip the preference modal and use this flag directly.
  /// 0 = full rebalance, 1 = 2% threshold.
  /// Passed from CurrentHoldingsPreviewPage (matching prod flow order).
  final int? rebalanceFlag;

  /// Symbols held by the user as confirmed in Step 2 (CurrentHoldingsPreviewPage).
  /// When non-null and empty, all SELL orders are filtered out since user holds nothing.
  /// Matches prod flow where handleCheckStatus validates holdings before rebalance.
  final Set<String>? heldSymbols;

  /// Broker connection with full credentials (passed from CurrentHoldingsPreviewPage).
  /// When provided, skips redundant broker gate and prefetch in _initRebalance.
  final BrokerConnection? brokerConnection;

  /// When true, skip /rebalance/calculate and use [repairTrades] directly.
  /// Matching web master's repair flow for CA-pending failed trades.
  final bool repairMode;

  /// Failed trades to retry (only used when [repairMode] is true).
  final List<Map<String, dynamic>>? repairTrades;

  /// Frozen repair-plan identity returned by `/rebalance/get-repair`.
  final String? repairUniqueId;
  final String? repairPlanId;
  final Object? repairPlanVersion;

  /// Confirmed rows from an earlier phase of the same recovery. These are
  /// display evidence only; they never enter the new execution request.
  final List<Map<String, dynamic>> priorOrderResults;

  /// True when this review was reopened right after the customer completed
  /// sell authorization. The page then says that nothing was placed yet, so
  /// a recalculated review never looks like a surprise (AlphaPro parity,
  /// 2026-10-01).
  final bool afterSellAuthorization;

  const RebalanceReviewPage({
    super.key,
    required this.portfolio,
    required this.email,
    this.rebalanceFlag,
    this.heldSymbols,
    this.brokerConnection,
    this.repairMode = false,
    this.repairTrades,
    this.repairUniqueId,
    this.repairPlanId,
    this.repairPlanVersion,
    this.priorOrderResults = const [],
    this.afterSellAuthorization = false,
  });

  @override
  State<RebalanceReviewPage> createState() => _RebalanceReviewPageState();
}

class _RebalanceReviewPageState extends State<RebalanceReviewPage> {
  List<_RebalanceAction> actions = [];
  bool loading = true;
  bool termsAccepted = false;
  bool _highlightCheckbox = false;
  final GlobalKey _checkboxKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  RebalanceHistoryEntry? latestRebalance;
  RebalanceHistoryEntry? previousRebalance;
  List<RebalanceHistoryEntry> _activeHistory = [];

  // Execution status tracking
  bool _alreadyExecuted = false;
  bool _partiallyExecuted = false;
  bool? _hasConfirmedFills;
  bool _checkingRepair = false;
  String? _repairStatusMessage;
  bool _serverCalculated =
      false; // true when actions came from POST /rebalance/calculate
  String? _researchReportLink;

  // Rebalance preference (matching alphab2b RebalanceCard.js showCheckboxModal)
  int _rebalanceFlag = 0; // 0 = full rebalance, 1 = 2% threshold

  // CA pending info from /rebalance/calculate response
  List<Map<String, dynamic>> _caPendingInfo = [];

  // Corporate action upcoming warnings
  List<Map<String, dynamic>> _upcomingSplits = [];
  List<Map<String, dynamic>> _upcomingDividends = [];

  // Unique ID from server calculation (needed for execution)
  String? _calculatedUniqueId;

  // Rebalance plan freeze (docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md
  // "Rebalance Plan Freeze"): additive plan_id/plan_version captured off the
  // /rebalance/calculate response, forwarded on Accept so ccxt executes the
  // server-frozen plan instead of client-held legs. Null when the pilot flag
  // is off server-side, when the broker is DummyBroker (excluded from
  // minting), or when the calculate response simply didn't mint one.
  String? _calculatedPlanId;
  Object? _calculatedPlanVersion;
  String? _calculatedPlanHash;

  // Backend-authoritative decision contract. When present, no client-side
  // funding/error derivation or fallback calculation is allowed.
  String? _contractActionCode;
  String? _contractActionLabel;
  String? _contractTitle;
  bool _contractBlocking = false;
  bool _noActionRequired = false;

  // Funding consent — the calculate contract's `fundingConsent` block, present
  // whenever a substantive funding gap survives an authorised cash injection
  // (classification NEEDS_TOP_UP). This is a DECISION, not a dead end: the
  // basket stays visible and the customer chooses between adding funds and a
  // calculation-only continuation/attempt. The saved target is never reduced
  // by this screen. Mirrors AlphaB2B RebalanceReviewScreen.
  bool _fundingConsentRequired = false;
  bool _fundingReviewVisible = false;
  bool _canContinueWithAvailableFunds = false;
  bool _canAttemptWithInsufficientFunds = false;
  double? _fundingDesiredAmount; // what the full plan needs
  double?
  _fundingFundedAmount; // calculation budget: holdings in this model + cash
  double? _fundingShortfall; // server's remaining funding requirement
  double? _fundingAvailableCash; // spendable broker cash
  double? _fundingInvestedValue; // verified value already in this model
  bool _reducingFunding = false;

  // Non-blocking funding disclosure (Alphab2bapp LowFundsRebalanceWarning
  // parity). These describe a basket that WAS fitted to available funds — the
  // orders shown are placeable; the numbers explain the remainder.
  double? _additionalFundsRequired;
  double? _fundingGapToday;
  double? _modelBuyingPower; // model-admitted buying power, NOT account cash
  bool _fundingAdjusted = false;
  List<HeldBackLeg> _heldBackLegs = const [];

  // Connected broker (cached after initial check)
  BrokerConnection? _connectedBroker;

  // DummyBroker (non-broker) editable data — matching alphab2b UpdateRebalanceModal.js
  bool _isDummyBrokerMode = false;
  List<Map<String, dynamic>> _editableData = [];

  // Funds check state
  bool _fundsCheckFailed = false;

  // Server error states (matching prod UpdateRebalanceModal.js error branches)
  bool _subscriptionAmountNotSet = false;
  bool _lowAllowedBalance = false;
  // True only when the low-allowed-balance note came with a FAILED calculation
  // (status 1). The legs, if any, are then shown read-only.
  bool _lowAllowedBalanceBlocking = false;
  bool _calculationFailed = false;
  double? _minInvestmentValue;
  double? _portfolioCurrentValue; // current market value from server
  double? _requiredMinimumAmount; // required subscription amount from server
  String? _serverErrorMessage;

  bool get _canModifyInvestmentForContract =>
      _contractBlocking && _contractActionCode == 'MODIFY_INVESTMENT';

  bool get _canRetryCalculation => _calculationFailed && !_contractBlocking;

  bool get _canRefreshAccountRecovery =>
      _contractBlocking && _contractActionCode == 'REFRESH_REPAIR';

  bool get _canReviewOtherPortfolio =>
      _contractBlocking && _contractActionCode == 'REVIEW_OTHER_PORTFOLIO';

  bool get _hasExecutableActions =>
      actions.any((action) => action.quantity > 0);

  String get _activeModelId =>
      latestRebalance?.modelId ??
      widget.portfolio.strategyId ??
      widget.portfolio.id;

  bool get _primaryActionDisabled =>
      _alreadyExecuted ||
      _checkingRepair ||
      _subscriptionAmountNotSet ||
      // A low-allowed-balance NOTE on a successful calculation is not a
      // blocker — the legs on screen were fitted to the funded amount and are
      // placeable. Only a failed calculation (status 1) closes execution.
      _lowAllowedBalanceBlocking ||
      // NOT disabled for the funding decision: the primary button routes to
      // the same two choices the funding panel offers, so the customer is
      // never left facing a greyed-out button with no way forward.
      (_contractBlocking &&
          !_canModifyInvestmentForContract &&
          !_canReviewOtherPortfolio &&
          !_canRefreshAccountRecovery &&
          !_fundingConsentRequired) ||
      (!_partiallyExecuted &&
          !_hasExecutableActions &&
          !_canRetryCalculation &&
          !_canModifyInvestmentForContract &&
          !_canReviewOtherPortfolio &&
          !_canRefreshAccountRecovery);

  @override
  void initState() {
    super.initState();
    _initRebalance();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initRebalance() async {
    var history = widget.portfolio.rebalanceHistory;

    // Plans API may return rebalanceHistory without adviceEntries.
    // Fetch full strategy data (which includes adviceEntries) if needed.
    if (history.isEmpty || history.last.adviceEntries.isEmpty) {
      debugPrint(
        '[RebalanceReview] rebalanceHistory empty or no adviceEntries — fetching strategy details for "${widget.portfolio.modelName}"',
      );
      history = await _fetchEnrichedHistory() ?? history;
    }

    _activeHistory = RebalanceHistoryEntry.chronological(history);
    latestRebalance = _activeHistory.isEmpty ? null : _activeHistory.last;
    previousRebalance = _activeHistory.length > 1
        ? _activeHistory[_activeHistory.length - 2]
        : null;

    if (_activeHistory.isEmpty) {
      // The Home/Plans payload is intentionally lightweight and can omit
      // rebalanceHistory. Canonical calculation is still able to resolve the
      // recommendation from modelName + strategy id, so do not manufacture a
      // zero-trade page or abort before calling /rebalance/calculate.
      debugPrint(
        '[RebalanceReview] No client history available; calculating from canonical server state',
      );
    }

    // Check for research report link
    _researchReportLink = latestRebalance?.researchReportLink;

    // ── Step 1: Use broker passed from previous screen, or fetch fresh ──
    // Matching prod: broker is already resolved by this point (done in
    // ModelPortfolioDetailPage._ensureBrokerConnected + CurrentHoldingsPreviewPage).
    if (widget.brokerConnection != null) {
      _connectedBroker = widget.brokerConnection;
      debugPrint(
        '[RebalanceReview] Using passed broker: ${_connectedBroker?.broker}',
      );
    } else {
      // Fallback for deep links or direct navigation
      final prefetchReadFailed = await _prefetchBroker();
      if (prefetchReadFailed && mounted) {
        // Same rule as _checkBrokerConnection: an unreadable record is not
        // a brokerless account. Do not open the picker; the Execute tap
        // re-reads and retries.
        _showBrokerRefreshFailed();
      } else if (_connectedBroker == null && mounted) {
        final hasNoBrokerPref = await AqApiService.instance
            .getNoBrokerPreference();
        if (!hasNoBrokerPref) {
          final result = await BrokerSelectionPage.show(
            context,
            email: widget.email,
          );
          if (result != null && result.broker != 'DummyBroker') {
            AqApiService.instance.invalidateUserCache();
            await _prefetchBroker();
            _connectedBroker ??= result;
          }
        }
      }
    }
    // "Continue without connecting" is a complete DummyBroker choice, not a
    // temporary missing-broker state. Preserve it through review/execution so
    // no later stage can reopen the broker chooser implicitly.
    _isDummyBrokerMode = _connectedBroker?.broker == 'DummyBroker';

    // ── Repair mode: skip calculate, use failed trades directly ──
    if (widget.repairMode &&
        widget.repairTrades != null &&
        widget.repairTrades!.isNotEmpty) {
      debugPrint(
        '[RebalanceReview] Repair mode: ${widget.repairTrades!.length} failed trades',
      );
      _rebalanceFlag = 0; // full rebalance for repair
      _serverCalculated = true;
      _calculatedUniqueId = widget.repairUniqueId;
      _calculatedPlanId = widget.repairPlanId;
      _calculatedPlanVersion = widget.repairPlanVersion;
      final repairActions = <_RebalanceAction>[];
      for (final rawTrade in widget.repairTrades!) {
        final trade = normalizeRepairTrade(rawTrade);
        if (trade == null) continue;
        final txType =
            (trade['transactionType']?.toString().toUpperCase() ?? 'BUY');
        repairActions.add(
          _RebalanceAction(
            symbol:
                trade['symbol']?.toString() ??
                trade['tradingSymbol']?.toString() ??
                '',
            type: txType == 'SELL' ? _ActionType.sell : _ActionType.buy,
            quantity: (trade['quantity'] is num)
                ? (trade['quantity'] as num).toInt()
                : int.tryParse(trade['quantity']?.toString() ?? '') ?? 0,
            price: (trade['price'] is num)
                ? (trade['price'] as num).toDouble()
                : double.tryParse(trade['price']?.toString() ?? '') ?? 0,
            exchange: trade['exchange']?.toString() ?? 'NSE',
            token: trade['token']?.toString(),
            isCaPending: trade['isCaPending'] == true,
            zerodhaTradeId: trade['zerodhaTradeId']?.toString(),
            isFundingPending: trade['isFundingPending'] == true,
            fundingRequired: _asDouble(trade['fundingRequired']),
            frozenPrice: _asDouble(trade['frozenPrice']),
            // ccxt db_manager.repair carries the last rejection through so a
            // leg the broker will refuse again (cautionary listing) can be
            // told apart from a recoverable retry.
            lastRejection:
                (trade['orderStatusMessage'] ?? trade['message_aq'] ?? '')
                    .toString(),
          ),
        );
      }
      if (repairActions.isNotEmpty) await _fillMissingPrices(repairActions);
      if (mounted) {
        setState(() {
          actions = repairActions;
          if (repairActions.length != widget.repairTrades!.length ||
              repairActions.isEmpty) {
            _contractBlocking = true;
            _contractActionCode = 'REFRESH_REPAIR';
            _serverErrorMessage =
                'The broker-verified repair plan contains an invalid trade. '
                'Return to the portfolio and check Repair again.';
          }
          loading = false;
        });
      }
      // FUNDING_PENDING describes why the frozen leg was omitted earlier; it
      // is not proof that cash is still missing now. Refresh broker buying
      // power as soon as Repair opens so the banner reflects current truth.
      await _refreshRepairFundingAvailability();
      return;
    }

    // ── Step 3: Check execution status FRESH from API ──
    // Fetch fresh status instead of relying on stale in-memory data —
    // the status may have been reset (e.g., after modify investment).
    final currentBrokerName = _connectedBroker?.broker ?? 'DummyBroker';
    try {
      final freshStatuses =
          await RebalanceStatusService.fetchAllRebalanceStatuses(
            widget.email,
            connectedBroker: currentBrokerName,
          );
      final freshStatus = freshStatuses[widget.portfolio.modelName];
      if (freshStatus != null) {
        if (freshStatus.cardState == RebalanceCardState.executed) {
          _alreadyExecuted = true;
        } else if (freshStatus.cardState ==
            RebalanceCardState.partiallyExecuted) {
          _partiallyExecuted = true;
          _hasConfirmedFills = freshStatus.hasConfirmedFills;
        }
        debugPrint(
          '[RebalanceReview] Fresh status for ${widget.portfolio.modelName}: ${freshStatus.cardState} (broker=$currentBrokerName)',
        );
      }
    } catch (e) {
      debugPrint(
        '[RebalanceReview] Fresh status fetch failed, falling back to in-memory: $e',
      );
      // Fallback to in-memory data
      final allExecs = (latestRebalance?.subscriberExecutions ?? const [])
          .where((e) => e.userEmail == widget.email)
          .toList();
      SubscriberExecution? relevantExec;
      if (_connectedBroker != null &&
          _connectedBroker!.broker != 'DummyBroker') {
        relevantExec = allExecs
            .where(
              (e) =>
                  e.userBroker?.toLowerCase() ==
                  _connectedBroker!.broker.toLowerCase(),
            )
            .firstOrNull;
      } else {
        relevantExec =
            allExecs.where((e) => e.userBroker == 'DummyBroker').firstOrNull ??
            allExecs.firstOrNull;
      }
      if (relevantExec != null) {
        if (relevantExec.isExecuted) {
          _alreadyExecuted = true;
        } else if (relevantExec.status.toLowerCase() == 'partial') {
          _partiallyExecuted = true;
        }
      }
    }

    // Use pre-selected preference if provided (from CurrentHoldingsPreviewPage flow),
    // otherwise show the preference modal (matching prod RebalanceCard.js step order).
    if (widget.rebalanceFlag != null) {
      _rebalanceFlag = widget.rebalanceFlag!;
    } else if (mounted && !_alreadyExecuted && !_partiallyExecuted) {
      await _showRebalancePreferenceModal();
    }

    // If already executed with the SAME broker context, skip calculate.
    if (_alreadyExecuted) {
      setState(() => loading = false);
      return;
    }
    if (_partiallyExecuted) {
      setState(() {
        _serverErrorMessage = _noOrdersWerePlaced
            ? 'No orders were completed. Check the broker-verified retry orders below.'
            : 'The original basket cannot be submitted again. Check the broker-verified remaining orders below.';
        loading = false;
      });
      return;
    }

    // ── Step 4: Calculate rebalance ──
    // This also resets subscriberExecution to "toExecute" on the backend.
    await _computeRebalanceActions(_activeHistory);

    // DummyBroker mode if no broker connected or DummyBroker is the broker
    if (_isDummyBrokerMode && _hasExecutableActions) {
      _initEditableData();
    }
  }

  bool get _noOrdersWerePlaced =>
      _partiallyExecuted && _hasConfirmedFills == false;

  /// Initialize editable data for DummyBroker mode
  /// Matching prod UpdateRebalanceModal.js: editableQty = item.qty (line 210)
  /// Uses server quantity directly — no defaulting to 1.
  void _initEditableData() {
    _editableData = actions.asMap().entries.map((entry) {
      final action = entry.value;
      return {
        'index': entry.key,
        'symbol': action.symbol,
        'exchange': action.exchange,
        'orderType': action.type == _ActionType.buy ? 'BUY' : 'SELL',
        'editablePrice': action.price,
        'editableQty': action.quantity,
        'token': action.token ?? '',
        'isCaPending': action.isCaPending,
        'zerodhaTradeId': action.zerodhaTradeId ?? '',
      };
    }).toList();
    if (mounted) setState(() {});
  }

  Future<void> _resumePartialExecution() async {
    final broker = _connectedBroker;
    if (broker == null || broker.broker == 'DummyBroker') {
      setState(() {
        _repairStatusMessage =
            'A connected broker is required to verify remaining orders. '
            'Return to the portfolio and check the broker connection.';
      });
      return;
    }
    setState(() {
      _checkingRepair = true;
      _repairStatusMessage = null;
    });
    try {
      final resolution = await fetchRepairResumePlan(
        portfolio: widget.portfolio,
        email: widget.email,
        broker: broker.broker,
      );
      if (!mounted) return;
      final plan = resolution.plan;
      if (plan == null) {
        if (resolution.recoveryReady) {
          setState(() {
            loading = true;
            actions = [];
            _alreadyExecuted = false;
            _partiallyExecuted = false;
            _hasConfirmedFills = null;
            _calculationFailed = false;
            _contractBlocking = false;
            _contractActionCode = null;
            _contractActionLabel = null;
            _contractTitle = null;
            _serverErrorMessage = null;
            _repairStatusMessage = resolution.message;
          });
          await _initRebalance();
          return;
        }
        setState(() => _repairStatusMessage = resolution.message);
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => RebalanceReviewPage(
            portfolio: widget.portfolio,
            email: widget.email,
            brokerConnection: broker,
            repairMode: true,
            repairTrades: plan.trades,
            repairUniqueId: plan.uniqueId,
            repairPlanId: plan.planId,
            repairPlanVersion: plan.planVersion,
            priorOrderResults: widget.priorOrderResults,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _repairStatusMessage =
              'Could not verify remaining orders with the broker. '
              'No new basket was opened. Please check again.';
        });
      }
      debugPrint('[RebalanceReview] repair lookup failed: $error');
    } finally {
      if (mounted) setState(() => _checkingRepair = false);
    }
  }

  /// Pre-fetch the user's connected broker so we can pass credentials
  /// to /rebalance/calculate. Matching prod: credentials come from
  /// getUserDetails (api/user/getUser/{email}). Migration is handled
  /// separately by ReviewBrokerRecordsSheet on broker connect.
  ///
  /// Returns true when the canonical record could NOT be read (as opposed
  /// to read-and-brokerless), so the caller can preserve the selection
  /// instead of opening the picker.
  Future<bool> _prefetchBroker() async {
    try {
      final read = await AqApiService.instance.readUserDetails(widget.email);
      if (read.failed) {
        debugPrint(
          '[RebalanceReview] _prefetchBroker: canonical user read failed '
          '(${read.error})',
        );
        return true;
      }
      final userDetails = read.user;
      final currentBroker = (userDetails?['user_broker'] ?? '').toString();
      final brokerStatus = (userDetails?['connect_broker_status'] ?? '')
          .toString();

      if (currentBroker.isEmpty ||
          currentBroker == 'DummyBroker' ||
          brokerStatus != 'connected') {
        return false;
      }

      _connectedBroker = BrokerConnection(
        broker: currentBroker,
        jwtToken: (userDetails?['jwtToken'] ?? '').toString(),
        clientCode: (userDetails?['clientCode'] ?? '').toString(),
        apiKey: (userDetails?['apiKey'] ?? '').toString(),
        secretKey: (userDetails?['secretKey'] ?? '').toString(),
        sid: (userDetails?['sid'] ?? '').toString(),
        serverId: (userDetails?['serverId'] ?? '').toString(),
        status: 'connected',
      );
      debugPrint(
        '[RebalanceReview] _prefetchBroker: ${_connectedBroker!.broker}',
      );
      return false;
    } catch (e) {
      debugPrint('[RebalanceReview] _prefetchBroker error: $e');
      return true;
    }
  }

  /// Show preference modal: full rebalance vs 2% threshold
  /// (matching alphab2b RebalanceCard.js showCheckboxModal)
  Future<void> _showRebalancePreferenceModal() async {
    final result = await showModalBottomSheet<int>(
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
            _preferenceOption(
              title: "Full Rebalance",
              subtitle: "Execute all weight changes regardless of size",
              icon: Icons.sync,
              color: Colors.blue,
              value: 0,
              onTap: () => Navigator.pop(ctx, 0),
            ),
            const SizedBox(height: 12),
            _preferenceOption(
              title: "Ignore Small Changes (2%)",
              subtitle: "Skip trades where weight change is less than 2%",
              icon: Icons.filter_alt_outlined,
              color: Colors.orange,
              value: 1,
              onTap: () => Navigator.pop(ctx, 1),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );

    if (result != null) {
      _rebalanceFlag = result;
    }
  }

  Widget _preferenceOption({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required int value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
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
              color: color.withOpacity(0.5),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _computeRebalanceActions(
    List<RebalanceHistoryEntry> history,
  ) async {
    // ── SERVER-SIDE CALCULATION (rgx_app approach) ──
    final serverActions = await _tryServerSideCalculation();
    if (serverActions != null) {
      // The backend can return informational plan legs with quantity 0. They
      // are not executable trades and must behave exactly like an empty plan.
      final executableServerActions = serverActions
          .where((action) => action.quantity > 0)
          .toList();
      if (executableServerActions.isEmpty) {
        // A verified zero-funds response deliberately has no executable legs
        // until the customer chooses `attempt_broker`. It is a funding
        // decision, not a failed calculation. Marking it failed here left
        // `_calculationFailed=true`; after the follow-up Calculate returned a
        // real frozen basket, that stale flag hid the rows and changed the
        // footer to "Retry Calculation" (prikc1333, 2026-09-28).
        if (_fundingConsentRequired) {
          setState(() {
            _serverCalculated = true;
            _calculationFailed = false;
            actions = [];
            loading = false;
            _alreadyExecuted = false;
          });
          return;
        }

        // 0 trades = portfolio already aligned. Matching prod
        // UpdateRebalanceModal.js markAsExecuted(): auto-mark as executed
        // so the card greys out with "Already Aligned".
        debugPrint(
          _noActionRequired
              ? '[RebalanceReview] Server returned canonical NONE action — no orders needed today'
              : '[RebalanceReview] Server returned 0 actions — portfolio already aligned',
        );
        if (_noActionRequired) {
          if (!mounted) return;
          setState(() {
            _serverCalculated = true;
            _alreadyExecuted = true;
            _calculationFailed = false;
            actions = [];
            loading = false;
          });
          return;
        }

        // Never silently convert an unexpected empty/zero response into
        // success. That hid recommendation-ID/order parsing defects and sent
        // customers home without ever seeing the stocks they needed to trade.
        setState(() {
          _serverErrorMessage =
              'The latest rebalance returned no verified trades. Refresh the recommendation and calculate again.';
          _calculationFailed = true;
          actions = [];
          loading = false;
        });
        return;
      }

      debugPrint(
        '[RebalanceReview] Using server-side calculation: ${executableServerActions.length} executable actions',
      );
      _serverCalculated = true;

      // ── Fill missing prices via REST LTP fallback ──
      // Matching prod UpdateRebalanceModal.js: when server returns price=0,
      // fetch live LTP from market-data/ltp endpoint.
      await _fillMissingPrices(executableServerActions);

      // Check for upcoming corporate actions (matching alphab2b)
      await _checkUpcomingCorporateActions(executableServerActions);

      setState(() {
        actions = executableServerActions;
        loading = false;
      });
      return;
    }

    // ── Server returned a specific error — don't fall back to client-side ──
    // Override _alreadyExecuted so the error UI takes priority (matching prod:
    // RebalanceCard.js intercepts subscription amount error before showing any
    // execution state).
    if (_subscriptionAmountNotSet ||
        _lowAllowedBalanceBlocking ||
        _contractBlocking) {
      setState(() {
        actions = [];
        loading = false;
        _alreadyExecuted = false;
      });
      return;
    }

    // Canonical calculation is mandatory. Client-side holdings can be stale
    // and must never manufacture quantities or hide a server-authorized SELL.
    debugPrint(
      '[RebalanceReview] Canonical server calculation unavailable; execution is blocked',
    );
    setState(() {
      _serverErrorMessage ??=
          'We could not verify this rebalance with your broker. Reconnect or refresh, then calculate again.';
      _calculationFailed = true;
      actions = [];
      loading = false;
    });
  }

  Future<void> _retryCalculation() async {
    setState(() {
      loading = true;
      _calculationFailed = false;
      _serverErrorMessage = null;
    });
    await _initRebalance();
  }

  void _reviewOtherPortfolio() {
    // Return to the owning portfolio surface. It already refreshes on a true
    // result, so the customer can open the named blocking portfolio or add
    // funds without stacking another doomed Calculate request.
    Navigator.of(context).pop(true);
  }

  /// Check for upcoming corporate actions (splits, dividends) for trade symbols.
  /// Matching alphab2b UpdateRebalanceModal.js corporate action check.
  Future<void> _checkUpcomingCorporateActions(
    List<_RebalanceAction> actionList,
  ) async {
    try {
      final symbols = actionList.map((a) => a.symbol).toList();
      if (symbols.isEmpty) return;

      final resp = await AqApiService.instance.getUpcomingCorporateActions(
        symbols: symbols,
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data['status'] == 0 && data['data'] != null) {
          final splits = data['data']['splits'];
          final dividends = data['data']['dividends'];
          if (splits is List && splits.isNotEmpty) {
            _upcomingSplits = splits
                .map((s) => Map<String, dynamic>.from(s))
                .toList();
          }
          if (dividends is List && dividends.isNotEmpty) {
            _upcomingDividends = dividends
                .map((d) => Map<String, dynamic>.from(d))
                .toList();
          }
        }
      }
    } catch (e) {
      debugPrint('[RebalanceReview] corporate action check error: $e');
    }
  }

  /// Fill missing prices (price == 0) via REST LTP fallback.
  /// Matching prod UpdateRebalanceModal.js: when /rebalance/calculate returns
  /// price=0 for a stock, fetch live LTP from market-data/ltp endpoint.
  Future<void> _fillMissingPrices(List<_RebalanceAction> actionList) async {
    final zeroPriceActions = actionList.where((a) => a.price <= 0).toList();
    if (zeroPriceActions.isEmpty) return;

    debugPrint(
      '[RebalanceReview] ${zeroPriceActions.length} actions have price=0, fetching LTP fallback',
    );

    try {
      final orders = zeroPriceActions
          .map((a) => {'symbol': a.symbol, 'exchange': a.exchange})
          .toList();

      final ltpMap = await AqApiService.instance.fetchMarketDataLtp(orders);

      int filled = 0;
      for (final action in actionList) {
        if (action.price <= 0) {
          // Try exact match, then without -EQ suffix
          final ltp =
              ltpMap[action.symbol] ??
              ltpMap[action.symbol.replaceAll(RegExp(r'-EQ$'), '')];
          if (ltp != null && ltp > 0) {
            action.price = ltp;
            filled++;
          }
        }
      }
      debugPrint(
        '[RebalanceReview] Filled $filled/${zeroPriceActions.length} missing prices via LTP fallback',
      );

      // Also update editable data for DummyBroker mode
      if (_isDummyBrokerMode && _editableData.isNotEmpty) {
        for (final ed in _editableData) {
          if ((ed['editablePrice'] as num?)?.toDouble() == 0) {
            final sym = ed['symbol']?.toString() ?? '';
            final ltp =
                ltpMap[sym] ?? ltpMap[sym.replaceAll(RegExp(r'-EQ$'), '')];
            if (ltp != null && ltp > 0) {
              ed['editablePrice'] = ltp;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[RebalanceReview] _fillMissingPrices error: $e');
    }
  }

  /// Call POST /rebalance/calculate (server-side, like rgx_app).
  /// Returns BUY/SELL actions with exact quantities, or null on failure.
  /// Passes broker credentials so CCXT can fetch live holdings.
  Future<List<_RebalanceAction>?> _tryServerSideCalculation({
    bool continueWithAvailableFunds = false,
    bool attemptWithInsufficientFunds = false,
    bool forceRefresh = false,
  }) async {
    try {
      final modelId = _activeModelId;

      final broker = _connectedBroker;
      final userBroker = broker?.broker ?? 'DummyBroker';
      // Live buying power, not a hardcoded zero.
      //
      // `userFund` was pinned to '0' on every calculate. ccxt's own comment
      // calls "0" *the FE's own funds-fetch-failed fallback* — web's
      // RebalanceCard.js fetches the broker's availablecash and only falls
      // back to "0" when that fetch fails. Sending the failure sentinel every
      // time made this app permanently claim the funds read had failed.
      // Matching web here (2026-09-18).
      //
      // DummyBroker is deliberately left at '0': there is no broker to read,
      // and web sends '0' for it too.
      final isFundingChoice =
          continueWithAvailableFunds || attemptWithInsufficientFunds;
      final userFund = isFundingChoice ? '0' : await _resolveUserFund(broker);

      final advisor = widget.portfolio.advisor.isNotEmpty
          ? widget.portfolio.advisor
          : AqApiService.instance.advisorName;

      debugPrint(
        '[RebalanceReview] Calling rebalanceCalculate: model=${widget.portfolio.modelName}, modelId=$modelId, broker=$userBroker, advisor=$advisor, flag=$_rebalanceFlag',
      );

      // Angel One rate limiting delay (matching web RebalanceCard.js).
      // Angel One has strict rate limits (~1 req/sec); the rebalance/calculate
      // API internally makes another API call (holdings), so we need a gap.
      if (userBroker.toLowerCase().contains('angel')) {
        await Future.delayed(const Duration(milliseconds: 1200));
      }

      final resp = await AqApiService.instance.rebalanceCalculate(
        userEmail: widget.email,
        modelName: widget.portfolio.modelName,
        advisor: advisor,
        modelId: modelId,
        userBroker: userBroker,
        userFund: userFund,
        flag: _rebalanceFlag,
        brokerCredentials: broker,
        continueWithAvailableFunds: continueWithAvailableFunds,
        attemptWithInsufficientFunds: attemptWithInsufficientFunds,
        forceRefresh: forceRefresh,
      );

      debugPrint(
        '[RebalanceReview] rebalanceCalculate status=${resp.statusCode}',
      );
      debugPrint(
        '[RebalanceReview] rebalanceCalculate body=${resp.body.length > 500 ? resp.body.substring(0, 500) : resp.body}',
      );

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = jsonDecode(resp.body);

        _applyRebalanceContract(data);
        _applyFundingDisclosure(data);
        // A blocking contract is a dead end EXCEPT when it is the funding
        // decision. NEEDS_TOP_UP means the basket was already fitted to the
        // funded amount: the legs are real and placeable once the customer
        // chooses, so discarding them here left the screen showing
        // "0 BUY / 0 SELL / No rebalance actions available" with no way to see
        // what would trade or how much was missing. Mirrors Alphab2bapp
        // RebalanceReviewScreen (`blocking && !fundingConsent.required`).
        if (_contractBlocking && !_fundingConsentRequired) return null;

        // ── Legacy fallback for responses without the canonical contract ──
        final serverStatus = data['status'];
        final serverMessage = (data['message'] ?? '').toString();

        // Server may return empty buy/sell with a message explaining why.
        // status:1 with auth errors means broker credentials are invalid — do NOT
        // treat as "already aligned". Matching prod: error states prevent execution.
        if (serverMessage.isNotEmpty) {
          // Broker auth error (invalid token, expired session, etc.)
          // Do NOT treat empty buy/sell as "aligned" — this is a credential issue.
          final msgLower = serverMessage.toLowerCase();
          if (msgLower.contains('invalid') &&
                  (msgLower.contains('api_key') ||
                      msgLower.contains('access_token') ||
                      msgLower.contains('token')) ||
              msgLower.contains('session expired') ||
              msgLower.contains('unauthorized') ||
              msgLower.contains('authentication')) {
            _serverErrorMessage =
                'Broker session expired. Please reconnect your broker and try again.';
            debugPrint('[RebalanceReview] Broker auth error: $serverMessage');
            return null;
          }

          // "Subscription Amount Not Set" — amount cleared or never set.
          //
          // `status` is the discriminator, not the message. ccxt mentions the
          // subscription amount in NOTES on successful calculations too, and
          // matching the text alone blocked a placeable basket. Same rule the
          // low-allowed-balance gate below already follows, applied here
          // (2026-09-18). The text still selects WHICH error this is; the
          // status decides whether it is an error at all.
          if (msgLower.contains('subscription amount') && serverStatus == 1) {
            _subscriptionAmountNotSet = true;
            _serverErrorMessage = serverMessage;
            final minVal = data['minInvestmentValue'];
            if (minVal != null && minVal is num && minVal > 0) {
              _minInvestmentValue = minVal.toDouble();
            }
            debugPrint(
              '[RebalanceReview] Server error: subscription amount not set',
            );
            return null;
          }

          // "Low Allowed Balance" — the backend says SOME stocks could not be
          // bought with the allowed balance ("Stocks not bought due to low
          // allowed balance: X, Y"). That is a PARTIAL outcome: the rest of
          // the basket is still returned in buy/sell and is placeable. Only a
          // response that carries no legs at all is a dead end. Discarding the
          // legs unconditionally is what produced the "0 BUY / 0 SELL / No
          // rebalance actions available" screen under an orange warning card
          // (2026-09-17 tidi report).
          if (serverMessage.toLowerCase().contains('low allowed balance')) {
            _lowAllowedBalance = true;
            final minVal = data['minInvestmentValue'];
            if (minVal != null && minVal is num && minVal > 0) {
              _minInvestmentValue = minVal.toDouble();
            }
            // `status` is the discriminator, not the message. ccxt appends
            // "Stocks not bought due to low allowed balance: X, Y" to a
            // SUCCESSFUL calculation whenever some desired names could not be
            // funded — the rest of the basket is returned and placeable
            // (Alphab2bapp only blocks on status===1). Matching the message
            // alone discarded every fitted leg and left the screen showing
            // "0 BUY / 0 SELL / No rebalance actions available" under an
            // orange card with no numbers (2026-09-17 tidi report).
            _lowAllowedBalanceBlocking = serverStatus == 1;
            if (_lowAllowedBalanceBlocking && !_responseHasTrades(data)) {
              _serverErrorMessage = serverMessage;
              debugPrint(
                '[RebalanceReview] Low allowed balance, calculation failed and '
                'no legs — blocking (min=$_minInvestmentValue)',
              );
              return null;
            }
            debugPrint(
              '[RebalanceReview] Low allowed balance with legs — showing the '
              'fitted basket (executable=${!_lowAllowedBalanceBlocking}, '
              'min=$_minInvestmentValue)',
            );
            // Fall through to normal trade parsing. When the calculation
            // itself failed (status 1) the legs are shown for transparency but
            // `_primaryActionDisabled` keeps execution closed — display is not
            // permission.
          }
          // "less than required minimum" = portfolio value is below subscription
          // amount. Matching prod: this is a WARNING, not a blocker. The backend
          // still calculates buy/sell trades with available amount. Parse the
          // shortfall info for display but do NOT block — let trades proceed.
          if (msgLower.contains('less than required minimum')) {
            final totalVal = data['totalValue'];
            if (totalVal != null && totalVal is num) {
              _portfolioCurrentValue = totalVal.toDouble();
            }
            final reqMatch = RegExp(
              r'required minimum amount \((\d+\.?\d*)\)',
            ).firstMatch(serverMessage);
            if (reqMatch != null) {
              _requiredMinimumAmount = double.tryParse(reqMatch.group(1)!);
            }
            debugPrint(
              '[RebalanceReview] Portfolio value below subscription — WARNING only (current=$_portfolioCurrentValue, required=$_requiredMinimumAmount)',
            );

            // INFORMATIONAL ONLY — never a blocker, with or without legs. The
            // share counts still match the model; a market-value dip below the
            // locked subscription does not invalidate the basket, and the
            // backend keeps calculating against the available amount. With no
            // legs the page falls through to its normal "already aligned"
            // state with this card explaining why. Mirrors Alphab2bapp
            // `checkPortfolioShortfall` ("Do NOT return").
            _lowAllowedBalance = true;
            debugPrint(
              '[RebalanceReview] Portfolio shortfall is informational — '
              'rendering ${_responseHasTrades(data) ? "fitted legs" : "aligned state"}',
            );
          }
          // ── Generic status=1 catch-all (matching prod isRebalanceErrorResponse) ──
          // Any unmatched status:1 with a message is an error — do NOT fall through
          // to empty buy/sell which would be treated as "already aligned".
          else if (serverStatus == 1) {
            _serverErrorMessage = serverMessage;
            debugPrint(
              '[RebalanceReview] Server status=1 error (unmatched): $serverMessage',
            );
            return null;
          }
        } else if (serverStatus == 1) {
          // status=1 with empty message — generic server error
          _serverErrorMessage =
              'Rebalance calculation failed. Please try again.';
          debugPrint('[RebalanceReview] Server status=1 error (no message)');
          return null;
        }

        // Extract CA pending info (matching alphab2b)
        final caPending = data['caPendingInfo'];
        if (caPending is List && caPending.isNotEmpty) {
          _caPendingInfo = caPending
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }

        // Extract unique_id for execution
        _calculatedUniqueId = data['uniqueId']?.toString();

        // Rebalance plan freeze: additive plan_id/plan_version (present only
        // when the server-side pilot flag is on for a real broker — absent
        // for DummyBroker probes and 0-action "already aligned" responses).
        _calculatedPlanId ??= data['plan_id']?.toString();
        _calculatedPlanVersion ??= data['plan_version'];

        final result = _parseServerActions(data);
        if (result.isNotEmpty) return result;

        // Server returned 0 buy/sell = portfolio already aligned.
        // Return empty list (not null) so _computeRebalanceActions can
        // detect "already aligned" and auto-mark as executed.
        debugPrint(
          '[RebalanceReview] Server returned 0 actions — portfolio aligned',
        );
        return [];
      }

      // A refusal (409 PUBLISHER_RECONCILIATION_PENDING, 503
      // RECONCILIATION_CHECK_UNAVAILABLE, …) carries the reason and the one
      // action that can clear it. Dropping it here showed "We could not
      // verify this rebalance with your broker. Reconnect or refresh" for a
      // barrier that a reconnect cannot clear (QA 2026-09-21, item 2: an
      // OPEN circuit-locked order, then a rolled-day claim).
      try {
        final refusal = jsonDecode(resp.body);
        if (refusal is Map) {
          final refusalMap = Map<String, dynamic>.from(refusal);
          _applyRebalanceContract(refusalMap);
          _applyAccountRecovery(refusalMap);
        }
      } catch (_) {
        // Keep the server sentence fallback for non-JSON/proxy refusals.
      }
      _serverErrorMessage = _refusalMessage(resp.body) ?? _serverErrorMessage;
    } catch (e) {
      debugPrint('[RebalanceReview] rebalanceCalculate error: $e');
    }
    return null;
  }

  /// The server's own sentence for a non-2xx calculate, with its next action.
  static String? _refusalMessage(String body) {
    try {
      final data = jsonDecode(body);
      if (data is! Map) return null;
      final message = (data['message'] ?? '').toString().trim();
      if (message.isEmpty) return null;
      final recovery = data['accountRecovery'];
      final label = recovery is Map && recovery['nextAction'] is Map
          ? (recovery['nextAction']['label'] ?? '').toString().trim()
          : '';
      final retry = data['retryAfterSeconds'];
      final hint = <String>[
        if (label.isNotEmpty) 'Next: $label.',
        if (retry is num && retry > 0)
          'We re-check automatically; try again in ${retry.round()}s.',
      ].join(' ');
      return hint.isEmpty ? message : '$message $hint';
    } catch (_) {
      return null;
    }
  }

  /// Re-call server-side calculation with the actual connected broker.
  /// Called at execution time when the initial DummyBroker call failed.
  Future<List<_RebalanceAction>?> _tryServerSideCalculationWithBroker(
    BrokerConnection broker,
  ) async {
    try {
      final modelId = _activeModelId;

      final advisor = widget.portfolio.advisor.isNotEmpty
          ? widget.portfolio.advisor
          : AqApiService.instance.advisorName;

      debugPrint(
        '[RebalanceReview] Re-calling rebalanceCalculate with real broker=${broker.broker}',
      );

      // Angel One rate limiting delay (matching web RebalanceCard.js)
      if (broker.broker.toLowerCase().contains('angel')) {
        await Future.delayed(const Duration(milliseconds: 1200));
      }

      final resp = await AqApiService.instance.rebalanceCalculate(
        userEmail: widget.email,
        modelName: widget.portfolio.modelName,
        advisor: advisor,
        modelId: modelId,
        userBroker: broker.broker,
        userFund: '0',
        flag: _rebalanceFlag,
        brokerCredentials: broker,
      );

      debugPrint(
        '[RebalanceReview] rebalanceCalculate (retry) status=${resp.statusCode}',
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = jsonDecode(resp.body);

        // This is the REAL-broker calculate — refresh uniqueId + frozen-plan
        // fields from THIS response (a plan minted against the earlier
        // DummyBroker probe, if any, belongs to a different broker/plan and
        // must not be reused — see the [frozenUniqueId] doc comment on
        // OrderExecutionService.executeOrders).
        _calculatedUniqueId =
            data['uniqueId']?.toString() ?? _calculatedUniqueId;
        _applyRebalanceContract(data);
        _calculatedPlanId ??= data['plan_id']?.toString();
        _calculatedPlanVersion ??= data['plan_version'];
        _applyFundingDisclosure(data);
        if (_contractBlocking && !_fundingConsentRequired) return null;

        final result = _parseServerActions(data);
        if (result.isNotEmpty) return result;
      }
    } catch (e) {
      debugPrint('[RebalanceReview] rebalanceCalculate (retry) error: $e');
    }
    return null;
  }

  static bool _responseHasTrades(Map<String, dynamic> data) {
    bool nonEmpty(dynamic value) =>
        (value is List && value.isNotEmpty) ||
        (value is Map && value.isNotEmpty);
    final contract = data['rebalanceContract'];
    if (contract is Map) {
      final legs = contract['plan'] is Map ? contract['plan']['legs'] : null;
      if (legs is List && legs.isNotEmpty) return true;
    }
    return nonEmpty(data['buy']) || nonEmpty(data['sell']);
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  /// Read the non-blocking funding disclosure from a calculate response.
  ///
  /// `additionalFundsRequired` / `fundingGapToday` describe a basket that the
  /// backend ALREADY fitted to available funds — they explain the remainder,
  /// they do not block the orders on screen. The buying power quoted must be
  /// the MODEL-ADMITTED figure (margin projection → calculation cash →
  /// verified model cash), never whole-account broker cash, which can belong
  /// to another portfolio and makes a correctly-fitted basket look broken
  /// (Alphab2bapp b0c36ff, 2026-09-17).
  void _applyFundingDisclosure(Map<String, dynamic> data) {
    _additionalFundsRequired = _asDouble(data['additionalFundsRequired']);
    _fundingGapToday = _asDouble(data['fundingGapToday']);
    _fundingAdjusted = data['fundingAdjusted'] == true;
    _heldBackLegs = parseHeldBackLegs(data);
    final margin = data['marginProjection'];
    final marginMap = margin is Map
        ? Map<String, dynamic>.from(margin)
        : const <String, dynamic>{};
    // `verifiedModelCash` is LAST on purpose and is a poor proxy for
    // buying power: it means "cash already verified as belonging to this
    // model", which is 0 on every first deployment. Falling through to it
    // rendered "Buying Power Available Rs 0" on a calculation that had in
    // fact admitted Rs 630.49 to the model, and contradicted the funding
    // modal one tap later, which quoted the correct figure (2026-09-18 tidi
    // report, prikc1333 / Bluechip Fund / Dhan). `cashAllocatedToModel` and
    // `activeBudget` are the model-ADMITTED figures for this calculation,
    // so they belong ahead of it. Still never the whole-account broker
    // cash totals — that money can belong to another portfolio, and
    // quoting it makes a correctly-fitted basket look broken
    // (Alphab2bapp b0c36ff). The guard test greps for those field names,
    // so they must not appear in this file at all, comments included.
    _modelBuyingPower =
        _asDouble(marginMap['estBuyingPowerToday']) ??
        _asDouble(marginMap['estBuyingPowerAfterSettlement']) ??
        _asDouble(data['calculationCashAvailable']) ??
        _asDouble(data['cashAllocatedToModel']) ??
        _asDouble(data['activeBudget']) ??
        _asDouble(data['verifiedModelCash']);
  }

  void _applyRebalanceContract(Map<String, dynamic> data) {
    final raw = data['rebalanceContract'];
    if (raw is! Map || raw['schemaVersion'] != 1) return;
    final contract = Map<String, dynamic>.from(raw);
    final plan = contract['plan'] is Map
        ? Map<String, dynamic>.from(contract['plan'])
        : <String, dynamic>{};
    final action = contract['customerAction'] is Map
        ? Map<String, dynamic>.from(contract['customerAction'])
        : <String, dynamic>{};
    final presentation = contract['presentation'] is Map
        ? Map<String, dynamic>.from(contract['presentation'])
        : <String, dynamic>{};
    _contractActionCode = action['code']?.toString();
    _contractActionLabel = action['label']?.toString();
    _contractTitle = presentation['title']?.toString();
    _contractBlocking = action['blocking'] == true;

    final fundingReview = RebalanceFundingReview.fromResponse(data);
    _fundingConsentRequired = fundingReview.required;
    _fundingReviewVisible = fundingReview.show;
    _canContinueWithAvailableFunds =
        fundingReview.canContinueWithAvailableFunds;
    _canAttemptWithInsufficientFunds =
        fundingReview.canAttemptWithInsufficientFunds;
    _fundingDesiredAmount = fundingReview.desiredAmount;
    _fundingFundedAmount = fundingReview.fundedAmount;
    _fundingShortfall = fundingReview.shortfall;
    _fundingAvailableCash = fundingReview.availableCash;
    _fundingInvestedValue = fundingReview.investedValue;
    _noActionRequired = _contractActionCode == 'NONE';
    _calculatedPlanId = plan['id']?.toString();
    _calculatedPlanVersion = plan['version'];
    _calculatedPlanHash =
        plan['hash']?.toString() ?? data['plan_hash']?.toString();
    if (_contractBlocking) {
      _serverErrorMessage =
          presentation['message']?.toString().isNotEmpty == true
          ? presentation['message'].toString()
          : _contractTitle ?? 'This rebalance needs verification.';
    } else {
      _serverErrorMessage = null;
    }
  }

  void _applyAccountRecovery(Map<String, dynamic> data) {
    final recovery = data['accountRecovery'];
    if (recovery is! Map || recovery['blocked'] != true) return;
    final nextAction = recovery['nextAction'];
    if (nextAction is! Map || nextAction['code'] != 'refresh') return;
    _contractBlocking = true;
    _contractActionCode = 'REFRESH_REPAIR';
    _contractActionLabel =
        nextAction['label']?.toString().trim().isNotEmpty == true
        ? nextAction['label'].toString()
        : 'Refresh order status';
    _contractTitle = 'This rebalance needs attention.';
  }

  Future<void> _openContractInvestmentUpdate() async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => InvestmentModal(
          portfolio: widget.portfolio,
          email: widget.email,
          brokerName: _connectedBroker?.broker,
          updateAmountOnly: true,
        ),
      ),
    );
    if (!mounted || updated != true) return;
    setState(() {
      loading = true;
      actions = [];
      _serverErrorMessage = null;
      _contractActionCode = null;
      _contractActionLabel = null;
      _contractTitle = null;
      _contractBlocking = false;
      _fundingConsentRequired = false;
      _fundingReviewVisible = false;
      _canContinueWithAvailableFunds = false;
      _canAttemptWithInsufficientFunds = false;
      _subscriptionAmountNotSet = false;
      _lowAllowedBalance = false;
      _lowAllowedBalanceBlocking = false;
      _alreadyExecuted = false;
    });
    await _initRebalance();
  }

  /// Parse server response from POST /rebalance/calculate.
  /// Handles two formats returned by the CCXT server:
  ///   Array format: { buy: [{symbol, quantity, exchange, price}], sell: [...] }
  ///   Object format: { buy: {"SYMBOL": qty}, sell: {"SYMBOL": qty} }
  /// Filters out CASH-EQ (not a real tradeable stock, per rgx_app).
  List<_RebalanceAction> _parseServerActions(Map<String, dynamic> data) {
    final List<_RebalanceAction> result = [];
    final contractLegs = data['rebalanceContract'] is Map
        ? (data['rebalanceContract']['plan']?['legs'] as List?)
        : null;
    final rawBuy = contractLegs == null
        ? data['buy']
        : contractLegs
              .where(
                (row) =>
                    row is Map &&
                    row['transactionType']?.toString().toUpperCase() == 'BUY',
              )
              .toList();
    final rawSell = contractLegs == null
        ? data['sell']
        : contractLegs
              .where(
                (row) =>
                    row is Map &&
                    row['transactionType']?.toString().toUpperCase() == 'SELL',
              )
              .toList();

    void addActions(dynamic raw, _ActionType type) {
      if (raw is List) {
        for (final item in raw) {
          if (item is! Map) continue;
          final symbol = (item['tradingSymbol'] ?? item['symbol'] ?? '')
              .toString();
          if (symbol.isEmpty || symbol.contains('CASH-EQ')) continue;
          result.add(
            _RebalanceAction(
              symbol: symbol,
              exchange:
                  (item['exchange'] ?? (symbol.endsWith('-EQ') ? 'NSE' : 'BSE'))
                      .toString(),
              type: type,
              quantity: _toInt(item['quantity']) ?? 0,
              price: _toDouble(item['price']) ?? 0,
              token: item['token']?.toString(),
              isCaPending: item['isCaPending'] == true,
              zerodhaTradeId: item['zerodhaTradeId']?.toString(),
            ),
          );
        }
      } else if (raw is Map) {
        for (final entry in raw.entries) {
          final symbol = entry.key.toString();
          if (symbol.isEmpty || symbol.contains('CASH-EQ')) continue;
          final qty = _toInt(entry.value) ?? 0;
          result.add(
            _RebalanceAction(
              symbol: symbol,
              exchange: symbol.endsWith('-EQ') ? 'NSE' : 'BSE',
              type: type,
              quantity: qty,
              price: 0,
            ),
          );
        }
      }
    }

    addActions(rawSell, _ActionType.sell);
    addActions(rawBuy, _ActionType.buy);

    debugPrint(
      '[RebalanceReview] Parsed server actions: ${result.length} (sell=${result.where((a) => a.type == _ActionType.sell).length}, buy=${result.where((a) => a.type == _ActionType.buy).length})',
    );
    return result;
  }

  /// Client-side fallback when server calculation is unavailable.
  /// Unlike the old logic, this does NOT produce HOLD actions (matching rgx_app).
  /// For new subscribers (never executed), all stocks are BUY.
  // Retained only to decode historical local data; Release A never calls it
  // for an executable plan.
  // ignore: unused_element
  List<_RebalanceAction> _computeClientSideActions(
    List<RebalanceHistoryEntry> history,
  ) {
    final latest = history.last;
    final previous = history.length > 1 ? history[history.length - 2] : null;

    // Check if user has ever executed a rebalance for this portfolio
    final execForUser = latest.getExecutionForUser(widget.email);
    final neverExecuted =
        execForUser == null ||
        execForUser.status.toLowerCase() == 'toexecute' ||
        execForUser.status.toLowerCase() == 'pending';

    final Map<String, PortfolioStock> previousStocks = {};
    if (previous != null) {
      for (final s in previous.adviceEntries) {
        previousStocks[s.symbol] = s;
      }
    }

    final latestMap = <String, PortfolioStock>{};
    for (final s in latest.adviceEntries) {
      latestMap[s.symbol] = s;
    }

    final allSymbols = <String>{...latestMap.keys, ...previousStocks.keys};

    final List<_RebalanceAction> computed = [];

    for (final symbol in allSymbols) {
      // Filter out CASH-EQ — not a real tradeable stock (same as rgx_app)
      if (symbol.contains('CASH-EQ')) continue;

      final inLatest = latestMap.containsKey(symbol);
      final inPrevious = previousStocks.containsKey(symbol);

      if (inLatest && !inPrevious) {
        // New stock → BUY (skip if already held from partial execution)
        final alreadyHeld =
            widget.heldSymbols?.contains(symbol.toUpperCase()) ?? false;
        if (!alreadyHeld) {
          computed.add(
            _RebalanceAction(
              symbol: symbol,
              exchange: latestMap[symbol]!.exchange ?? 'NSE',
              type: _ActionType.buy,
              quantity: 0,
              price: latestMap[symbol]!.price ?? 0,
            ),
          );
        }
      } else if (!inLatest && inPrevious) {
        // Removed stock → SELL
        computed.add(
          _RebalanceAction(
            symbol: symbol,
            exchange: previousStocks[symbol]?.exchange ?? 'NSE',
            type: _ActionType.sell,
            quantity: 0,
            price: previousStocks[symbol]?.price ?? 0,
          ),
        );
      } else if (inLatest && inPrevious) {
        final newWeight = latestMap[symbol]!.weight;
        final oldWeight = previousStocks[symbol]?.weight ?? 0;
        final weightDiff = newWeight - oldWeight;

        if (neverExecuted && newWeight > 0) {
          // User never executed → they need to BUY everything in the portfolio
          // BUT skip stocks they already hold from a partial previous execution
          final alreadyHeld =
              widget.heldSymbols?.contains(symbol.toUpperCase()) ?? false;
          if (!alreadyHeld) {
            computed.add(
              _RebalanceAction(
                symbol: symbol,
                exchange: latestMap[symbol]!.exchange ?? 'NSE',
                type: _ActionType.buy,
                quantity: 0,
                price: latestMap[symbol]!.price ?? 0,
              ),
            );
          }
        } else if (weightDiff > 0.01) {
          computed.add(
            _RebalanceAction(
              symbol: symbol,
              exchange: latestMap[symbol]!.exchange ?? 'NSE',
              type: _ActionType.buy,
              quantity: 0,
              price: latestMap[symbol]!.price ?? 0,
            ),
          );
        } else if (weightDiff < -0.01) {
          computed.add(
            _RebalanceAction(
              symbol: symbol,
              exchange: latestMap[symbol]!.exchange ?? 'NSE',
              type: _ActionType.sell,
              quantity: 0,
              price: latestMap[symbol]!.price ?? 0,
            ),
          );
        }
        // No HOLD — stocks with unchanged weight and already executed are
        // simply not shown, matching rgx_app behavior.
      }
    }

    // Sort: sells first, then buys
    computed.sort((a, b) {
      final order = {_ActionType.sell: 0, _ActionType.buy: 1};
      return (order[a.type] ?? 2).compareTo(order[b.type] ?? 2);
    });

    return computed;
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// Fetch full rebalance history with adviceEntries from the strategy
  /// details endpoint or subscribed-strategies endpoint.
  Future<List<RebalanceHistoryEntry>?> _fetchEnrichedHistory() async {
    // 1. Try strategy details endpoint (has full rebalanceHistory)
    try {
      CacheService.instance.invalidate(
        'aq/model-portfolio/strategy:${widget.portfolio.modelName}',
      );
      final resp = await AqApiService.instance.getStrategyDetails(
        widget.portfolio.modelName,
      );
      debugPrint(
        '[RebalanceReview] getStrategyDetails status=${resp.statusCode}',
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final raw = data is Map<String, dynamic> ? data : <String, dynamic>{};
        final strategyPortfolio = ModelPortfolio.fromJson(raw);
        if (strategyPortfolio.rebalanceHistory.isNotEmpty &&
            strategyPortfolio.rebalanceHistory.last.adviceEntries.isNotEmpty) {
          debugPrint(
            '[RebalanceReview] Got ${strategyPortfolio.rebalanceHistory.length} entries from strategy details, latest has ${strategyPortfolio.rebalanceHistory.last.adviceEntries.length} advice entries',
          );
          return strategyPortfolio.rebalanceHistory;
        }
      }
    } catch (e) {
      debugPrint('[RebalanceReview] getStrategyDetails error: $e');
    }

    // 2. Fallback: try subscribed-strategies endpoint
    try {
      CacheService.instance.invalidate(
        'aq/model-portfolio/subscribed:${widget.email}',
      );
      final resp = await AqApiService.instance.getSubscribedStrategies(
        widget.email,
      );
      debugPrint(
        '[RebalanceReview] getSubscribedStrategies status=${resp.statusCode}',
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final List<dynamic> list = data is List
            ? data
            : (data is Map
                  ? (data['subscribedPortfolios'] ??
                        data['data'] ??
                        data['strategies'] ??
                        [])
                  : []);
        for (final item in list) {
          if (item is! Map) continue;
          final portfolio = ModelPortfolio.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (portfolio.modelName == widget.portfolio.modelName &&
              portfolio.rebalanceHistory.isNotEmpty &&
              portfolio.rebalanceHistory.last.adviceEntries.isNotEmpty) {
            debugPrint(
              '[RebalanceReview] Got ${portfolio.rebalanceHistory.length} entries from subscribed-strategies, latest has ${portfolio.rebalanceHistory.last.adviceEntries.length} advice entries',
            );
            return portfolio.rebalanceHistory;
          }
        }
      }
    } catch (e) {
      debugPrint('[RebalanceReview] getSubscribedStrategies error: $e');
    }

    debugPrint('[RebalanceReview] Could not fetch enriched rebalance history');
    return null;
  }

  void _scrollToCheckbox() {
    setState(() => _highlightCheckbox = true);
    // Scroll precisely to the checkbox widget rather than maxScrollExtent.
    // The ListView has `SizedBox(height: 80)` below the checkbox, so
    // animating to `maxScrollExtent` overshoots the checkbox and lands at
    // the blank space / bottom CTA — user saw nothing move (Bugs-Prod #5).
    // `Scrollable.ensureVisible` with `alignment: 0.2` places the checkbox
    // roughly 20% from the top of the viewport, well inside the user's
    // field of view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _checkboxKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
          alignment: 0.2,
        );
      } else if (_scrollController.hasClients) {
        // Fallback: if the checkbox hasn't mounted yet, scroll toward the
        // end minus the trailing spacer + bottom CTA padding.
        final target = (_scrollController.position.maxScrollExtent - 160).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  Future<void> _executeRebalance() async {
    // An empty or failed calculation is never executable. In particular this
    // guard runs before broker validation, preventing the old second broker
    // prompt after a DummyBroker calculation failure.
    if (!_hasExecutableActions) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('There are no verified trades to execute.'),
          ),
        );
      }
      return;
    }
    if (!termsAccepted || _alreadyExecuted) return;
    if (_fundingConsentRequired) {
      // The customer has to make the funding decision before anything is
      // placed. Mirrors Alphab2bapp `handleExecute` → `showFundingDecision`.
      await _showFundingDecision();
      return;
    }
    if (_contractActionCode != null && _contractActionCode != 'EXECUTE') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _contractActionLabel ?? 'This rebalance needs attention.',
            ),
          ),
        );
      }
      return;
    }

    // --- DummyBroker mode: skip broker check, go directly to confirmation ---
    if (_isDummyBrokerMode) {
      await _executeDummyBrokerOrders();
      return;
    }

    // --- Broker pre-check ---
    final resolvedBroker = await _checkBrokerConnection();
    if (resolvedBroker == null || !mounted) return;
    // Reassignable: the funds probe below may swap in fresher canonical
    // credentials for the same broker.
    var connectedBroker = resolvedBroker;

    // --- Funds check (matching alphab2b RebalanceCard.js fetchFunds) ---
    try {
      var fundsResp = await _fetchFundsFor(connectedBroker);
      var fundsStatus = _fundsStatusOf(fundsResp);
      // status 1 or 2 means token expired (matching alphab2b)
      if (fundsStatus == 1 || fundsStatus == 2) {
        // Same-broker OAuth refresh invariant (RN 6035f9f, 2026-09-17):
        // broker identity equality is not credential freshness proof. The
        // connection we probed may be a snapshot captured BEFORE a reconnect
        // (cached `_connectedBroker`, or a stale sheet result). Re-read the
        // canonical credentials once; if the token rotated, repeat the probe
        // with the fresh token before telling the customer their session
        // expired seconds after a successful reconnect.
        final fresh = await _readCanonicalCredentials(connectedBroker.broker);
        final tokenRotated =
            fresh != null &&
            (fresh.jwtToken ?? '').isNotEmpty &&
            fresh.jwtToken != connectedBroker.jwtToken;
        if (tokenRotated) {
          debugPrint(
            '[RebalanceReview] funds probe used a stale token for '
            '${connectedBroker.broker}; retrying with canonical credentials',
          );
          fundsResp = await _fetchFundsFor(fresh);
          fundsStatus = _fundsStatusOf(fundsResp);
          if (fundsStatus != 1 && fundsStatus != 2) {
            _connectedBroker = fresh;
            connectedBroker = fresh;
          }
        }
      }
      if (fundsStatus == 1 || fundsStatus == 2) {
        if (mounted) {
          _fundsCheckFailed = true;
          await _showTokenExpiredDialog(connectedBroker.broker);
        }
        return;
      }
    } catch (e) {
      debugPrint('[RebalanceReview] fetchFunds error: $e');
      // Don't block execution if funds check fails
    }

    if (!mounted) return;

    // --- Validate broker match ---
    if (latestRebalance != null) {
      final execForUser = latestRebalance!.getExecutionForUser(widget.email);
      if (execForUser != null) {
        final execBroker = execForUser.userBroker ?? '';
        if (execBroker.isNotEmpty &&
            execBroker != 'DummyBroker' &&
            execBroker.toLowerCase() != connectedBroker.broker.toLowerCase()) {
          final proceed = await _showBrokerMismatchDialog(
            execBroker,
            connectedBroker.broker,
          );
          if (proceed != true || !mounted) return;
        }
      }
    }

    // ── Re-compute with real broker (rgx_app calls /rebalance/calculate at
    //    execute time with the actual broker, not DummyBroker) ──
    List<_RebalanceAction> execActions = actions;
    if (!_serverCalculated) {
      // Initial page load failed to get server data — retry now with real broker.
      final freshActions = await _tryServerSideCalculationWithBroker(
        connectedBroker,
      );
      if (freshActions != null && freshActions.isNotEmpty) {
        execActions = freshActions;
        _serverCalculated = true;
        if (mounted) setState(() => actions = freshActions);
      }
    }

    // Generate orders from actions.
    // Matching prod: quantities come from /rebalance/calculate (NET = target - current).
    // Frontend uses them as-is — no defaulting to 1.
    final orders = <Map<String, dynamic>>[];

    for (final action in execActions) {
      final qty = action.quantity;
      if (qty <= 0) continue;

      orders.add({
        'symbol': action.symbol,
        'exchange': action.exchange,
        'transactionType': action.type == _ActionType.buy ? 'BUY' : 'SELL',
        'quantity': qty,
        'orderType': 'MARKET',
        'productType': 'CNC',
        'price': action.price,
        if (action.token != null) 'token': action.token,
        if (action.isCaPending) 'isCaPending': true,
        if (action.zerodhaTradeId != null)
          'zerodhaTradeId': action.zerodhaTradeId,
      });
    }

    if (orders.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              !_serverCalculated
                  ? 'Could not calculate quantities. Please try again during market hours.'
                  : 'No trades required for this rebalance.',
            ),
            backgroundColor: !_serverCalculated ? Colors.orange.shade700 : null,
          ),
        );
      }
      return;
    }

    // --- CA Pending repair: verify shares credited at broker ---
    // (matching prod UpdateRebalanceModal.js checkCaPendingRepair)
    final caPendingOrders = orders
        .where((o) => o['isCaPending'] == true)
        .toList();
    if (caPendingOrders.isNotEmpty && connectedBroker != null) {
      try {
        final symbols = caPendingOrders
            .map(
              (o) => <String, String>{
                'symbol': (o['symbol'] ?? '').toString(),
                'exchange': (o['exchange'] ?? 'NSE').toString(),
              },
            )
            .toList();

        final holdingsResp = await AqApiService.instance.checkBrokerHoldings(
          userEmail: widget.email,
          userBroker: connectedBroker.broker,
          symbols: symbols,
          apiKey: connectedBroker.apiKey,
          secretKey: connectedBroker.secretKey,
          accessToken: connectedBroker.jwtToken,
          clientCode: connectedBroker.clientCode,
        );

        if (holdingsResp.statusCode == 200 && mounted) {
          final data = jsonDecode(holdingsResp.body);
          final shortfall = data['shortfall'] ?? data['missing'] ?? [];
          if (shortfall is List && shortfall.isNotEmpty) {
            final proceed = await _showCaPendingShortfallDialog(shortfall);
            if (proceed != true || !mounted) return;
          }
        }
      } catch (e) {
        debugPrint('[RebalanceReview] checkBrokerHoldings error: $e');
      }
    }

    // --- Holdings validation: filter sell orders with 0 broker holdings ---
    final hasSellOrders = orders.any((o) => o['transactionType'] == 'SELL');
    if (hasSellOrders) {
      try {
        final holdingsResp = await AqApiService.instance.getBrokerHoldings(
          email: widget.email,
          broker: connectedBroker.broker,
        );
        if (holdingsResp.statusCode == 200) {
          final holdingsData = jsonDecode(holdingsResp.body);
          final holdingsList = _parseBrokerHoldings(holdingsData);

          // CRITICAL: only filter if we got a non-empty holdings map.
          // An empty map means the API returned an unexpected format —
          // trust server-side validation instead of filtering out all sells.
          if (holdingsList.isNotEmpty) {
            final removedSymbols = <String>[];
            orders.removeWhere((order) {
              if (order['transactionType'] != 'SELL') return false;
              final sym = (order['symbol'] ?? '').toString();
              final held =
                  holdingsList[sym] ?? holdingsList[_normalizeSymbol(sym)] ?? 0;
              if (held <= 0) {
                removedSymbols.add(sym);
                return true;
              }
              return false;
            });

            if (removedSymbols.isNotEmpty && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    "Removed ${removedSymbols.length} sell order(s) — not held in ${connectedBroker.broker}: "
                    "${removedSymbols.join(', ')}",
                  ),
                  duration: const Duration(seconds: 5),
                  backgroundColor: Colors.orange.shade700,
                ),
              );
            }
          } else {
            debugPrint(
              '[RebalanceReview] Holdings API returned 200 but empty/unparseable — '
              'skipping client-side sell filter, trusting server validation.',
            );
          }
        } else {
          // Non-200 from holdings API → log warning but don't block.
          debugPrint(
            '[RebalanceReview] Holdings API returned ${holdingsResp.statusCode} '
            'for ${connectedBroker.broker} — relying on qty=0 pre-filter only.',
          );
        }
      } catch (e) {
        debugPrint('[RebalanceReview] Holdings validation error: $e');
      }

      if (!mounted) return;

      if (orders.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("No valid trades remaining after holdings check."),
          ),
        );
        return;
      }
    }

    // --- EDIS / DDPI / TPIN check for all brokers with sell orders ---
    final hasSellOrdersAfterFilter = orders.any(
      (o) => o['transactionType'] == 'SELL',
    );
    final brokerLower = connectedBroker.broker.toLowerCase();
    // DummyBroker doesn't need real EDIS authorization
    final needsEdisCheck =
        hasSellOrdersAfterFilter && brokerLower != 'dummybroker';

    if (needsEdisCheck) {
      // Work with a potentially-refreshed broker object.
      BrokerConnection effectiveBroker = connectedBroker;

      // For Zerodha: call save-ddpi-status so the server updates
      // is_authorized_for_sell based on today's TPIN session, then re-fetch
      // fresh broker data before deciding whether to show the auth page.
      if (brokerLower == 'zerodha' &&
          connectedBroker.apiKey != null &&
          connectedBroker.secretKey != null &&
          connectedBroker.jwtToken != null) {
        try {
          await AqApiService.instance.zerodhaSaveDdpiStatus(
            email: widget.email,
            apiKey: connectedBroker.apiKey!,
            secretKey: connectedBroker.secretKey!,
            accessToken: connectedBroker.jwtToken!,
          );
          // Re-fetch so we get the freshly-updated is_authorized_for_sell
          // and ddpi_status from the DB.
          final freshBroker = await _checkBrokerConnection();
          if (freshBroker != null) effectiveBroker = freshBroker;
        } catch (e) {
          debugPrint('[RebalanceReview] zerodhaSaveDdpiStatus error: $e');
        }
      }

      // Permanent DDPI (physical demat or DDPI POA) never expires.
      final hasPermanentDdpi =
          effectiveBroker.ddpiEnabled ||
          (effectiveBroker.ddpiStatus != null &&
              [
                'physical',
                'ddpi',
              ].contains(effectiveBroker.ddpiStatus!.toLowerCase()));

      // Determine if selling is authorized — matching prod UpdateRebalanceModal.js
      // per-broker EDIS/DDPI checks.
      bool canSell = false;

      if (brokerLower == 'zerodha') {
        // Zerodha: permanent DDPI or session-level TPIN authorization
        canSell = hasPermanentDdpi || effectiveBroker.isAuthorizedForSell;
      } else if (brokerLower == 'dhan') {
        // Dhan authorization is per holding and quantity. Read it immediately
        // before dispatch and check only the requested SELL legs.
        canSell = await _checkDhanEdisStatus(effectiveBroker, orders);
      } else if (brokerLower == 'angel one' || brokerLower == 'angelone') {
        // Prefer standing/session state, otherwise use Angel's live verify API.
        if (effectiveBroker.ddpiEnabled ||
            effectiveBroker.isAuthorizedForSell) {
          canSell = true;
        } else {
          final liveStatus = await _checkAngelOneEdisStatus(effectiveBroker);
          // An unavailable check is not proof that authorization is missing;
          // submit and let the broker return a classified refusal if needed.
          canSell = liveStatus != false;
        }
      } else if (brokerLower == 'fyers') {
        // Fyers exposes a standing DDPI flag as well as its session flow.
        canSell =
            effectiveBroker.ddpiEnabled || effectiveBroker.isAuthorizedForSell;
      } else {
        // Portal-authorized brokers (Upstox, ICICI, Kotak, HDFC, IIFL,
        // Motilal, Groww, Axis and AliceBlue) do not expose a reliable
        // pre-trade account-wide verdict. Preserve AlphaB2B parity: submit
        // SELLs first and open manual eDIS recovery only after an all-SELL
        // zero-fill refusal or an explicit broker classification. BUYs remain
        // withheld by the backend until the SELL phase succeeds.
        canSell = true;
      }

      if (!canSell) {
        if (!mounted) return;

        // Collect sell order details for brokers that need ISIN info (Dhan)
        final sellOrderDetails = orders
            .where((o) => o['transactionType'] == 'SELL')
            .toList();

        final edisResult = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => DdpiAuthPage(
              broker: effectiveBroker,
              sellOrders: sellOrderDetails,
              email: widget.email,
            ),
          ),
        );

        if (edisResult != true) {
          // User cancelled EDIS auth — abort execution
          return;
        }
        if (!mounted) return;

        // Dhan's CDSL callback only proves that its form closed. Broker-side
        // approval can propagate a few seconds later and is quantity-specific.
        // Never submit the basket from a checkbox/callback alone: wait for
        // Dhan to confirm every requested SELL quantity first.
        if (brokerLower == 'dhan') {
          final confirmed = await _waitForDhanEdisAuthorization(
            effectiveBroker,
            orders,
          );
          if (!confirmed) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Dhan has not confirmed all sell quantities yet. '
                  'Complete TPIN/eDIS for every sell and try again; no order was sent.',
                ),
                duration: Duration(seconds: 7),
              ),
            );
            return;
          }
        }
      }
    }

    // Resolve modelId from latest rebalance history
    final modelId = _activeModelId;

    // All real-broker model-portfolio execution goes through the shared
    // guarded orchestrator, matching AlphaB2B's canonical writer. Zerodha is
    // dispatched to the protected Publisher workflow; every other broker is
    // placed through /sdk/v1/orders/place-rebalance, including the backend
    // portfolio update, subscriber state and reconciliation-queue lifecycle.
    await _executeSdkRebalance(
      connectedBroker: connectedBroker,
      modelId: modelId,
      orders: orders,
    );
  }

  Future<void> _executeSdkRebalance({
    required BrokerConnection connectedBroker,
    required String modelId,
    required List<Map<String, dynamic>> orders,
  }) async {
    final uniqueId = (_calculatedUniqueId ?? '').trim();
    if (uniqueId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This calculation has no protected execution ID. Calculate the '
            'rebalance again before opening Kite.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final sdk = AqSdkScope.of(context);
    if (!sdk.ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Secure broker session is still loading. Please wait a moment '
            'and tap Execute again.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final clientAdviceId = _calculatedPlanId?.isNotEmpty == true
        ? '${_calculatedPlanId!}:$uniqueId'
        : uniqueId;
    final trades = <Map<String, dynamic>>[
      for (var index = 0; index < orders.length; index++)
        {...orders[index], 'clientTradeId': '$clientAdviceId:$index'},
    ];

    // The server refuses after 15:30 IST (MARKET_CLOSED) — say so before the
    // tap, not after a spinner. Holidays are the server's call; this only
    // covers the clock and the weekend, and the customer can still proceed.
    if (isNseClosedNow() && !await _confirmOutsideMarketHours()) return;

    try {
      if (mounted) setState(() => loading = true);
      await FirebaseCrashlytics.instance.setCustomKey(
        'rebalance_broker',
        connectedBroker.broker,
      );
      await FirebaseCrashlytics.instance.setCustomKey(
        'rebalance_phase',
        'execute_advice',
      );
      FirebaseCrashlytics.instance.log(
        'rebalance_execute_start legs=${trades.length}',
      );
      final result = await sdk.client.executeAdvice({
        'kind': 'mpRebalance',
        'clientAdviceId': clientAdviceId,
        'brokerName': connectedBroker.broker,
        'modelId': modelId,
        'modelName': widget.portfolio.modelName,
        'uniqueId': uniqueId,
        'advisor': widget.portfolio.advisor,
        if (_calculatedPlanId?.isNotEmpty == true) 'planId': _calculatedPlanId,
        if (_calculatedPlanVersion != null)
          'planVersion': _calculatedPlanVersion,
        if (_calculatedPlanHash?.isNotEmpty == true)
          'planHash': _calculatedPlanHash,
        'trades': trades,
      }, pollTimeoutMs: 45000);
      await FirebaseCrashlytics.instance.setCustomKey(
        'rebalance_phase',
        'execute_advice_complete',
      );

      if (!mounted) return;
      // The server refused before dispatch (MARKET_CLOSED, expired broker
      // session, drifted plan): nothing was placed, so there is no execution
      // to show. Stay here and say why. Until 2026-09-22 this pushed a
      // zero-row status page under "This order intent is already active…".
      if (result['notSent'] == true) {
        final recovery = result['recovery'];
        final message = recovery is Map
            ? (recovery['message'] ?? '').toString()
            : '';
        final reconnect =
            recovery is Map && recovery['recoveryAction'] == 'reconnect_broker';
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              message.isNotEmpty
                  ? message
                  : 'Your broker did not receive these orders. Nothing was placed.',
            ),
            backgroundColor: reconnect ? Colors.red.shade700 : Colors.orange,
            duration: const Duration(seconds: 6),
          ),
        );
        if (reconnect) {
          // The stored session is dead; the existing reconnect gate handles
          // the broker-specific form.
          _connectedBroker = null;
        }
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ExecutionStatusPage(
            portfolio: widget.portfolio,
            email: widget.email,
            orders: orders,
            modelId: modelId,
            modelName: widget.portfolio.modelName,
            advisor: widget.portfolio.advisor,
            caPendingInfo: _caPendingInfo,
            frozenUniqueId: _calculatedUniqueId,
            frozenPlanId: _calculatedPlanId,
            frozenPlanVersion: _calculatedPlanVersion,
            brokerName: connectedBroker.broker,
            sdkResult: result,
            priorOrderResults: widget.priorOrderResults,
            heldBackLegs: [for (final leg in _heldBackLegs) leg.toJson()],
          ),
        ),
      );
    } on OrchestrationError catch (error) {
      if (!mounted) return;
      if (error.code != 'user_cancelled') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
      setState(() => loading = false);
    } on SdkRequestError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.detail ?? 'Broker execution failed (${error.code}).',
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
      setState(() => loading = false);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Broker execution could not start: $error'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      setState(() => loading = false);
    }
  }

  Future<bool> _confirmOutsideMarketHours() async {
    if (!mounted) return false;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Market is closed'),
        content: const Text(
          'NSE trades Monday to Friday, 09:15–15:30 IST. Orders placed now '
          'will be refused by the broker. Come back during market hours, or '
          'continue if you know the market is open today.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('OK'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continue anyway'),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  /// Check broker connection before execution. Returns a connected broker or null.
  Future<BrokerConnection?> _checkBrokerConnection() async {
    // Short-circuit: if _connectedBroker was already resolved upstream
    // (via widget.brokerConnection or _prefetchBroker) and is still effectively
    // connected, reuse it. Prevents a second broker-selection modal from firing
    // on Execute tap when one already fired on page load.
    if (_connectedBroker != null &&
        _connectedBroker!.broker != 'DummyBroker' &&
        _connectedBroker!.isEffectivelyConnected) {
      debugPrint(
        '[RebalanceReview] _checkBrokerConnection: reusing cached _connectedBroker=${_connectedBroker!.broker}',
      );
      return _connectedBroker;
    }

    try {
      // ── Step 1: Check user-level broker status (matching prod refreshBrokerStatus) ──
      AqApiService.instance.invalidateUserCache();
      final read = await AqApiService.instance
          .readUserDetails(widget.email)
          .timeout(const Duration(seconds: 10));

      // An UNREADABLE canonical record is not evidence that the account is
      // brokerless. Opening the all-broker picker here would silently
      // discard the customer's saved selection on a transient read failure
      // (RN port 1d5a943, 2026-09-17: `refreshFailed` → "Unable to verify
      // broker connection", selection preserved). Ask them to retry
      // instead; the selection is untouched.
      if (read.failed) {
        debugPrint(
          '[RebalanceReview] _checkBrokerConnection: canonical user read '
          'failed (${read.error}) — preserving selection, not opening picker',
        );
        _showBrokerRefreshFailed();
        return null;
      }
      final userDetails = read.user;

      final currentBroker = userDetails?['user_broker'];
      final brokerStatus = userDetails?['connect_broker_status'];

      // Matching prod: if broker undefined or status !== "connected" → show modal
      if (currentBroker == null ||
          currentBroker == 'DummyBroker' ||
          brokerStatus != 'connected') {
        if (!mounted) return null;
        final result = await BrokerSelectionPage.show(
          context,
          email: widget.email,
        );
        if (result != null) _connectedBroker = result;
        return result;
      }

      // ── Step 2: Fetch actual broker credentials ──
      CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
      final response = await AqApiService.instance.getConnectedBrokers(
        widget.email,
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final rawData = data['data'];
        final List<dynamic> brokerList;
        if (rawData is List) {
          brokerList = rawData;
        } else if (rawData is Map) {
          brokerList = rawData['connected_brokers'] ?? [];
        } else {
          brokerList = data['connected_brokers'] ?? [];
        }
        final connected = brokerList
            .map((e) => BrokerConnection.fromJson(e))
            .where((b) => b.isEffectivelyConnected && b.broker != 'DummyBroker')
            .toList();

        if (connected.isNotEmpty) {
          _connectedBroker = connected.first;
          return _connectedBroker;
        }
      }
    } catch (e) {
      debugPrint('[RebalanceReview] _checkBrokerConnection error: $e');
    }

    // No connected broker — open broker selection modal
    if (!mounted) return null;
    final result = await BrokerSelectionPage.show(context, email: widget.email);
    if (result != null) _connectedBroker = result;
    return result;
  }

  /// Canonical-user read failed mid-flow. Preserve the current broker
  /// selection and ask for a retry — never reinterpret unreadability as
  /// "no broker" (see `_checkBrokerConnection`).
  void _showBrokerRefreshFailed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Unable to verify broker connection. Please retry. '
          'Your broker selection was not changed.',
        ),
        backgroundColor: Colors.orange.shade800,
      ),
    );
  }

  /// Show warning dialog when execution broker doesn't match connected broker.
  Future<bool?> _showBrokerMismatchDialog(
    String executionBroker,
    String connectedBroker,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Colors.orange.shade700,
              size: 24,
            ),
            const SizedBox(width: 8),
            const Text("Broker Mismatch", style: TextStyle(fontSize: 18)),
          ],
        ),
        content: Text(
          "This rebalance was set up for $executionBroker, but you are "
          "currently connected to $connectedBroker.\n\n"
          "Orders will be placed through $connectedBroker.",
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey.shade700,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              "Cancel",
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text("Continue Anyway"),
          ),
        ],
      ),
    );
  }

  /// Show warning when CA pending stocks have a shortfall at broker.
  /// (matching prod UpdateRebalanceModal.js CA pending repair warning modal)
  Future<bool?> _showCaPendingShortfallDialog(List<dynamic> shortfall) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Colors.orange.shade700,
              size: 24,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                "Shares Not Yet Credited",
                style: TextStyle(fontSize: 17),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Some stocks from a recent corporate action have not been "
              "credited to your broker yet. Proceeding may result in rejected orders.",
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            ...shortfall
                .take(5)
                .map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      "\u2022 ${s is Map ? (s['symbol'] ?? s) : s}",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade800,
                      ),
                    ),
                  ),
                ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              "Cancel",
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text("Proceed Anyway"),
          ),
        ],
      ),
    );
  }

  /// Live Dhan EDIS status check — matching prod UpdateRebalanceModal.js:
  ///   if (!dhanEdisStatus?.data?.length || dhanEdisStatus?.data?.some(h => h.edis === false))
  /// Returns true if all holdings are EDIS-authorized.
  Future<bool> _checkDhanEdisStatus(
    BrokerConnection broker,
    List<Map<String, dynamic>> orders,
  ) async {
    try {
      final clientId = broker.clientCode ?? '';
      final accessToken = broker.jwtToken ?? '';
      if (clientId.isEmpty || accessToken.isEmpty) return false;

      final resp = await AqApiService.instance.getDhanEdisStatus(
        clientId: clientId,
        accessToken: accessToken,
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        return dhanEdisCoversSellOrders(data, orders);
      }
    } catch (e) {
      debugPrint('[RebalanceReview] Dhan EDIS status check error: $e');
    }
    return false;
  }

  Future<bool> _waitForDhanEdisAuthorization(
    BrokerConnection broker,
    List<Map<String, dynamic>> orders,
  ) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      if (await _checkDhanEdisStatus(broker, orders)) return true;
      if (attempt < 3) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return false;
  }

  Future<bool?> _checkAngelOneEdisStatus(BrokerConnection broker) async {
    try {
      final clientId = broker.clientCode ?? '';
      final accessToken = broker.jwtToken ?? '';
      if (clientId.isEmpty || accessToken.isEmpty) return null;
      final response = await AqApiService.instance.angelOneVerifyDis(
        clientId: clientId,
        jwtToken: accessToken,
        email: widget.email,
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      return data is Map && data['edis'] == true;
    } catch (error) {
      debugPrint('[RebalanceReview] Angel One EDIS check unavailable: $error');
      return null;
    }
  }

  /// Parse broker holdings response into a symbol → quantity map.
  Map<String, double> _parseBrokerHoldings(dynamic data) {
    final holdings = <String, double>{};
    List<dynamic> list = [];

    if (data is List) {
      list = data;
    } else if (data is Map) {
      // Try nested shapes in order of specificity:
      //   1. { data: { holdings: [...] } }  ← real backend response
      //   2. { data: [...] }
      //   3. { holdings: [...] }
      //   4. Fallback to empty
      final d = data['data'];
      if (d is Map && d['holdings'] is List) {
        list = d['holdings'];
      } else if (d is List) {
        list = d;
      } else if (data['holdings'] is List) {
        list = data['holdings'];
      }
    }

    for (final h in list) {
      if (h is! Map) continue;
      final symbol =
          (h['tradingsymbol'] ?? h['tradingSymbol'] ?? h['symbol'] ?? '')
              .toString();
      final qty = (h['quantity'] ?? h['qty'] ?? h['t1_quantity'] ?? 0);
      final dQty = (qty is num)
          ? qty.toDouble()
          : double.tryParse(qty.toString()) ?? 0;
      if (symbol.isNotEmpty) {
        holdings[symbol] = (holdings[symbol] ?? 0) + dQty;
        // Also store normalized version
        holdings[_normalizeSymbol(symbol)] =
            (holdings[_normalizeSymbol(symbol)] ?? 0) + dQty;
      }
    }
    return holdings;
  }

  /// Normalize a trading symbol: strip exchange suffixes like -EQ, .NS etc.
  String _normalizeSymbol(String symbol) {
    return symbol
        .replaceAll(RegExp(r'[-.]EQ$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.NS$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.BSE$', caseSensitive: false), '')
        .trim();
  }

  /// Execute orders in DummyBroker mode (matching alphab2b DummyBrokerHoldingConfirmation.js)
  /// Uses OrderExecutionService.executeDummyBrokerOrders which calls:
  ///   1. POST /rebalance/process-trade (user_broker: "DummyBroker")
  ///   2. PUT  /rebalance/update/subscriber-execution
  ///   3. POST /rebalance/add-user/status-check-queue
  /// Does NOT navigate to ExecutionStatusPage — trades are just recorded.
  Future<void> _executeDummyBrokerOrders() async {
    final orders = <Map<String, dynamic>>[];

    for (final ed in _editableData) {
      final qty = (ed['editableQty'] as num?)?.toInt() ?? 0;
      if (qty <= 0) continue;

      orders.add({
        'symbol': ed['symbol'],
        'exchange': ed['exchange'] ?? 'NSE',
        'transactionType': ed['orderType'],
        'quantity': qty,
        'orderType': 'MARKET',
        'productType': 'CNC',
        'price': (ed['editablePrice'] as num?)?.toDouble() ?? 0,
        if ((ed['token'] ?? '').toString().isNotEmpty) 'token': ed['token'],
        if (ed['isCaPending'] == true) 'isCaPending': true,
        if ((ed['zerodhaTradeId'] ?? '').toString().isNotEmpty)
          'zerodhaTradeId': ed['zerodhaTradeId'],
      });
    }

    if (orders.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("No trades to execute.")));
      }
      return;
    }

    final modelId = _activeModelId;

    // Show loading
    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
    }

    try {
      await OrderExecutionService.instance.executeDummyBrokerOrders(
        orders: orders,
        email: widget.email,
        modelName: widget.portfolio.modelName,
        modelId: modelId ?? '',
        advisor: widget.portfolio.advisor,
        onOrderUpdate: (completed, total, result) {
          debugPrint(
            '[RebalanceReview] DummyBroker order $completed/$total: ${result.status}',
          );
        },
      );

      if (mounted) {
        Navigator.pop(context); // dismiss loading
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Trades recorded successfully! Execute them manually in your broker app.",
            ),
            duration: Duration(seconds: 4),
          ),
        );
        // Pop all the way back to the portfolio detail page (matching prod
        // DummyBrokerHoldingConfirmation.js which navigates back to portfolio).
        // Navigation stack: DetailPage → CurrentHoldingsPreview → RebalanceReview
        // Pop twice to skip CurrentHoldingsPreviewPage.
        Navigator.pop(
          context,
        ); // pop RebalanceReviewPage → CurrentHoldingsPreview
        if (mounted)
          Navigator.pop(context); // pop CurrentHoldingsPreview → DetailPage
      }
    } catch (e) {
      debugPrint('[RebalanceReview] DummyBroker execution error: $e');
      if (mounted) {
        Navigator.pop(context); // dismiss loading
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error recording trades: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  // ── FUNDING_PENDING Repair legs (Phase 2, 2026-09-20) ──
  bool _fundPendingRecording = false;
  bool _fundPendingRecorded = false;
  bool _repairFundsChecking = false;
  bool _repairFundsVerified = false;
  double? _repairAvailableCash;

  /// Total rupee gap across FUNDING_PENDING BUY legs of the Repair basket
  /// on screen. Zero outside Repair mode.
  FundingPendingSummary get _fundingPending {
    if (!widget.repairMode) return FundingPendingSummary.none;
    return summarizeFundingPendingLegs(
      actions.map(
        (a) => {
          'symbol': a.symbol,
          'quantity': a.quantity,
          'transactionType': a.type == _ActionType.buy ? 'BUY' : 'SELL',
          'isFundingPending': a.isFundingPending,
          'fundingRequired': a.fundingRequired,
          'frozenPrice': a.frozenPrice,
        },
      ),
      getPrice: (symbol) {
        for (final a in actions) {
          if (a.symbol == symbol) return a.price;
        }
        return 0;
      },
    );
  }

  Future<void> _refreshRepairFundingAvailability() async {
    final summary = _fundingPending;
    final connection = _connectedBroker;
    if (!widget.repairMode ||
        summary.total <= 0 ||
        connection == null ||
        connection.broker == 'DummyBroker') {
      return;
    }

    if (mounted) setState(() => _repairFundsChecking = true);
    try {
      final response = await _fetchFundsFor(connection);
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return;
      final status = decoded['status'];
      if (status is num && status.toInt() != 0) return;
      final data = decoded['data'];
      if (data is! Map) return;
      final rawCash = data['availablecash'] ?? data['availableCash'];
      final available = rawCash is num
          ? rawCash.toDouble()
          : double.tryParse(rawCash?.toString() ?? '');
      if (available == null || available < 0 || !mounted) return;
      setState(() {
        _repairAvailableCash = available;
        _repairFundsVerified = available + 0.01 >= summary.total;
      });
    } catch (error) {
      // Unreadability is not evidence of sufficient funds. Keep the original
      // funding guidance and let the execution-time guard try again.
      debugPrint('[RebalanceReview] repair funds refresh unavailable: $error');
    } finally {
      if (mounted) setState(() => _repairFundsChecking = false);
    }
  }

  /// "Add ₹X to complete this allocation" — record a `fund_pending` capital
  /// instruction for exactly the recorded gap. The backend deploys that cash
  /// buy-only into these legs; nothing else is recalculated. Repair itself
  /// needs only the cash in the broker, so this is a durable record of the
  /// customer's decision, not a prerequisite for Repair.
  Future<void> _recordFundPendingGap() async {
    final summary = _fundingPending;
    if (_fundPendingRecording || summary.total <= 0) return;
    setState(() => _fundPendingRecording = true);
    try {
      await AqApiService.instance.recordFundPendingInstruction(
        userEmail: widget.email,
        userBroker: _connectedBroker?.broker ?? 'DummyBroker',
        modelName: widget.portfolio.modelName,
        advisor: widget.portfolio.advisor,
        modelId: _activeModelId,
        gapAmount: summary.total,
      );
      if (!mounted) return;
      setState(() => _fundPendingRecorded = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Funding instruction recorded. Transfer '
            '${_inr(summary.total.ceilToDouble())} to your broker, then tap Repair.',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not record the funding instruction'),
          content: Text(
            e.toString().replaceFirst(RegExp(r'^(Bad state|Exception): '), ''),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _fundPendingRecording = false);
    }
  }

  /// Amber panel above the Repair basket: the total waiting for funds and
  /// the one action that resolves it. Mirrors Alphab2bapp
  /// `RebalanceModal` `fundingPendingBox` (`604e4c8` / `eceb43c`).
  Widget _fundingPendingCard() {
    final summary = _fundingPending;
    if (summary.count == 0) return const SizedBox.shrink();
    final legs = summary.count == 1 ? 'buy leg' : 'buy legs';
    if (_repairFundsVerified) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.green.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.green.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Funds verified — ready to execute',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Colors.green.shade900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${_inr(summary.total)} required for ${summary.count} fixed '
              '$legs is covered by broker buying power'
              '${_repairAvailableCash != null ? ' (${_inr(_repairAvailableCash)} available)' : ''}. '
              'Accept and execute the rebalance to place the order.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Colors.grey.shade800,
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _repairFundsChecking
                ? 'Checking broker funds for ${summary.count} $legs…'
                : '${_inr(summary.total)} across ${summary.count} $legs is waiting for funds',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.amber.shade900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'These quantities could not be funded when your plan was '
            'calculated, even after your sales settle. They are fixed — '
            'nothing is recalculated. Transfer the amount to your broker and '
            'tap Repair; the broker places them as soon as the cash is there.',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Colors.grey.shade800,
            ),
          ),
          const SizedBox(height: 10),
          if (!_fundPendingRecorded && !_repairFundsChecking)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _fundPendingRecording ? null : _recordFundPendingGap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber.shade700,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  _fundPendingRecording
                      ? 'Recording…'
                      : 'Add ${_inr(summary.total.ceilToDouble())} to complete this allocation',
                ),
              ),
            )
          else
            Text(
              'Recorded ✓ — transfer the funds, then refresh Repair. The same '
              'frozen legs are used; no other holding is recalculated.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.green.shade800,
              ),
            ),
        ],
      ),
    );
  }

  String _inr(double? value) {
    if (value == null) return '\u2014';
    return '\u20B9${NumberFormat('#,##,###').format(value.round())}';
  }

  /// Ask Calculate for a replacement frozen plan without changing the saved
  /// investment target. This is calculation-only: no capital instruction and
  /// no order placement happens until the customer reviews and accepts again.
  Future<void> _recalculateForFundingChoice({
    required bool attemptBroker,
  }) async {
    if (_reducingFunding) return;
    setState(() => _reducingFunding = true);
    try {
      final replacement = await _tryServerSideCalculation(
        continueWithAvailableFunds: !attemptBroker,
        attemptWithInsufficientFunds: attemptBroker,
        forceRefresh: true,
      );
      final executable = replacement
          ?.where((action) => action.quantity > 0)
          .toList();
      if (executable == null || executable.isEmpty) {
        throw Exception(
          attemptBroker
              ? 'The server could not prepare a verified target basket. No orders were placed.'
              : 'The server could not prepare an affordable basket. No orders were placed.',
        );
      }
      if (!mounted) return;
      await _fillMissingPrices(executable);
      await _checkUpcomingCorporateActions(executable);
      if (!mounted) return;
      setState(() {
        actions = executable;
        _serverCalculated = true;
        // The initial zero-funds calculation has no legs by design. A prior
        // build classified that empty response as a calculation failure and
        // never cleared the flag after this explicit funding continuation
        // returned real legs. The basket existed in state but the build hid
        // it behind the Retry Calculation footer.
        _calculationFailed = false;
        _serverErrorMessage = null;
        _alreadyExecuted = false;
        _subscriptionAmountNotSet = false;
        _lowAllowedBalanceBlocking = false;
        loading = false;
        termsAccepted = false;
      });
    } catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not prepare the rebalance'),
          content: Text(
            '${e.toString().replaceFirst('Exception: ', '')}\n\n'
            'Your investment target is unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _reducingFunding = false);
    }
  }

  /// "Add funds instead" — the investment amount stays as the customer set it;
  /// they top up the broker and retry. No write happens here.
  Future<void> _showAddFundsInstructions() async {
    final broker = _connectedBroker?.broker ?? 'your broker';
    final retry = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Add balance to $broker'),
        content: Text(
          'Add at least '
          '${_inr(_fundingShortfall)} '
          'to your $broker account. '
          'Once the balance is available, return here and retry the '
          'rebalance.\n\nYour investment amount will remain unchanged.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: Colors.grey.shade700,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Not now',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("I've added funds — Retry"),
          ),
        ],
      ),
    );
    if (retry == true && mounted) {
      setState(() {
        loading = true;
        actions = [];
      });
      await _initRebalance();
    }
  }

  /// The funding decision, offered when Execute is tapped while the contract
  /// still requires consent.
  Future<void> _showFundingDecision() async {
    final canContinue = _canContinueWithAvailableFunds;
    final canAttempt = _canAttemptWithInsufficientFunds;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(_contractTitle ?? 'Investment amount needs review'),
        content: Text(
          'Your full plan needs ${_inr(_fundingDesiredAmount)} but only '
          '${_inr(_fundingFundedAmount)} is in this calculation (shares already '
          'held in this portfolio plus broker cash). Add ${_inr(_fundingShortfall)} to include everything'
          '${canContinue
              ? ', or continue with available funds for this calculation'
              : canAttempt
              ? ', or review the target stocks and attempt the buy; the broker may reject orders above your buying power'
              : ''}. '
          'Your investment target stays unchanged.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: Colors.grey.shade700,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Not now',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
          if (canContinue || canAttempt) ...[
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'add_funds'),
              child: const Text('Add funds instead'),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, canAttempt ? 'attempt' : 'continue'),
              child: Text(
                canAttempt
                    ? 'Review stocks and attempt buy'
                    : 'Continue with available funds',
              ),
            ),
          ] else
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'add_funds'),
              child: const Text('How to add funds'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'continue') {
      await _recalculateForFundingChoice(attemptBroker: false);
    } else if (choice == 'attempt') {
      await _recalculateForFundingChoice(attemptBroker: true);
    } else if (choice == 'add_funds') {
      await _showAddFundsInstructions();
    }
  }

  /// Live available cash for [broker], as the calculate contract's
  /// `userFund`. Returns '0' for DummyBroker, an unreadable response, or any
  /// failure — '0' is the documented funds-fetch-failed fallback, so it stays
  /// exactly that: a fallback, never the default.
  Future<String> _resolveUserFund(BrokerConnection? broker) async {
    if (broker == null || broker.broker == 'DummyBroker') return '0';
    try {
      final resp = await _fetchFundsFor(broker);
      if (resp.statusCode != 200) return '0';
      final data = jsonDecode(resp.body);
      if (data is! Map) return '0';
      // status 1/2 is an expired broker session — the funds figure is not
      // trustworthy, so fall back rather than post a stale number.
      final status = data['status'];
      if (status is num && status.toInt() != 0) return '0';
      final cash = (data['data'] is Map) ? data['data']['availablecash'] : null;
      if (cash == null) return '0';
      final parsed = double.tryParse(cash.toString());
      if (parsed == null || parsed <= 0) return '0';
      debugPrint('[RebalanceReview] userFund from live broker funds: $parsed');
      return parsed.toString();
    } catch (e) {
      debugPrint('[RebalanceReview] funds read failed, userFund=0 ($e)');
      return '0';
    }
  }

  Future<http.Response> _fetchFundsFor(BrokerConnection connection) {
    return AqApiService.instance.fetchFunds(
      broker: connection.broker,
      email: widget.email,
      clientCode: connection.clientCode,
      apiKey: connection.apiKey,
      jwtToken: connection.jwtToken,
      secretKey: connection.secretKey,
      sid: connection.sid,
      serverId: connection.serverId,
    );
  }

  /// `status` from a funds response, or null when it is not a 200/JSON.
  int? _fundsStatusOf(http.Response resp) {
    if (resp.statusCode != 200) return null;
    try {
      final data = jsonDecode(resp.body);
      final status = data is Map ? data['status'] : null;
      return status is num ? status.toInt() : null;
    } catch (_) {
      return null;
    }
  }

  /// Fresh read of the canonical top-level credentials for [broker] from
  /// `api/user/getUser` (cache bypassed). Returns null when the record is
  /// unreadable, names a different broker, or is not connected.
  Future<BrokerConnection?> _readCanonicalCredentials(String broker) async {
    try {
      AqApiService.instance.invalidateUserCache();
      final read = await AqApiService.instance.readUserDetails(widget.email);
      final user = read.user;
      if (read.failed || user == null) return null;
      final canonical = (user['primary_broker'] ?? user['user_broker'] ?? '')
          .toString();
      if (canonical.toLowerCase() != broker.toLowerCase()) return null;
      if ((user['connect_broker_status'] ?? '').toString() != 'connected') {
        return null;
      }
      return BrokerConnection(
        broker: canonical,
        jwtToken: (user['jwtToken'] ?? '').toString(),
        clientCode: (user['clientCode'] ?? '').toString(),
        apiKey: (user['apiKey'] ?? '').toString(),
        secretKey: (user['secretKey'] ?? '').toString(),
        sid: (user['sid'] ?? '').toString(),
        serverId: (user['serverId'] ?? '').toString(),
        status: 'connected',
      );
    } catch (e) {
      debugPrint('[RebalanceReview] _readCanonicalCredentials error: $e');
      return null;
    }
  }

  /// Show token expired dialog (matching alphab2b setOpenTokenExpireModel)
  Future<void> _showTokenExpiredDialog(String broker) async {
    return showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.timer_off, color: Colors.red.shade600, size: 24),
            const SizedBox(width: 8),
            const Expanded(
              child: Text("Session Expired", style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
        content: Text(
          "Your $broker session has expired. Please reconnect your broker to continue with trade execution.",
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey.shade700,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "Cancel",
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (!mounted) return;
              final result = await BrokerSelectionPage.show(
                context,
                email: widget.email,
              );
              if (result != null && mounted) {
                setState(() {
                  _connectedBroker = result;
                  _fundsCheckFailed = false;
                });
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text("Reconnect Broker"),
          ),
        ],
      ),
    );
  }

  /// Calculate total investment for DummyBroker mode
  /// (matching alphab2b UpdateRebalanceModal.js calculateTotalInvestment)
  double _calculateDummyBrokerTotal() {
    double total = 0;
    for (final ed in _editableData) {
      final price = (ed['editablePrice'] as num?)?.toDouble() ?? 0;
      final qty = (ed['editableQty'] as num?)?.toDouble() ?? 0;
      final investment = qty * price;
      if (ed['orderType'] == 'BUY') {
        total += investment;
      } else {
        total -= investment;
      }
    }
    return total < 0 ? 0 : total;
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "Rebalance",
      child: loading
          ? Center(
              child: widget.afterSellAuthorization
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(
                          'Recalculating your orders…',
                          key: Key('sell-auth-recalculating'),
                          style: TextStyle(fontSize: 14),
                        ),
                      ],
                    )
                  : const CircularProgressIndicator(),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                    children: [
                      // Rebalance header
                      _rebalanceHeader(),

                      if (widget.afterSellAuthorization)
                        Container(
                          key: const Key('sell-auth-retry-note'),
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.blue.shade200),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: Colors.blue.shade700,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Sell authorization saved. We recalculated '
                                  'your orders — nothing new has been placed '
                                  'yet. Review them and tap Execute.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.blue.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Execution status badges
                      if (_alreadyExecuted)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.green.shade200),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle,
                                color: Colors.green.shade700,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _noActionRequired
                                      ? (_contractTitle ??
                                          'No trades are required for this rebalance. Nothing new was placed.')
                                      : "This rebalance has already been executed.",
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      if (_partiallyExecuted)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_rounded,
                                color: Colors.amber.shade700,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _noOrdersWerePlaced
                                      ? "No orders were placed. Check the broker-verified retry orders below."
                                      : "Partially executed. Check the broker-verified remaining orders below.",
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.amber.shade800,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Research report link
                      if (_researchReportLink != null &&
                          _researchReportLink!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: InkWell(
                            onTap: () {
                              // Open research report — could use url_launcher
                              debugPrint(
                                '[RebalanceReview] Research report: $_researchReportLink',
                              );
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.blue.shade200),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.description_outlined,
                                    color: Colors.blue.shade700,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      "View Research Report",
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.blue.shade700,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.open_in_new,
                                    color: Colors.blue.shade400,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      const SizedBox(height: 16),

                      // ── "Subscription Amount Not Set" error ──
                      // Matching prod UpdateRebalanceModal.js: shown when plan expired
                      // and subscription amount was cleared.
                      if (_subscriptionAmountNotSet)
                        _subscriptionAmountNotSetCard(),

                      // ── "Low Allowed Balance" error ──
                      // Matching prod UpdateRebalanceModal.js: investment amount is
                      // below minimum required to allocate to all stocks.
                      // Suppressed while a funding decision is pending:
                      // `_fundingConsentCard` below carries the same message
                      // AND the actions, so rendering both showed the
                      // customer one situation three times (orange banner +
                      // grey card + modal) with two near-identical orange
                      // CTAs, "Update Investment Amount" and "Review
                      // investment amount" (2026-09-18 tidi report). The
                      // banner's numbers now live in the consent card.
                      if (_lowAllowedBalance && !_fundingReviewVisible)
                        _lowAllowedBalanceCard(),

                      // Funding decision + non-blocking funding disclosure.
                      // Both render ABOVE the legs and never replace them.
                      if (_fundingReviewVisible) _fundingConsentCard(),
                      ?_lowFundsNoteCard(),

                      // Canonical backend decisions are authoritative, but
                      // their explanatory presentation must remain visible.
                      // Previously Tidi kept the message in state and rendered
                      // only a disabled action label at the bottom.
                      if ((_contractBlocking || _calculationFailed) &&
                          !_subscriptionAmountNotSet &&
                          !_lowAllowedBalance &&
                          !_fundingConsentRequired &&
                          _serverErrorMessage != null)
                        _canonicalBlockingCard(),

                      if (_partiallyExecuted && _repairStatusMessage != null)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Text(
                            _repairStatusMessage!,
                            style: TextStyle(color: Colors.amber.shade900),
                          ),
                        ),

                      // CA Pending Warning (matching alphab2b UpdateRebalanceModal.js)
                      if (_caPendingInfo.isNotEmpty) _caPendingWarning(),

                      // Corporate Action Upcoming Warnings
                      if (_upcomingSplits.isNotEmpty ||
                          _upcomingDividends.isNotEmpty)
                        _corporateActionWarning(),

                      if (!_calculationFailed &&
                          !(_partiallyExecuted && !_hasExecutableActions)) ...[
                        // FUNDING_PENDING Repair legs (Phase 2) — total
                        // waiting for funds + "Add ₹X to complete this
                        // allocation". Renders ABOVE the legs, never
                        // instead of them.
                        if (widget.repairMode) _fundingPendingCard(),
                        // Summary
                        _summary(),
                        const SizedBox(height: 16),

                        // Actions list
                        _actionsSection(),
                        const SizedBox(height: 16),
                      ],

                      // Rebalance history
                      _historySection(),
                      const SizedBox(height: 16),

                      // Terms
                      if (!_contractBlocking &&
                          !_calculationFailed &&
                          !_fundingConsentRequired &&
                          _hasExecutableActions)
                        AnimatedContainer(
                          key: _checkboxKey,
                          duration: const Duration(milliseconds: 300),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: _highlightCheckbox
                                ? Border.all(color: Colors.red, width: 1.5)
                                : Border.all(
                                    color: Colors.transparent,
                                    width: 1.5,
                                  ),
                            color: _highlightCheckbox
                                ? Colors.red.shade50
                                : Colors.transparent,
                          ),
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 4,
                          ),
                          child: GestureDetector(
                            onTap: () => setState(() {
                              termsAccepted = !termsAccepted;
                              if (termsAccepted) _highlightCheckbox = false;
                            }),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Checkbox(
                                  value: termsAccepted,
                                  onChanged: (v) => setState(() {
                                    termsAccepted = v ?? false;
                                    if (termsAccepted)
                                      _highlightCheckbox = false;
                                  }),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Text(
                                      "I have reviewed the rebalance changes and authorize "
                                      "the execution of these trades via my connected broker.",
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: _highlightCheckbox
                                            ? Colors.red.shade700
                                            : Colors.grey.shade700,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 80),
                    ],
                  ),
                ),

                // Bottom CTA
                Container(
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
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: 50,
                      ),
                      child: ElevatedButton(
                        onPressed: _primaryActionDisabled
                            ? null
                            : _canRefreshAccountRecovery
                            ? _resumePartialExecution
                            : _partiallyExecuted
                            ? _resumePartialExecution
                            : _canRetryCalculation
                            ? _retryCalculation
                            : _canReviewOtherPortfolio
                            ? _reviewOtherPortfolio
                            : _fundingConsentRequired
                            ? _showFundingDecision
                            : _canModifyInvestmentForContract
                            ? _openContractInvestmentUpdate
                            : () {
                                if (!termsAccepted) {
                                  _scrollToCheckbox();
                                  return;
                                }
                                _executeRebalance();
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _primaryActionDisabled
                              ? Colors.grey.shade400
                              : (_canRetryCalculation ||
                                    _canRefreshAccountRecovery)
                              ? Colors.orange.shade700
                              : _canReviewOtherPortfolio
                              ? Colors.orange.shade700
                              : (_canModifyInvestmentForContract ||
                                    _fundingConsentRequired)
                              ? Colors.orange.shade700
                              : termsAccepted
                              ? const Color(0xFF2E7D32)
                              : Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          _canRefreshAccountRecovery
                              ? (_checkingRepair
                                    ? 'Checking Broker Orders...'
                                    : (_contractActionLabel ??
                                          'Refresh order status'))
                              : _canRetryCalculation
                              ? 'Retry Calculation'
                              : _canReviewOtherPortfolio
                              ? (_contractActionLabel ??
                                    'Review model portfolios')
                              : _alreadyExecuted
                              ? (_noActionRequired
                                    ? "No Action Required"
                                    : "Already Executed")
                              : _contractBlocking
                              ? (_contractActionLabel ?? "Action Required")
                              : _partiallyExecuted
                              ? (_checkingRepair
                                    ? 'Checking Broker Orders...'
                                    : _noOrdersWerePlaced
                                    ? 'Check & Retry Orders'
                                    : 'Check & Resume Remaining Orders')
                              : !_hasExecutableActions
                              ? "No Verified Trades"
                              : _isDummyBrokerMode
                              ? "Confirm Manual Execution"
                              : "Accept & Execute Rebalance",
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// The funding decision panel — shown WITH the fitted legs, never instead
  /// of them. Mirrors Alphab2bapp's `fundingConsentContainer`.
  Widget _fundingConsentCard() {
    final canChoose =
        _canContinueWithAvailableFunds || _canAttemptWithInsufficientFunds;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Investment target: ${_inr(_fundingDesiredAmount)}. '
            'This calculation: ${_inr(_fundingFundedAmount)}.',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _canContinueWithAvailableFunds
                ? 'Add ${_inr(_fundingShortfall)} to include everything, or '
                      'continue with available funds for this calculation.'
                : _canAttemptWithInsufficientFunds
                ? 'You can review the target stocks and attempt the buy. '
                      'Your broker may reject orders above your buying power.'
                : 'Remaining funding: ${_inr(_fundingShortfall)}. The '
                      'investment target remains unchanged; the orders below '
                      'are the server-approved calculation.',
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF475569),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          // The numbers that used to live in the separate orange
          // "Portfolio Value Below Target" card. That card is now
          // suppressed while a funding decision is pending, so the
          // customer sees ONE block instead of the same message three
          // times (banner + this card + the modal) with two near-identical
          // orange CTAs (2026-09-18 tidi report).
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                // Split the calculation budget so held shares are never read
                // as buying power (2026-10-08 Tidi Fyers: "Available today
                // ₹104" while broker cash was ₹0.90).
                if (_fundingInvestedValue != null ||
                    _fundingAvailableCash != null) ...[
                  if (_fundingInvestedValue != null) ...[
                    _infoRow(
                      'Already invested in this portfolio',
                      _inr(_fundingInvestedValue),
                      Colors.grey.shade700,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (_fundingAvailableCash != null) ...[
                    _infoRow(
                      'Cash available at broker',
                      _inr(_fundingAvailableCash),
                      Colors.grey.shade700,
                    ),
                    const SizedBox(height: 6),
                  ],
                ] else ...[
                  _infoRow(
                    'In this calculation',
                    _inr(_fundingFundedAmount),
                    Colors.grey.shade700,
                  ),
                  const SizedBox(height: 6),
                ],
                _infoRow(
                  'Amount still needed',
                  _inr(_fundingShortfall),
                  Colors.orange.shade800,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (canChoose) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: double.infinity,
                minHeight: 44,
              ),
              child: ElevatedButton(
                onPressed: _reducingFunding
                    ? null
                    : () => _recalculateForFundingChoice(
                        attemptBroker: _canAttemptWithInsufficientFunds,
                      ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  _reducingFunding
                      ? 'Preparing a fresh review…'
                      : _canAttemptWithInsufficientFunds
                      ? 'Review stocks and attempt buy'
                      : 'Continue with available funds',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: 42,
            ),
            child: OutlinedButton(
              onPressed: _reducingFunding ? null : _showAddFundsInstructions,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                canChoose ? 'Add funds instead' : 'How to add funds',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Non-blocking funding disclosure for a basket that WAS fitted to available
  /// funds. Mirrors Alphab2bapp `LowFundsRebalanceWarning`: it explains the
  /// remainder, it never implies the orders on screen are unavailable. Hidden
  /// when the funding-consent panel is up (that panel owns the decision) and
  /// whenever no real shortfall is known.
  Widget? _lowFundsNoteCard() {
    if (_fundingReviewVisible) return null;
    final addFunds = _additionalFundsRequired ?? 0;
    final todayGap = _fundingGapToday ?? 0;
    if (addFunds <= 1 &&
        todayGap <= 1 &&
        !_fundingAdjusted &&
        _heldBackLegs.isEmpty) {
      return null;
    }
    if (!_hasExecutableActions) return null;

    String body;
    if (addFunds > 1) {
      body =
          'You can continue with the orders shown. They have already been '
          'limited to verified buying power'
          '${_modelBuyingPower != null ? ' of ${_inr(_modelBuyingPower)}' : ''}'
          '. The remaining quantity needs about ${_inr(addFunds)} more buying '
          'power; it does not block these orders.';
    } else if (todayGap > 1) {
      body =
          '${_inr(todayGap)} of this plan is waiting on sale proceeds to '
          'settle. Today\u2019s quantities fit available funds; review the '
          'remainder once settlement completes.';
    } else {
      body =
          'Basket adjusted to available funds. The quantities shown fit '
          'broker-verified buying power; review the remaining quantity when '
          'funds are available.';
    }
    // Name the held-back stocks so a leg that Check & Retry offers later is
    // not mistaken for one that went missing (Tidi QA #18).
    if (_heldBackLegs.isNotEmpty) {
      body =
          '$body\n\nNot in this basket yet: '
          '${describeHeldBackLegs(_heldBackLegs)}. Check & Retry will offer '
          'them once funds are available.';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('⚠️', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              body,
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: Color(0xFF92400E),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _canonicalBlockingCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.orange.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 22,
            color: Colors.orange.shade800,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _contractTitle ?? 'This rebalance needs attention',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.orange.shade900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _serverErrorMessage!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Colors.orange.shade900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Subscription Amount Not Set" error card.
  /// Matching prod UpdateRebalanceModal.js: shown when plan expired and
  /// subscription amount was cleared from the database.
  Widget _subscriptionAmountNotSetCard() {
    final fmt = NumberFormat('#,##,###');
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.orange.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 22,
                color: Colors.orange.shade700,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Subscription Amount Not Set",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.orange.shade900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            "Your subscription amount has been cleared, possibly due to plan expiry "
            "or renewal. Please update your investment amount to continue with rebalancing.",
            style: TextStyle(
              fontSize: 13,
              color: Colors.orange.shade800,
              height: 1.5,
            ),
          ),
          if (_minInvestmentValue != null && _minInvestmentValue! > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Minimum Required",
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                  Text(
                    "\u20B9${fmt.format(_minInvestmentValue!.round())}",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: 44,
            ),
            child: ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => InvestmentModal(
                      portfolio: widget.portfolio,
                      email: widget.email,
                      brokerName: _connectedBroker?.broker,
                      updateAmountOnly: true,
                    ),
                  ),
                ).then((_) {
                  // After updating subscription amount, retry calculation
                  setState(() {
                    loading = true;
                    _subscriptionAmountNotSet = false;
                    _serverErrorMessage = null;
                  });
                  _initRebalance();
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
              child: const Text(
                "Update Subscription Amount",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: Colors.blue.shade600),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "This can happen when your plan expires and is renewed. "
                    "The subscription amount needs to be set again for the system "
                    "to calculate the correct stock quantities.",
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.blue.shade700,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Low Allowed Balance" error card.
  /// Matching prod UpdateRebalanceModal.js simplified UI from commit e5e972b.
  Widget _lowAllowedBalanceCard() {
    final shortfall =
        (_requiredMinimumAmount != null && _portfolioCurrentValue != null)
        ? _requiredMinimumAmount! - _portfolioCurrentValue!
        : (_additionalFundsRequired != null && _additionalFundsRequired! > 1
              ? _additionalFundsRequired
              : null);
    // The card used to render an EMPTY white box whenever the message was the
    // "low allowed balance" variant, which carries no totalValue / required
    // amount — the customer saw a warning with no numbers and no trades
    // (2026-09-17 tidi report). Fall back to whatever the response does carry.
    final rows = <Widget>[
      if (_portfolioCurrentValue != null)
        _infoRow(
          'Current Portfolio Value',
          _inr(_portfolioCurrentValue),
          Colors.grey.shade700,
        ),
      if (_requiredMinimumAmount != null)
        _infoRow(
          'Subscription Amount',
          _inr(_requiredMinimumAmount),
          Colors.grey.shade700,
        ),
      if (_portfolioCurrentValue == null && _modelBuyingPower != null)
        _infoRow(
          'Buying Power Available',
          _inr(_modelBuyingPower),
          Colors.grey.shade700,
        ),
      if (_requiredMinimumAmount == null && _minInvestmentValue != null)
        _infoRow(
          'Minimum Investment',
          _inr(_minInvestmentValue),
          Colors.grey.shade700,
        ),
      if (shortfall != null && shortfall > 0)
        _infoRow(
          'Amount Still Needed',
          _inr(shortfall),
          Colors.orange.shade800,
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.trending_down,
                size: 22,
                color: Colors.orange.shade800,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Portfolio Value Below Target",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.orange.shade900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _hasExecutableActions
                // Legs ARE on screen. Say so first — this is a partial
                // outcome, not a dead end.
                ? "Some stocks couldn't be bought with the balance available, "
                      "so the orders below were fitted to what you have. Top "
                      "up to include the rest."
                : _lowAllowedBalanceBlocking
                ? "Your available balance is below the minimum needed to "
                      "allocate this portfolio. Top up your investment, then "
                      "calculate again."
                : "Your portfolio's current market value is below your "
                      "subscription amount. Your share counts still match the "
                      "model — this is informational, and no top-up is "
                      "required to stay invested.",
            style: TextStyle(
              fontSize: 13,
              color: Colors.orange.shade800,
              height: 1.5,
            ),
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    rows[i],
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: 44,
            ),
            child: ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => InvestmentModal(
                      portfolio: widget.portfolio,
                      email: widget.email,
                      brokerName: _connectedBroker?.broker,
                      updateAmountOnly: true,
                    ),
                  ),
                ).then((_) {
                  // After updating amount, retry calculation
                  setState(() {
                    loading = true;
                    _lowAllowedBalance = false;
                    _lowAllowedBalanceBlocking = false;
                    _serverErrorMessage = null;
                  });
                  _initRebalance();
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
              child: const Text(
                "Update Investment Amount",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  /// CA Pending Warning (matching alphab2b UpdateRebalanceModal.js)
  Widget _caPendingWarning() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: Colors.orange.shade700,
              ),
              const SizedBox(width: 8),
              Text(
                "Corporate Action Pending",
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.orange.shade800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            "Some stocks have pending corporate actions (splits/bonus). "
            "Shares may not have been credited to your broker yet.",
            style: TextStyle(
              fontSize: 12,
              color: Colors.orange.shade800,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          // CA pending table
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: const [
                      Expanded(
                        flex: 2,
                        child: Text(
                          "Stock",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          "Ratio",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          "Expected",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          "Available",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          "Pending",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ..._caPendingInfo.map(
                  (ca) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(
                            ca['symbol'] ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            ca['ratio'] ?? '',
                            style: const TextStyle(fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${ca['expected_qty'] ?? '-'}',
                            style: const TextStyle(fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${ca['available_qty'] ?? '-'}',
                            style: const TextStyle(fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${ca['pending_qty'] ?? '-'}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.red.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Corporate Action Upcoming Warning (matching alphab2b UpdateRebalanceModal.js)
  Widget _corporateActionWarning() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_note, size: 20, color: Colors.amber.shade800),
              const SizedBox(width: 8),
              Text(
                "Upcoming Corporate Actions",
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.amber.shade900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_upcomingSplits.isNotEmpty) ...[
            Text(
              "Stock Splits:",
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.amber.shade900,
              ),
            ),
            const SizedBox(height: 4),
            ..._upcomingSplits.map(
              (s) => Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 2),
                child: Text(
                  "\u2022 ${s['symbol']} — Ratio ${s['ratio']} on ${s['date']}",
                  style: TextStyle(fontSize: 12, color: Colors.amber.shade800),
                ),
              ),
            ),
          ],
          if (_upcomingDividends.isNotEmpty) ...[
            if (_upcomingSplits.isNotEmpty) const SizedBox(height: 6),
            Text(
              "Dividends:",
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.amber.shade900,
              ),
            ),
            const SizedBox(height: 4),
            ..._upcomingDividends.map(
              (d) => Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 2),
                child: Text(
                  "\u2022 ${d['symbol']} — \u20B9${d['amount']} ex-date ${d['ex_date']}",
                  style: TextStyle(fontSize: 12, color: Colors.amber.shade800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rebalanceHeader() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orange.shade100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sync, color: Colors.orange.shade700, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.portfolio.modelName,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.orange.shade800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (latestRebalance?.rebalanceDate != null) ...[
            const SizedBox(height: 8),
            Text(
              "Rebalance date: ${DateFormat("dd MMM yyyy").format(latestRebalance!.rebalanceDate!)}",
              style: TextStyle(fontSize: 13, color: Colors.orange.shade600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summary() {
    final buyCount = actions
        .where((a) => a.type == _ActionType.buy && a.quantity > 0)
        .length;
    final sellCount = actions
        .where((a) => a.type == _ActionType.sell && a.quantity > 0)
        .length;

    return Row(
      children: [
        _summaryChip("BUY", buyCount, Colors.green),
        const SizedBox(width: 10),
        _summaryChip("SELL", sellCount, Colors.red),
      ],
    );
  }

  Widget _summaryChip(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              "$count",
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionsSection() {
    if (!_hasExecutableActions) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            "No rebalance actions available.",
            style: TextStyle(fontSize: 15, color: Colors.grey),
          ),
        ),
      );
    }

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
          Row(
            children: [
              const Expanded(
                child: Text(
                  "Proposed Changes",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              if (_isDummyBrokerMode)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Text(
                    "Manual Mode",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.blue.shade700,
                    ),
                  ),
                ),
            ],
          ),
          // DummyBroker note (matching alphab2b UpdateRebalanceModal.js selectNonBroker note)
          if (_isDummyBrokerMode) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Note: ",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      "Requires \u20B9${NumberFormat('#,##,###.##').format(_calculateDummyBrokerTotal())} in your broker. "
                      "Execute manually and confirm below.",
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Table header for DummyBroker editable mode
          if (_isDummyBrokerMode) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(8),
                ),
              ),
              child: Row(
                children: [
                  const Expanded(
                    flex: 3,
                    child: Text(
                      "Stock",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Expanded(
                    flex: 2,
                    child: Text(
                      "Price (\u20B9)",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const Expanded(
                    flex: 2,
                    child: Text(
                      "Qty",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            ...actions.asMap().entries.map(
              (entry) => _editableActionRow(entry.key, entry.value),
            ),
          ] else
            ...actions.map((action) => _actionRow(action)),
        ],
      ),
    );
  }

  /// Editable action row for DummyBroker mode
  /// (matching alphab2b UpdateRebalanceModal.js editable price/qty inputs)
  Widget _editableActionRow(int index, _RebalanceAction action) {
    final color = action.type == _ActionType.buy ? Colors.green : Colors.red;
    final label = action.type == _ActionType.buy ? "BUY" : "SELL";
    final editable = index < _editableData.length ? _editableData[index] : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action.symbol,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (action.isCaPending)
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade100,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      "Split Pending",
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: TextEditingController(
                  text: editable != null
                      ? (editable['editablePrice'] as num).toStringAsFixed(2)
                      : '0.00',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  isDense: true,
                ),
                onChanged: (val) {
                  final price = double.tryParse(val) ?? 0;
                  if (index < _editableData.length) {
                    setState(
                      () => _editableData[index]['editablePrice'] = price,
                    );
                  }
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: TextEditingController(
                  text: editable != null ? '${editable['editableQty']}' : '0',
                ),
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  isDense: true,
                ),
                onChanged: (val) {
                  final qty = int.tryParse(val) ?? 0;
                  if (index < _editableData.length) {
                    setState(() => _editableData[index]['editableQty'] = qty);
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _markingRepairLeg = false;

  String get _repairBrokerLabel {
    final name = _connectedBroker?.broker ?? '';
    return name.isEmpty || name == 'DummyBroker' ? 'your broker' : name;
  }

  bool get _canRecordRepairPlacement =>
      widget.repairMode &&
      _connectedBroker != null &&
      _connectedBroker!.broker != 'DummyBroker' &&
      _activeModelId.isNotEmpty;

  /// Records a cautionary-listing Repair leg the customer placed in the broker
  /// app, then re-fetches the broker-verified Repair plan. The server drops
  /// the recorded leg and supersedes the frozen plan (version+1), so Execute
  /// never sends it to the broker again. Removing the leg locally instead
  /// would not match the frozen plan, and a qty-0 "decline" would tell ccxt
  /// the customer does not want the stock at all.
  Future<void> _markRepairLegAsPlaced(_RebalanceAction action) async {
    final broker = _connectedBroker;
    if (broker == null) return;
    setState(() => _markingRepairLeg = true);
    try {
      final recorded = await showManualPlacementSheet(
        context: context,
        email: widget.email,
        modelId: _activeModelId,
        modelName: widget.portfolio.modelName,
        broker: broker.broker,
        symbol: action.symbol,
        exchange: action.exchange,
        side: action.type == _ActionType.sell ? 'SELL' : 'BUY',
        plannedQty: action.quantity,
        suggestedPrice: action.price,
      );
      if (!recorded || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${action.symbol} recorded as placed. Refreshing remaining orders…',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
      await _resumePartialExecution();
    } finally {
      if (mounted) setState(() => _markingRepairLeg = false);
    }
  }

  Widget _actionRow(_RebalanceAction action) {
    Color color;
    IconData icon;
    String label;
    switch (action.type) {
      case _ActionType.buy:
        color = Colors.green;
        icon = Icons.add_circle;
        label = "BUY";
        break;
      case _ActionType.sell:
        color = Colors.red;
        icon = Icons.remove_circle;
        label = "SELL";
        break;
    }

    final qtyText = action.quantity > 0
        ? 'Qty: ${action.quantity}'
        : action.exchange;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.12)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action.symbol,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  "$qtyText${action.price > 0 ? ' | \u20B9${action.price.toStringAsFixed(2)}' : ''}",
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
                if (action.isFundingPending)
                  Container(
                    margin: const EdgeInsets.only(top: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: _repairFundsVerified
                          ? Colors.green.shade100
                          : Colors.amber.shade100,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _repairFundsVerified
                          ? 'Funds verified'
                          : 'Waiting for funds'
                                '${(action.fundingRequired ?? 0) > 0 ? ' \u00B7 ${_inr(action.fundingRequired)}' : ''}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: _repairFundsVerified
                            ? Colors.green.shade900
                            : Colors.amber.shade900,
                      ),
                    ),
                  ),
                if (widget.repairMode && action.isCautionaryListing) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Cautionary listing \u2014 $_repairBrokerLabel will reject this '
                      'again. Place it in the $_repairBrokerLabel app.',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade900,
                      ),
                    ),
                  ),
                  if (_canRecordRepairPlacement)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton.icon(
                        onPressed: _markingRepairLeg
                            ? null
                            : () => _markRepairLegAsPlaced(action),
                        icon: const Icon(Icons.task_alt, size: 14),
                        label: const Text('Placed it? Mark as placed'),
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
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _historySection() {
    final history = _activeHistory;
    if (history.length <= 1) return const SizedBox.shrink();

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
          const Text(
            "Rebalance History",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ...history.reversed.take(5).map((entry) {
            final exec = entry.getExecutionForUser(widget.email);
            final isCurrentZeroFillRepair =
                identical(entry, history.last) && _noOrdersWerePlaced;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: exec?.isExecuted == true
                          ? Colors.green
                          : Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.rebalanceDate != null
                          ? DateFormat(
                              "dd MMM yyyy",
                            ).format(entry.rebalanceDate!)
                          : "Unknown date",
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    "${entry.adviceEntries.length} stocks",
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    isCurrentZeroFillRepair
                        ? "not placed"
                        : exec?.status ?? "—",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: exec?.isExecuted == true
                          ? Colors.green
                          : Colors.grey,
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
}

enum _ActionType { buy, sell }

class _RebalanceAction {
  final String symbol;
  final String exchange;
  final _ActionType type;
  final int quantity; // Server-computed quantity (0 = not yet computed)
  double price; // Mutable: may be filled by LTP fallback when server returns 0
  final String? token; // Zerodha instrument token
  final bool isCaPending; // Corporate action pending flag
  final String? zerodhaTradeId; // For Zerodha basket repair

  /// FUNDING_PENDING Repair leg (Phase 2, ccxt `fade4998`, 2026-09-20): an
  /// exact frozen BUY quantity the last plan could not fund even after
  /// settlement. Placed by Repair once broker cash covers it; never
  /// recomputed. `fundingRequired` is the rupee gap the backend recorded.
  final bool isFundingPending;
  final double? fundingRequired;
  final double? frozenPrice;

  /// Repair only: the broker's message from the attempt being repaired.
  final String? lastRejection;

  bool get isCautionaryListing => isCautionaryListingText(lastRejection);

  _RebalanceAction({
    required this.symbol,
    required this.exchange,
    required this.type,
    required this.quantity,
    required this.price,
    this.token,
    this.isCaPending = false,
    this.zerodhaTradeId,
    this.isFundingPending = false,
    this.fundingRequired,
    this.frozenPrice,
    this.lastRejection,
  });
}
