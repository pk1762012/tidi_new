import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';

import 'CurrentHoldingsPreviewPage.dart';

/// The single normal-entry boundary for model-portfolio rebalances.
///
/// Every customer action enters Current Holdings, then the canonical server
/// calculation/review, and finally guarded broker execution. Repair remains a
/// separate mode because it replays only a server-frozen failed-trade plan.
class CanonicalRebalanceFlow {
  CanonicalRebalanceFlow._();

  static Future<bool?> open({
    required BuildContext context,
    required ModelPortfolio portfolio,
    required String email,
    int rebalanceFlag = 0,
    BrokerConnection? brokerConnection,
    String? userBroker,
    bool replaceCurrentRoute = false,
  }) {
    final route = MaterialPageRoute<bool>(
      builder: (_) => CurrentHoldingsPreviewPage(
        portfolio: portfolio,
        email: email,
        rebalanceFlag: rebalanceFlag,
        brokerConnection: brokerConnection,
        userBroker: userBroker,
      ),
    );
    return replaceCurrentRoute
        ? Navigator.of(context).pushReplacement<bool, bool>(route)
        : Navigator.of(context).push<bool>(route);
  }

  /// Resolve a notification/deep-link identity against the user's canonical
  /// subscription before entering the shared flow. Raw notification trades
  /// never reach order execution.
  static Future<bool?> openFromIdentity({
    required BuildContext context,
    required String email,
    required String modelName,
    String? modelId,
    BrokerConnection? brokerConnection,
  }) async {
    final portfolio = await RebalanceStatusService.resolveSubscribedPortfolio(
      email: email,
      modelName: modelName,
      modelId: modelId,
    );
    if (portfolio == null) {
      throw StateError(
        'This rebalance is not available in the current subscription. Refresh your portfolios and try again.',
      );
    }
    if (!context.mounted) return null;
    return open(
      context: context,
      portfolio: portfolio,
      email: email,
      brokerConnection: brokerConnection,
      userBroker: brokerConnection?.broker,
    );
  }
}
