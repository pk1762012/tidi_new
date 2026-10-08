import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/model_portfolio.dart';
import 'ApiService.dart';
import 'AqApiService.dart';
import 'CacheService.dart';

/// Bumped when an execution screen returns the customer to Home, so the Home
/// rebalance card re-reads status immediately instead of waiting for its
/// 60 s timer. "Back to Home" must land on a card that already says
/// "Partially Executed — Retry" / "Repair Portfolio" (Tidi QA #16/#17).
final ValueNotifier<int> rebalanceStatusRefreshSignal = ValueNotifier<int>(0);

void requestRebalanceStatusRefresh() => rebalanceStatusRefreshSignal.value++;

/// Color-coded card states matching the rgx_app rebalance flow.
enum RebalanceCardState {
  pending, // Blue — "View and act"
  executed, // Grey — "No action due"
  partiallyExecuted, // Orange — "Retry Rebalance"
  pendingVerification, // Amber — "Verifying Order Status..."
  failed, // Red — "View/action on updates"
}

/// Full rebalance status for a subscribed portfolio.
class PortfolioRebalanceStatus {
  final String modelName;
  final String modelId;
  final String? rebalanceDate;
  final String executionStatus;
  final String broker;
  final String? executionBroker;
  final String advisor;
  final RebalanceCardState cardState;
  final String? deploymentStatus;
  final String? repairStatus;
  final bool reconciliationPending;
  final bool requiresFreshRebalance;
  final bool? hasConfirmedFills;
  final String? message;

  PortfolioRebalanceStatus({
    required this.modelName,
    required this.modelId,
    this.rebalanceDate,
    required this.executionStatus,
    required this.broker,
    this.executionBroker,
    required this.advisor,
    required this.cardState,
    this.deploymentStatus,
    this.repairStatus,
    this.reconciliationPending = false,
    this.requiresFreshRebalance = false,
    this.hasConfirmedFills,
    this.message,
  });

  /// A Repair action and a partial fill are different facts.  The backend's
  /// failedTrades rows carry explicit filledQty evidence, so zero-fill broker
  /// refusals must not be presented as "Partially Executed".
  bool get noOrdersWerePlaced {
    const retryStates = {'repair_required', 'sell_retry_required'};
    return hasConfirmedFills == false &&
        (retryStates.contains((deploymentStatus ?? '').trim().toLowerCase()) ||
            retryStates.contains((repairStatus ?? '').trim().toLowerCase()));
  }

  static bool? confirmedFillsFromDeployment(Map<String, dynamic> item) {
    final explicit = item['hasConfirmedFills'];
    if (explicit is bool) return explicit;

    final failedTrades = item['failedTrades'];
    if (failedTrades is! List || failedTrades.isEmpty) return null;
    var hasExplicitQuantityEvidence = false;
    for (final raw in failedTrades.whereType<Map>()) {
      if (raw['isPartialFill'] == true) return true;
      if (!raw.containsKey('filledQty')) continue;
      hasExplicitQuantityEvidence = true;
      final value = raw['filledQty'];
      final filled = value is num
          ? value.toDouble()
          : double.tryParse(value?.toString() ?? '');
      if (filled != null && filled > 0) return true;
    }
    return hasExplicitQuantityEvidence ? false : null;
  }

  /// Determine card state from raw execution status string.
  static RebalanceCardState cardStateFromStatus(String status) {
    switch (status.toLowerCase()) {
      case 'executed':
        return RebalanceCardState.executed;
      case 'partial':
        return RebalanceCardState.partiallyExecuted;
      case 'pending':
        return RebalanceCardState.pendingVerification;
      case 'failed':
        return RebalanceCardState.failed;
      case 'toexecute':
      case '':
        return RebalanceCardState.pending;
      default:
        return RebalanceCardState.pending;
    }
  }

  static RebalanceCardState cardStateFromDeploymentStatus(
    String? deploymentStatus,
    String executionStatus,
  ) {
    switch ((deploymentStatus ?? '').trim().toLowerCase()) {
      case 'complete':
        return RebalanceCardState.executed;
      case 'repair_required':
      case 'allocation_review_ready':
        return RebalanceCardState.partiallyExecuted;
      case 'verification_pending':
      case 'reconciling':
        return RebalanceCardState.pendingVerification;
      case 'fresh_rebalance_required':
      case 'action_required':
        return RebalanceCardState.failed;
      case 'not_started':
        return RebalanceCardState.pending;
      default:
        return cardStateFromStatus(executionStatus);
    }
  }
}

/// Represents a pending rebalance that needs user attention.
class PendingRebalance {
  final String modelName;
  final String modelId;
  final String? rebalanceDate;
  final String executionStatus;
  final String broker;
  final String advisor;

  PendingRebalance({
    required this.modelName,
    required this.modelId,
    this.rebalanceDate,
    required this.executionStatus,
    required this.broker,
    required this.advisor,
  });
}

/// Shared utility for detecting pending rebalances across the app.
///
/// Used by HomeScreen (floating alert), MarketPage (PortfolioSummaryCard),
/// and ModelPortfolioListPage (pending rebalances section).
class RebalanceStatusService {
  RebalanceStatusService._();

  /// Fetch execution-critical subscription state from AlphaQuark first.
  ///
  /// AlphaB2B uses this shared collection as the canonical model-portfolio
  /// source. Tidi's separate backend can lag a newly published rebalance and
  /// must not mark it executed before `/rebalance/calculate` runs. Keep the
  /// Tidi endpoint only as an identity-resolution fallback for accounts whose
  /// login email differs from their AlphaQuark subscription email.
  static Future<List<dynamic>> _fetchSubscriptions(String email) async {
    // Primary: shared AlphaQuark state, matching AlphaB2B.
    try {
      CacheService.instance.invalidate('aq/model-portfolio/subscribed:$email');
      final response = await AqApiService.instance.getSubscribedStrategies(
        email,
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = json.decode(response.body);
        final List<dynamic> strategies = body is List
            ? body
            : (body is Map
                  ? (body['subscriptions'] ??
                        body['subscribedPortfolios'] ??
                        body['data'] ??
                        [])
                  : []);
        if (strategies.isNotEmpty) {
          debugPrint(
            '[RebalanceStatusService] Got ${strategies.length} canonical AQ subscriptions',
          );
          return strategies;
        }
      }
    } catch (e) {
      debugPrint(
        '[RebalanceStatusService] canonical AQ subscription error (will use identity fallback): $e',
      );
    }

    // Fallback: Tidi resolves login email → AQ subscription identity via JWT.
    try {
      final tidiResp = await ApiService().getUserModelPortfolioSubscriptions();
      if (tidiResp.statusCode >= 200 && tidiResp.statusCode < 300) {
        final body = json.decode(tidiResp.body);
        final List<dynamic> strategies = body is List
            ? body
            : (body is Map
                  ? (body['subscriptions'] ??
                        body['subscribedPortfolios'] ??
                        body['data'] ??
                        [])
                  : []);
        debugPrint(
          '[RebalanceStatusService] Got ${strategies.length} subscriptions via Tidi identity fallback',
        );
        return strategies;
      }
    } catch (e) {
      debugPrint('[RebalanceStatusService] Tidi identity fallback error: $e');
    }
    return [];
  }

  /// Resolve the user's canonical subscribed portfolio for any rebalance
  /// entry point (home, list, detail, retry, or notification).
  ///
  /// Notification payload trades are deliberately not used here: they are a
  /// wake-up hint and may be stale by the time the customer opens the app.
  static Future<ModelPortfolio?> resolveSubscribedPortfolio({
    required String email,
    required String modelName,
    String? modelId,
  }) async {
    final subscriptions = await _fetchSubscriptions(email);
    final normalizedName = modelName.trim().toLowerCase();
    final normalizedId = (modelId ?? '').trim();

    ModelPortfolio? matched;
    for (final raw in subscriptions.whereType<Map>()) {
      try {
        final rawMap = Map<String, dynamic>.from(raw);
        final nestedModel = rawMap['model'];
        final normalized = nestedModel is Map
            ? <String, dynamic>{
                ...Map<String, dynamic>.from(nestedModel),
                ...rawMap,
              }
            : rawMap;
        final portfolio = ModelPortfolio.fromJson(normalized);
        final ids = <String>{
          portfolio.id,
          if (portfolio.strategyId != null) portfolio.strategyId!,
          ...portfolio.rebalanceHistory
              .map((entry) => entry.modelId)
              .whereType<String>(),
        }..removeWhere((id) => id.trim().isEmpty);
        final nameMatches =
            normalizedName.isNotEmpty &&
            portfolio.modelName.trim().toLowerCase() == normalizedName;
        final idMatches = normalizedId.isNotEmpty && ids.contains(normalizedId);
        if (nameMatches || idMatches) {
          matched = portfolio;
          break;
        }
      } catch (e) {
        debugPrint(
          '[RebalanceStatusService] Skipping malformed subscription while resolving $modelName: $e',
        );
      }
    }

    if (matched == null) return null;

    // Enrich the subscription with the latest canonical recommendation. The
    // review page repeats this fetch defensively before calculation.
    try {
      CacheService.instance.invalidate(
        'aq/model-portfolio/strategy:${matched.modelName}',
      );
      final response = await AqApiService.instance.getStrategyDetails(
        matched.modelName,
      );
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is Map) {
          final strategy = ModelPortfolio.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          matched = matched.mergeStrategyData(strategy);
        }
      }
    } catch (e) {
      debugPrint(
        '[RebalanceStatusService] Strategy enrichment failed for $modelName: $e',
      );
    }

    return matched;
  }

  /// `/rebalance/get-repair` runs a full broker-verified repair on the server
  /// for every call. The home card refreshes every 60 s; when the answer is a
  /// refusal the app cannot act on by itself (a dead broker session answers
  /// 503 `broker_auth_required`), re-asking every minute changes nothing —
  /// on 2026-09-22 one account produced ~70 such calls in an hour. Remember
  /// the refusal per account and hold off; the customer's next reconnect or
  /// an explicit refresh clears it.
  static final Map<String, DateTime> _repairBackoffUntil = {};
  static final Map<String, Map<String, dynamic>> _lastAccountRecovery = {};

  static String _accountKey(String email, String broker) =>
      '${email.toLowerCase()}|${broker.toLowerCase()}';

  /// The last `accountRecovery` refusal for this account, if the server is
  /// asking the customer for something (e.g. `nextAction.code == 'reconnect'`).
  static Map<String, dynamic>? lastAccountRecovery(
    String email,
    String broker,
  ) => _lastAccountRecovery[_accountKey(email, broker)];

  /// True when the server's last answer asked for a broker reconnect.
  static bool brokerReconnectNeeded(String email, String broker) {
    final recovery = lastAccountRecovery(email, broker);
    final next = recovery?['nextAction'];
    return next is Map && next['code'] == 'reconnect';
  }

  /// Forget a refusal (after a reconnect, or an explicit refresh).
  static void clearRepairBackoff(String email, String broker) {
    _repairBackoffUntil.remove(_accountKey(email, broker));
    _lastAccountRecovery.remove(_accountKey(email, broker));
  }

  static void clearAllRepairBackoff(String? email) {
    if (email == null || email.isEmpty) return;
    final prefix = '${email.toLowerCase()}|';
    _repairBackoffUntil.removeWhere((k, _) => k.startsWith(prefix));
    _lastAccountRecovery.removeWhere((k, _) => k.startsWith(prefix));
  }

  static Duration _backoffFor(int statusCode, Map<String, dynamic>? recovery) {
    final reason = (recovery?['reason'] ?? '').toString();
    if (reason == 'broker_auth_required' ||
        reason == 'broker_snapshot_unavailable') {
      return const Duration(minutes: 10);
    }
    if (statusCode == 503) return const Duration(minutes: 5);
    return const Duration(minutes: 2);
  }

  static Future<Map<String, Map<String, dynamic>>> _fetchCanonicalDeployments(
    String email,
    String broker,
    List<dynamic> subscriptions,
  ) async {
    if (broker.isEmpty || broker.toLowerCase() == 'dummybroker') return {};
    final backoffUntil = _repairBackoffUntil[_accountKey(email, broker)];
    if (backoffUntil != null && DateTime.now().isBefore(backoffUntil)) {
      debugPrint(
        '[RebalanceStatusService] get-repair held back for $broker until $backoffUntil',
      );
      return {};
    }
    final grouped = <String, Set<String>>{};
    for (final raw in subscriptions.whereType<Map>()) {
      final model = raw['model'] is Map ? raw['model'] as Map : raw;
      final advisor = (model['advisor'] ?? raw['advisor'] ?? '').toString();
      final name =
          (raw['model_name'] ??
                  raw['modelName'] ??
                  model['model_name'] ??
                  model['modelName'] ??
                  '')
              .toString();
      if (advisor.isNotEmpty && name.isNotEmpty) {
        grouped.putIfAbsent(advisor, () => <String>{}).add(name);
      }
    }
    final canonical = <String, Map<String, dynamic>>{};
    await Future.wait(
      grouped.entries.map((entry) async {
        try {
          final response = await AqApiService.instance.getRepairTrades(
            email: email,
            modelNames: entry.value.toList(),
            advisor: entry.key,
            userBroker: broker,
          );
          if (response.statusCode != 200) {
            Map<String, dynamic>? recovery;
            try {
              final decoded = json.decode(response.body);
              if (decoded is Map && decoded['accountRecovery'] is Map) {
                recovery = Map<String, dynamic>.from(
                  decoded['accountRecovery'],
                );
              }
            } catch (_) {}
            final key = _accountKey(email, broker);
            _repairBackoffUntil[key] = DateTime.now().add(
              _backoffFor(response.statusCode, recovery),
            );
            if (recovery != null) _lastAccountRecovery[key] = recovery;
            debugPrint(
              '[RebalanceStatusService] get-repair ${response.statusCode} '
              'reason=${recovery?['reason']} — backing off',
            );
            return;
          }
          _repairBackoffUntil.remove(_accountKey(email, broker));
          _lastAccountRecovery.remove(_accountKey(email, broker));
          final body = json.decode(response.body);
          final rows = body is Map && body['models'] is List
              ? body['models'] as List
              : const [];
          for (final row in rows.whereType<Map>()) {
            final item = Map<String, dynamic>.from(row);
            item['_advisor'] = entry.key;
            final name = (item['modelName'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
            if (name.isNotEmpty) canonical[name] = item;
          }
        } catch (error) {
          debugPrint(
            '[RebalanceStatusService] canonical deployment unavailable for ${entry.key}: $error',
          );
        }
      }),
    );
    return canonical;
  }

  /// Exact account-scoped execution matching. A DummyBroker projection must
  /// never hide a real broker's toExecute/Repair state.
  static Map<String, dynamic>? _matchExecution(
    dynamic rawExec,
    String email,
    String connectedBroker,
  ) {
    if (rawExec is List) {
      if (rawExec.isEmpty) return {'executionStatus': 'toExecute'};

      // Tier 1: exact broker match
      Map<String, dynamic>? brokerMatch;
      Map<String, dynamic>? anyEmailMatch;

      for (final item in rawExec) {
        if (item is! Map) continue;
        final execEmail = (item['user_email'] ?? '').toString().toLowerCase();
        final execBroker = (item['user_broker'] ?? item['broker'] ?? '')
            .toString()
            .toLowerCase();

        if (execEmail != email.toLowerCase()) continue;

        // Tier 1: exact broker match
        if (execBroker == connectedBroker.toLowerCase()) {
          brokerMatch ??= Map<String, dynamic>.from(item);
        }
        anyEmailMatch ??= Map<String, dynamic>.from(item);
      }

      if (brokerMatch != null) return brokerMatch;
      if (connectedBroker.toLowerCase() == 'dummybroker' &&
          anyEmailMatch != null) {
        return anyEmailMatch;
      }

      // No record for this broker → fresh
      return {'executionStatus': 'toExecute'};
    } else if (rawExec is Map) {
      final execBroker = (rawExec['user_broker'] ?? rawExec['broker'] ?? '')
          .toString()
          .toLowerCase();
      if (execBroker.isEmpty || execBroker == connectedBroker.toLowerCase()) {
        return Map<String, dynamic>.from(rawExec);
      }
      return {'executionStatus': 'toExecute'};
    }
    return null;
  }

  /// Fetch all pending rebalances for a user's subscribed strategies.
  ///
  /// Returns an empty list if the user has no subscriptions or no
  /// pending rebalances.
  static Future<List<PendingRebalance>> fetchPendingRebalances(
    String email, {
    String? connectedBroker,
  }) async {
    if (email.isEmpty) return [];
    // No broker connected → fall back to DummyBroker
    connectedBroker ??= 'DummyBroker';

    try {
      final statuses = await fetchAllRebalanceStatuses(
        email,
        connectedBroker: connectedBroker,
      );
      final pending = statuses.values
          .where((status) => status.cardState != RebalanceCardState.executed)
          .map(
            (status) => PendingRebalance(
              modelName: status.modelName,
              modelId: status.modelId,
              rebalanceDate: status.rebalanceDate,
              executionStatus: status.executionStatus,
              broker: status.broker,
              advisor: status.advisor,
            ),
          )
          .toList();
      debugPrint(
        '[RebalanceStatusService] pending rebalances: ${pending.length}',
      );
      return pending;
    } catch (e) {
      debugPrint('[RebalanceStatusService] error: $e');
      return [];
    }
  }

  /// Fetch rebalance status for ALL subscribed portfolios (not just pending ones).
  /// Returns a map of modelName → PortfolioRebalanceStatus.
  ///
  /// [connectedBroker] — the user's currently connected broker name.
  /// When provided, finds the execution record matching this specific broker
  /// (prod pattern: each broker has its own entry in subscriberExecutions).
  /// If no record exists for this broker, status defaults to "toExecute".
  static Future<Map<String, PortfolioRebalanceStatus>>
  fetchAllRebalanceStatuses(String email, {String? connectedBroker}) async {
    if (email.isEmpty) return {};
    // No broker connected → fall back to DummyBroker
    connectedBroker ??= 'DummyBroker';

    try {
      final subscriptions = await _fetchSubscriptions(email);
      if (subscriptions.isEmpty) return {};
      final canonicalDeployments = await _fetchCanonicalDeployments(
        email,
        connectedBroker,
        subscriptions,
      );

      final statuses = <String, PortfolioRebalanceStatus>{};

      for (final sub in subscriptions) {
        if (sub is! Map) continue;

        final modelName =
            sub['model_name']?.toString() ?? sub['modelName']?.toString() ?? '';
        // Try multiple shapes: sub['model'] (nested) or sub itself (flat)
        Map<String, dynamic>? model;
        if (sub['model'] is Map) {
          model = Map<String, dynamic>.from(sub['model']);
        } else {
          // Flat shape — rebalanceHistory may be directly on sub
          model = Map<String, dynamic>.from(sub);
        }
        if (modelName.isEmpty) continue;

        final rebalanceHistory =
            (model['rebalanceHistory'] ?? model['rebalance_history'] ?? [])
                as List<dynamic>? ??
            [];
        if (rebalanceHistory.isEmpty) continue;

        // Match AlphaB2B: identify the newest recommendation by date first,
        // then inspect only that recommendation's execution. Walking the array
        // backwards is incorrect because APIs may return newest-first and can
        // make an older executed/repair row mask a newly published rebalance.
        final datedRebalances = rebalanceHistory.indexed
            .where((entry) => entry.$2 is Map)
            .map((entry) => (entry.$1, Map<String, dynamic>.from(entry.$2)))
            .toList();
        datedRebalances.sort((a, b) {
          final aDate = DateTime.tryParse(
            (a.$2['rebalanceDate'] ?? a.$2['date'] ?? '').toString(),
          );
          final bDate = DateTime.tryParse(
            (b.$2['rebalanceDate'] ?? b.$2['date'] ?? '').toString(),
          );
          if (aDate == null && bDate == null) return b.$1.compareTo(a.$1);
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          final dateOrder = bDate.compareTo(aDate);
          return dateOrder != 0 ? dateOrder : b.$1.compareTo(a.$1);
        });

        for (final datedRebalance in datedRebalances.take(1)) {
          final rebalance = datedRebalance.$2;

          final rawExec =
              rebalance['execution'] ??
              rebalance['subscriberExecutions'] ??
              rebalance;

          // Exact account projection; canonical deployment state is overlaid below.
          final execData = _matchExecution(rawExec, email, connectedBroker);
          if (execData == null) break;

          final status =
              (execData['executionStatus'] ??
                      execData['status'] ??
                      execData['userExecution']?['status'] ??
                      '')
                  .toString()
                  .toLowerCase();

          // The card is scoped to the current recommendation, not merely the
          // long-lived portfolio/subscription document. AlphaB2B keys repair
          // precedence against latest.model_Id for this reason.
          final modelId =
              (rebalance['model_Id'] ?? rebalance['model_id'])?.toString() ??
              sub['_id']?.toString() ??
              sub['id']?.toString() ??
              sub['model_id']?.toString() ??
              '';
          final broker =
              (execData['user_broker'] ??
                      execData['broker'] ??
                      connectedBroker ??
                      'DummyBroker')
                  .toString();
          final executionBroker =
              (execData['user_broker'] ?? execData['broker'])?.toString();
          final advisor = (model['advisor'] ?? sub['advisor'] ?? '').toString();
          final rebalanceDate =
              (rebalance['rebalanceDate'] ?? rebalance['date'])?.toString();

          statuses[modelName] = PortfolioRebalanceStatus(
            modelName: modelName,
            modelId: modelId,
            rebalanceDate: rebalanceDate,
            executionStatus: status,
            broker: broker,
            executionBroker: executionBroker,
            advisor: advisor,
            cardState: PortfolioRebalanceStatus.cardStateFromStatus(status),
          );
          break; // only latest rebalance
        }
      }

      // The versioned execution row is a projection; get-repair's canonical
      // deployment decision owns completion/Repair/verification presentation.
      for (final entry in canonicalDeployments.entries) {
        final existingKey = statuses.keys.cast<String?>().firstWhere(
          (key) => key?.trim().toLowerCase() == entry.key,
          orElse: () => null,
        );
        final current = existingKey == null ? null : statuses[existingKey];
        final item = entry.value;
        final canonicalRecommendationId =
            (item['completionRecommendationId'] ?? item['modelId'])
                ?.toString()
                .trim();
        final currentRecommendationId = current?.modelId.trim();
        final explicitlySuperseded = item['requiresFreshRebalance'] == true;
        if (currentRecommendationId?.isNotEmpty == true &&
            canonicalRecommendationId?.isNotEmpty == true &&
            currentRecommendationId != canonicalRecommendationId &&
            !explicitlySuperseded) {
          // Do not let a residual response from an older recommendation turn
          // a newly published rebalance back into Repair Portfolio. A genuine
          // supersession is carried explicitly as requiresFreshRebalance.
          continue;
        }
        final modelName =
            item['modelName']?.toString() ?? current?.modelName ?? entry.key;
        final executionStatus =
            item['executionStatus']?.toString() ??
            current?.executionStatus ??
            'toExecute';
        final deploymentStatus = item['deploymentStatus']?.toString();
        statuses[existingKey ?? modelName] = PortfolioRebalanceStatus(
          modelName: modelName,
          modelId: item['modelId']?.toString() ?? current?.modelId ?? '',
          rebalanceDate: current?.rebalanceDate,
          executionStatus: executionStatus,
          broker:
              item['userBroker']?.toString() ??
              current?.broker ??
              connectedBroker,
          executionBroker:
              item['userBroker']?.toString() ?? current?.executionBroker,
          advisor: current?.advisor ?? item['_advisor']?.toString() ?? '',
          cardState: PortfolioRebalanceStatus.cardStateFromDeploymentStatus(
            deploymentStatus,
            executionStatus,
          ),
          deploymentStatus: deploymentStatus,
          repairStatus: item['repairStatus']?.toString(),
          reconciliationPending: item['reconciliationPending'] == true,
          requiresFreshRebalance: item['requiresFreshRebalance'] == true,
          hasConfirmedFills:
              PortfolioRebalanceStatus.confirmedFillsFromDeployment(item),
          message: item['message']?.toString(),
        );
      }

      debugPrint(
        '[RebalanceStatusService] fetchAll statuses: ${statuses.length}',
      );
      return statuses;
    } catch (e) {
      debugPrint('[RebalanceStatusService] fetchAll error: $e');
      return {};
    }
  }

  /// Fetch the user's currently active broker name (fresh, not cached).
  ///
  /// Priority (matching prod RebalanceCard.js — uses userDetails.user_broker):
  ///   1. user_broker — the actively selected broker
  ///   2. primary_broker — explicit primary selection (multi-broker support)
  ///   3. First "connected" entry in connected_brokers array
  ///   4. null → caller defaults to DummyBroker
  static Future<String?> fetchConnectedBrokerName(String email) async {
    try {
      AqApiService.instance.invalidateUserCache();
      final userDetails = await AqApiService.instance.getUserDetails(email);
      if (userDetails != null) {
        // 1. user_broker — single source of truth (matches prod)
        final userBroker = (userDetails['user_broker'] ?? '').toString();
        if (userBroker.isNotEmpty) return userBroker;

        // 2. primary_broker — multi-broker primary selection
        final primaryBroker = (userDetails['primary_broker'] ?? '').toString();
        if (primaryBroker.isNotEmpty) return primaryBroker;

        // 3. First connected broker from connected_brokers array
        final connectedBrokers = userDetails['connected_brokers'];
        if (connectedBrokers is List) {
          for (final b in connectedBrokers) {
            if (b is Map) {
              final status = (b['status'] ?? '').toString().toLowerCase();
              if (status == 'connected') {
                final name = (b['broker'] ?? b['broker_name'] ?? '').toString();
                if (name.isNotEmpty) return name;
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[RebalanceStatusService] fetchConnectedBrokerName error: $e');
    }
    return null;
  }
}
