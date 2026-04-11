import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'ApiService.dart';
import 'AqApiService.dart';
import 'CacheService.dart';

/// Color-coded card states matching the rgx_app rebalance flow.
enum RebalanceCardState {
  pending,              // Blue — "View and act"
  executed,             // Grey — "No action due"
  partiallyExecuted,    // Orange — "Retry Rebalance"
  pendingVerification,  // Amber — "Verifying Order Status..."
  failed,               // Red — "View/action on updates"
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

  PortfolioRebalanceStatus({
    required this.modelName,
    required this.modelId,
    this.rebalanceDate,
    required this.executionStatus,
    required this.broker,
    this.executionBroker,
    required this.advisor,
    required this.cardState,
  });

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

  /// Fetch subscribed strategies via tidi_Front_back (which resolves all emails
  /// including aqEmail from subscription records), falling back to direct AQ API.
  /// This fixes the email mismatch issue where the user's login email differs
  /// from the email used for AQ subscriptions.
  static Future<List<dynamic>> _fetchSubscriptions(String email) async {
    // Primary: tidi_Front_back API (resolves email internally from JWT)
    try {
      final tidiResp = await ApiService().getUserModelPortfolioSubscriptions();
      if (tidiResp.statusCode >= 200 && tidiResp.statusCode < 300) {
        final body = json.decode(tidiResp.body);
        final List<dynamic> strategies = body is List
            ? body
            : (body is Map
                ? (body['subscriptions'] ?? body['subscribedPortfolios'] ?? body['data'] ?? [])
                : []);
        if (strategies.isNotEmpty) {
          debugPrint('[RebalanceStatusService] Got ${strategies.length} subscriptions via tidi backend');
          return strategies;
        }
      }
    } catch (e) {
      debugPrint('[RebalanceStatusService] tidi backend error (will fallback): $e');
    }

    // Fallback: direct AQ API with provided email
    CacheService.instance.invalidate('aq/model-portfolio/subscribed:$email');
    final response = await AqApiService.instance.getSubscribedStrategies(email);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final body = json.decode(response.body);
      final List<dynamic> strategies = body is List
          ? body
          : (body['subscribedPortfolios'] ?? body['data'] ?? []);
      debugPrint('[RebalanceStatusService] Got ${strategies.length} subscriptions via AQ fallback');
      return strategies;
    }
    return [];
  }

  /// 3-tier execution matching — mirrors prod StockRecommendation.js (lines 3051-3065):
  ///   1. Match by (user_email, user_broker) for the connected broker
  ///   2. Fallback to DummyBroker record (markAsExecuted always writes DummyBroker)
  ///   3. If no broker at all, use first matching email record
  ///
  /// Special case: if the current broker's entry is `toExecute` but DummyBroker
  /// shows `executed`, return the DummyBroker entry. This handles the scenario
  /// where a user executed via DummyBroker first, then connected a real broker
  /// (which creates a fresh `toExecute` entry). The portfolio is already
  /// aligned from the DummyBroker execution — the new broker entry is stale.
  static Map<String, dynamic>? _matchExecution(
    dynamic rawExec,
    String email,
    String connectedBroker,
  ) {
    if (rawExec is List) {
      if (rawExec.isEmpty) return {'executionStatus': 'toExecute'};

      // Tier 1: exact broker match
      Map<String, dynamic>? brokerMatch;
      Map<String, dynamic>? dummyMatch;
      Map<String, dynamic>? anyEmailMatch;

      for (final item in rawExec) {
        if (item is! Map) continue;
        final execEmail = (item['user_email'] ?? '').toString().toLowerCase();
        final execBroker = (item['user_broker'] ?? item['broker'] ?? '').toString().toLowerCase();

        if (execEmail != email.toLowerCase()) continue;

        // Tier 1: exact broker match
        if (execBroker == connectedBroker.toLowerCase()) {
          brokerMatch ??= Map<String, dynamic>.from(item);
        }
        // Tier 2: DummyBroker fallback
        if (execBroker == 'dummybroker') {
          dummyMatch ??= Map<String, dynamic>.from(item);
        }
        // Tier 3: any email match
        anyEmailMatch ??= Map<String, dynamic>.from(item);
      }

      // If current broker has an entry, check if DummyBroker is already executed.
      // When DummyBroker is executed but the current broker is still toExecute,
      // the portfolio is already aligned — use the DummyBroker status.
      if (brokerMatch != null) {
        final brokerStatus = (brokerMatch['executionStatus'] ?? brokerMatch['status'] ?? '').toString().toLowerCase();
        if (brokerStatus == 'toexecute' || brokerStatus.isEmpty) {
          final dummyStatus = (dummyMatch?['executionStatus'] ?? dummyMatch?['status'] ?? '').toString().toLowerCase();
          if (dummyStatus == 'executed' && dummyMatch != null) {
            return dummyMatch;
          }
        }
        return brokerMatch;
      }

      // Tier 2
      if (dummyMatch != null) return dummyMatch;
      // Tier 3: only when no broker specified
      if (connectedBroker.toLowerCase() == 'dummybroker' && anyEmailMatch != null) {
        return anyEmailMatch;
      }

      // No record for this broker → fresh
      return {'executionStatus': 'toExecute'};
    } else if (rawExec is Map) {
      final execBroker = (rawExec['user_broker'] ?? rawExec['broker'] ?? '').toString().toLowerCase();
      if (execBroker.isEmpty ||
          execBroker == connectedBroker.toLowerCase() ||
          execBroker == 'dummybroker') {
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
      final subscriptions = await _fetchSubscriptions(email);
      if (subscriptions.isEmpty) return [];

      final pending = <PendingRebalance>[];

      for (final sub in subscriptions) {
        if (sub is! Map) continue;

        final modelName = sub['model_name']?.toString() ?? sub['modelName']?.toString() ?? '';
        final model = sub['model'] as Map<String, dynamic>?;
        if (model == null) continue;

        final rebalanceHistory = model['rebalanceHistory'] as List<dynamic>? ?? [];

        // Find the latest rebalance with execution status
        for (final rebalance in rebalanceHistory.reversed) {
          final rawExec = rebalance['execution'] ??
              rebalance['subscriberExecutions'] ??
              rebalance;

          // 3-tier execution matching (prod StockRecommendation.js pattern)
          final execData = _matchExecution(rawExec, email, connectedBroker);
          if (execData == null) continue;

          final status = (execData['executionStatus'] ??
                  execData['status'] ??
                  execData['userExecution']?['status'] ??
                  '')
              .toString()
              .toLowerCase();

          // Check for pending/toExecute/partial statuses
          if (status == 'toexecute' ||
              status == 'pending' ||
              status == 'partial' ||
              status == '') {
            pending.add(PendingRebalance(
              modelName: modelName,
              modelId: sub['_id']?.toString() ?? sub['id']?.toString() ?? sub['model_id']?.toString() ?? '',
              rebalanceDate: (rebalance['rebalanceDate'] ?? rebalance['date'])?.toString(),
              executionStatus: status,
              broker: (execData['user_broker'] ?? execData['broker'] ?? connectedBroker ?? 'DummyBroker').toString(),
              advisor: (model['advisor'] ?? sub['advisor'] ?? '').toString(),
            ));
            break;
          }
        }
      }

      debugPrint('[RebalanceStatusService] pending rebalances: ${pending.length}');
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
  static Future<Map<String, PortfolioRebalanceStatus>> fetchAllRebalanceStatuses(
    String email, {
    String? connectedBroker,
  }) async {
    if (email.isEmpty) return {};
    // No broker connected → fall back to DummyBroker
    connectedBroker ??= 'DummyBroker';

    try {
      final subscriptions = await _fetchSubscriptions(email);
      if (subscriptions.isEmpty) return {};

      final statuses = <String, PortfolioRebalanceStatus>{};

      for (final sub in subscriptions) {
        if (sub is! Map) continue;

        final modelName = sub['model_name']?.toString() ?? sub['modelName']?.toString() ?? '';
        // Try multiple shapes: sub['model'] (nested) or sub itself (flat)
        Map<String, dynamic>? model;
        if (sub['model'] is Map) {
          model = Map<String, dynamic>.from(sub['model']);
        } else {
          // Flat shape — rebalanceHistory may be directly on sub
          model = Map<String, dynamic>.from(sub);
        }
        if (modelName.isEmpty) continue;

        final rebalanceHistory = (model['rebalanceHistory'] ?? model['rebalance_history'] ?? []) as List<dynamic>? ?? [];
        if (rebalanceHistory.isEmpty) continue;

        // Find the latest rebalance with execution status for this user
        for (final rebalance in rebalanceHistory.reversed) {
          if (rebalance is! Map) continue;

          final rawExec = rebalance['execution'] ??
              rebalance['subscriberExecutions'] ??
              rebalance;

          // 3-tier execution matching (prod StockRecommendation.js pattern)
          final execData = _matchExecution(rawExec, email, connectedBroker);
          if (execData == null) continue;

          final status = (execData['executionStatus'] ??
                  execData['status'] ??
                  execData['userExecution']?['status'] ??
                  '')
              .toString()
              .toLowerCase();

          final modelId = sub['_id']?.toString() ??
              sub['id']?.toString() ??
              sub['model_id']?.toString() ?? '';
          final broker = (execData['user_broker'] ?? execData['broker'] ?? connectedBroker ?? 'DummyBroker').toString();
          final executionBroker = (execData['user_broker'] ?? execData['broker'])?.toString();
          final advisor = (model['advisor'] ?? sub['advisor'] ?? '').toString();
          final rebalanceDate = (rebalance['rebalanceDate'] ?? rebalance['date'])?.toString();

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

      debugPrint('[RebalanceStatusService] fetchAll statuses: ${statuses.length}');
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
