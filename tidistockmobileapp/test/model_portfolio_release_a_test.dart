import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:tidistockmobileapp/models/rebalance_entry.dart';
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

  test('rebalance history is chronological even when API is newest-first', () {
    final older = RebalanceHistoryEntry(
      modelId: 'old-model',
      rebalanceDate: DateTime.utc(2026, 9, 14),
    );
    final newest = RebalanceHistoryEntry(
      modelId: 'new-model',
      rebalanceDate: DateTime.utc(2026, 9, 15),
    );

    final ordered = RebalanceHistoryEntry.chronological([newest, older]);

    expect(ordered.last.modelId, 'new-model');
  });

  test('all normal rebalance entries use the canonical coordinator', () {
    const entryFiles = [
      'lib/widgets/PortfolioSummaryCard.dart',
      'lib/components/home/portfolio/InvestedPortfoliosPage.dart',
      'lib/components/home/portfolio/PortfolioHoldingsPage.dart',
      'lib/components/home/portfolio/PendingOrdersPage.dart',
      'lib/components/home/portfolio/ModelPortfolioListPage.dart',
      'lib/components/home/portfolio/ModelPortfolioDetailPage.dart',
    ];
    for (final path in entryFiles) {
      final source = File(path).readAsStringSync();
      expect(
        source.contains('CurrentHoldingsPreviewPage('),
        isFalse,
        reason: '$path must launch through CanonicalRebalanceFlow',
      );
    }

    final notification = File(
      'lib/components/home/portfolio/RebalanceNotificationScreen.dart',
    ).readAsStringSync();
    expect(
      notification.contains('CanonicalRebalanceFlow.openFromIdentity('),
      isTrue,
    );
    expect(notification.contains('ExecutionStatusPage('), isFalse);
    expect(notification.contains('executeDummyBrokerOrders('), isFalse);
  });
}
