import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/portfolio/repair_resume_plan.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';

void main() {
  test('manual repair lookup outlives the backend verification budget', () {
    expect(manualRepairLookupTimeout, const Duration(seconds: 45));
    expect(manualRepairLookupTimeout, greaterThan(const Duration(seconds: 42)));
  });

  final portfolio = ModelPortfolio(
    id: 'model-1',
    advisor: 'tidi',
    modelName: 'test',
    minInvestment: 1000,
  );

  Map<String, dynamic> response({Map<String, dynamic>? trade}) => {
    'models': [
      {
        'modelId': 'model-1',
        'modelName': 'test',
        'uniqueId': 'allocation-1',
        'planId': 'repair-plan-2',
        'planVersion': 3,
        'repairStatus': 'repair_required',
        'verificationStatus': 'verified',
        'failedTrades': [
          trade ??
              {
                'advSymbol': 'TAPARIA',
                'advQTY': 14,
                'advExchange': 'BSE',
                'transactionType': 'BUY',
                'zerodhaTradeId': 'new-repair-tag',
                'sourceZerodhaTradeId': 'old-allocation-tag',
              },
        ],
      },
    ],
  };

  test('resume uses only backend residual quantity and new frozen tag', () {
    final resolution = resolveRepairResumePlan(
      statusCode: 200,
      response: response(),
      portfolio: portfolio,
      broker: 'Zerodha',
    );
    final plan = resolution.plan!;
    expect(plan.uniqueId, 'allocation-1');
    expect(plan.planId, 'repair-plan-2');
    expect(plan.planVersion, 3);
    expect(plan.trades, hasLength(1));
    expect(plan.trades.single['symbol'], 'TAPARIA');
    expect(plan.trades.single['quantity'], 14);
    expect(plan.trades.single['exchange'], 'BSE');
    expect(plan.trades.single['zerodhaTradeId'], 'new-repair-tag');
  });

  test('missing frozen plan or tag cannot open a Zerodha repair', () {
    final withoutTag = resolveRepairResumePlan(
      statusCode: 200,
      response: response(
        trade: {
          'advSymbol': 'TAPARIA',
          'advQTY': 14,
          'advExchange': 'BSE',
          'transactionType': 'BUY',
        },
      ),
      portfolio: portfolio,
      broker: 'Zerodha',
    );
    expect(withoutTag.plan, isNull);

    final withoutPlan = response();
    (withoutPlan['models'] as List).first.remove('planId');
    final result = resolveRepairResumePlan(
      statusCode: 200,
      response: withoutPlan,
      portfolio: portfolio,
      broker: 'Zerodha',
    );
    expect(result.plan, isNull);
  });

  test('reconciling and broker-pending orders never become repair baskets', () {
    final reconciling = response();
    (reconciling['models'] as List).first['reconciliationPending'] = true;
    expect(
      resolveRepairResumePlan(
        statusCode: 200,
        response: reconciling,
        portfolio: portfolio,
        broker: 'Zerodha',
      ).plan,
      isNull,
    );
    final pending = resolveRepairResumePlan(
      statusCode: 200,
      response: response(
        trade: {
          'advSymbol': 'TAPARIA',
          'advQTY': 14,
          'advExchange': 'BSE',
          'transactionType': 'BUY',
          'zerodhaTradeId': 'new-repair-tag',
          'isPending': true,
          'pendingOrderId': 'broker-open-1',
        },
      ),
      portfolio: portfolio,
      broker: 'Zerodha',
    );
    expect(pending.plan, isNull);
  });

  test('broker verification error is actionable but never creates a plan', () {
    final result = resolveRepairResumePlan(
      statusCode: 409,
      response: {'message': 'Broker book verification is pending.'},
      portfolio: portfolio,
      broker: 'Zerodha',
    );
    expect(result.plan, isNull);
    expect(result.message, 'Broker book verification is pending.');
    expect(result.recoveryReady, isFalse);
  });

  test('ready account with no repair plan can return to fresh calculation', () {
    final result = resolveRepairResumePlan(
      statusCode: 200,
      response: {
        'ready': true,
        'accountRecovery': {'blocked': false},
        'models': const [],
      },
      portfolio: portfolio,
      broker: 'Zerodha',
    );

    expect(result.plan, isNull);
    expect(result.recoveryReady, isTrue);
  });

  test('no matching repair after a clear barrier can recalculate', () {
    final result = resolveRepairResumePlan(
      statusCode: 404,
      response: {'message': 'No matching documents found'},
      portfolio: portfolio,
      broker: 'Zerodha',
    );

    expect(result.plan, isNull);
    expect(result.recoveryReady, isTrue);
  });
}
