import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';

void main() {
  test('zero-fill repair is not described as partially executed', () {
    final item = <String, dynamic>{
      'failedTrades': [
        {'advSymbol': 'BRIDGESE', 'filledQty': 0, 'advQTY': 9},
        {'advSymbol': 'SWASTIVI', 'filledQty': '0', 'advQTY': 20},
      ],
    };

    expect(
      PortfolioRebalanceStatus.confirmedFillsFromDeployment(item),
      isFalse,
    );
    final status = PortfolioRebalanceStatus(
      modelName: 'test',
      modelId: 'model-1',
      executionStatus: 'partial',
      broker: 'ICICI Direct',
      advisor: 'tidi',
      cardState: RebalanceCardState.partiallyExecuted,
      deploymentStatus: 'repair_required',
      hasConfirmedFills: false,
    );
    expect(status.noOrdersWerePlaced, isTrue);

    final sellRetry = PortfolioRebalanceStatus(
      modelName: 'test',
      modelId: 'model-1',
      executionStatus: 'toExecute',
      broker: 'ICICI Direct',
      advisor: 'tidi',
      cardState: RebalanceCardState.partiallyExecuted,
      deploymentStatus: 'partial',
      repairStatus: 'sell_retry_required',
      hasConfirmedFills: false,
    );
    expect(sellRetry.noOrdersWerePlaced, isTrue);
  });

  test('positive fill evidence preserves partially executed display', () {
    final item = <String, dynamic>{
      'failedTrades': [
        {'advSymbol': 'BRIDGESE', 'filledQty': 4, 'advQTY': 5},
      ],
    };

    expect(PortfolioRebalanceStatus.confirmedFillsFromDeployment(item), isTrue);
  });

  test(
    'missing fill evidence remains unknown and does not claim zero fills',
    () {
      expect(
        PortfolioRebalanceStatus.confirmedFillsFromDeployment({
          'failedTrades': [
            {'advSymbol': 'BRIDGESE', 'advQTY': 9},
          ],
        }),
        isNull,
      );
    },
  );
}
