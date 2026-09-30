import 'dart:convert';

import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';

/// A manual Repair refresh may perform the backend's live account recovery
/// (up to 30 seconds) and then broker-order verification (up to 12 seconds).
/// Background card polling keeps the API client's 10-second default; only
/// this explicit customer action waits for the authoritative result.
const manualRepairLookupTimeout = Duration(seconds: 45);

class RepairResumePlan {
  final String uniqueId;
  final String? planId;
  final Object? planVersion;
  final List<Map<String, dynamic>> trades;

  const RepairResumePlan({
    required this.uniqueId,
    required this.planId,
    required this.planVersion,
    required this.trades,
  });
}

class RepairResumeResolution {
  final RepairResumePlan? plan;
  final String message;
  final bool recoveryReady;

  const RepairResumeResolution({
    this.plan,
    required this.message,
    this.recoveryReady = false,
  });
}

bool _accountRecoveryReady(dynamic response) {
  if (response is! Map) return false;
  if (response['ready'] == true) return true;
  final recovery = response['accountRecovery'];
  return recovery is Map && recovery['blocked'] == false;
}

int _quantity(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// Preserve the backend's exact residual quantities and immutable Publisher
/// tags. Never derive a repair basket from the stale rebalance review actions.
Map<String, dynamic>? normalizeRepairTrade(Map<String, dynamic> trade) {
  final symbol =
      (trade['advSymbol'] ?? trade['symbol'] ?? trade['tradingSymbol'])
          ?.toString()
          .trim();
  final quantity = _quantity(trade['advQTY'] ?? trade['quantity']);
  final side = (trade['transactionType'] ?? 'BUY')
      .toString()
      .trim()
      .toUpperCase();
  final exchange = (trade['advExchange'] ?? trade['exchange'])
      ?.toString()
      .trim()
      .toUpperCase();
  if (symbol == null ||
      symbol.isEmpty ||
      quantity <= 0 ||
      exchange == null ||
      exchange.isEmpty ||
      !const {'BUY', 'SELL'}.contains(side)) {
    return null;
  }
  final tag = (trade['zerodhaTradeId'] ?? trade['publisherTag'] ?? trade['tag'])
      ?.toString()
      .trim();
  return {
    ...trade,
    'symbol': symbol,
    'quantity': quantity,
    'exchange': exchange,
    'transactionType': side,
    if (tag != null && tag.isNotEmpty) 'zerodhaTradeId': tag,
  };
}

RepairResumeResolution resolveRepairResumePlan({
  required int statusCode,
  required dynamic response,
  required ModelPortfolio portfolio,
  required String broker,
}) {
  final accountReady = _accountRecoveryReady(response);
  if (statusCode != 200) {
    final message = response is Map ? response['message']?.toString() : null;
    return RepairResumeResolution(
      message: message?.isNotEmpty == true
          ? message!
          : 'Broker verification is unavailable. Please check again; no order was opened.',
      // A no-repair 404 is returned only after the shared account barrier is
      // clear. A fresh Calculate is then safe; the server still authorizes any
      // replacement plan before an order can be placed.
      recoveryReady:
          accountReady ||
          (statusCode == 404 &&
              message?.toLowerCase().contains('no matching documents') == true),
    );
  }
  final rows = response is List
      ? response
      : response is Map
      ? (response['models'] is List
            ? response['models'] as List
            : response['data'] is List
            ? response['data'] as List
            : const [])
      : const [];
  Map? model;
  for (final candidate in rows.whereType<Map>()) {
    final id = candidate['modelId']?.toString();
    final name = candidate['modelName']?.toString().trim().toLowerCase();
    if (id == portfolio.id ||
        id == portfolio.strategyId ||
        name == portfolio.modelName.trim().toLowerCase()) {
      model = candidate;
      break;
    }
  }
  if (model == null) {
    return RepairResumeResolution(
      message:
          'No broker-verified repair plan is available yet. Refresh and check again.',
      recoveryReady: accountReady,
    );
  }
  final resolvedBroker = model['userBroker']?.toString().trim();
  if (resolvedBroker != null &&
      resolvedBroker.isNotEmpty &&
      resolvedBroker.toLowerCase() != broker.toLowerCase()) {
    return const RepairResumeResolution(
      message:
          'The active broker changed. Refresh the portfolio and reconnect before repair.',
    );
  }
  if (model['reconciliationPending'] == true ||
      model['repairStatus'] == 'reconciling' ||
      model['planStatus'] == 'attempt_in_flight') {
    return const RepairResumeResolution(
      message:
          'Broker orders are still being checked. Check again shortly; only broker-verified remaining orders will be offered.',
    );
  }
  if (model['verificationStatus'] == 'unknown') {
    return const RepairResumeResolution(
      message:
          'Broker verification is incomplete. No repair order can be opened yet.',
    );
  }
  final rawTrades = model['failedTrades'];
  if (rawTrades is! List || rawTrades.isEmpty) {
    return RepairResumeResolution(
      message: model['message']?.toString().isNotEmpty == true
          ? model['message'].toString()
          : 'No remaining broker-verified order is available for repair.',
      recoveryReady: accountReady,
    );
  }
  final trades = <Map<String, dynamic>>[];
  for (final raw in rawTrades) {
    if (raw is! Map) {
      return const RepairResumeResolution(
        message:
            'The repair plan contains an invalid order. Refresh before trading.',
      );
    }
    final trade = normalizeRepairTrade(Map<String, dynamic>.from(raw));
    if (trade == null) {
      return const RepairResumeResolution(
        message:
            'The repair plan contains an invalid order. Refresh before trading.',
      );
    }
    if (trade['isPending'] == true &&
        (trade['pendingOrderId']?.toString().isNotEmpty ?? false)) {
      return const RepairResumeResolution(
        message:
            'An order still needs broker verification before repair. No new basket was opened.',
      );
    }
    if (broker.toLowerCase() == 'zerodha' &&
        (trade['zerodhaTradeId']?.toString().isNotEmpty != true)) {
      return const RepairResumeResolution(
        message:
            'The frozen Zerodha repair tag is unavailable. No new basket was opened.',
      );
    }
    trades.add(trade);
  }
  final uniqueId = model['uniqueId']?.toString().trim() ?? '';
  final planId = model['planId']?.toString().trim();
  if (uniqueId.isEmpty ||
      (broker.toLowerCase() == 'zerodha' &&
          (planId == null || planId.isEmpty))) {
    return const RepairResumeResolution(
      message:
          'A frozen broker-verified repair plan is not ready. Refresh before trading.',
    );
  }
  return RepairResumeResolution(
    plan: RepairResumePlan(
      uniqueId: uniqueId,
      planId: planId,
      planVersion: model['planVersion'],
      trades: trades,
    ),
    message:
        '${trades.length} remaining order${trades.length == 1 ? '' : 's'} verified for repair.',
  );
}

/// Single fresh repair lookup for both the partial-review CTA and portfolio
/// Repair entry. Neither path may execute cached failedTrades from page load.
Future<RepairResumeResolution> fetchRepairResumePlan({
  required ModelPortfolio portfolio,
  required String email,
  required String broker,
}) async {
  final response = await AqApiService.instance.getRepairTrades(
    email: email,
    modelNames: [portfolio.modelName],
    advisor: portfolio.advisor,
    userBroker: broker,
    refreshAccount: true,
    timeout: manualRepairLookupTimeout,
  );
  return resolveRepairResumePlan(
    statusCode: response.statusCode,
    response: jsonDecode(response.body),
    portfolio: portfolio,
    broker: broker,
  );
}
