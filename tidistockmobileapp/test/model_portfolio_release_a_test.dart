import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/RebalanceStatusService.dart';

void main() {
  group('canonical model-portfolio deployment states', () {
    test('complete is the only canonical completed card', () {
      expect(
        PortfolioRebalanceStatus.cardStateFromDeploymentStatus(
          'complete',
          'partial',
        ),
        RebalanceCardState.executed,
      );
    });

    test('repair and allocation review remain actionable', () {
      for (final status in ['repair_required', 'allocation_review_ready']) {
        expect(
          PortfolioRebalanceStatus.cardStateFromDeploymentStatus(
            status,
            'executed',
          ),
          RebalanceCardState.partiallyExecuted,
        );
      }
    });

    test('unknown broker truth remains verification pending', () {
      expect(
        PortfolioRebalanceStatus.cardStateFromDeploymentStatus(
          'verification_pending',
          'executed',
        ),
        RebalanceCardState.pendingVerification,
      );
    });

    test('fresh rebalance requirement never appears completed', () {
      expect(
        PortfolioRebalanceStatus.cardStateFromDeploymentStatus(
          'fresh_rebalance_required',
          'executed',
        ),
        RebalanceCardState.failed,
      );
    });
  });
}
