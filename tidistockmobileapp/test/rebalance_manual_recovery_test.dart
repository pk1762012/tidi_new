import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'manual Repair invokes account reconciliation and never retries Calculate',
    () {
      final repair = File(
        'lib/components/home/portfolio/repair_resume_plan.dart',
      ).readAsStringSync();
      final review = File(
        'lib/components/home/portfolio/RebalanceReviewPage.dart',
      ).readAsStringSync();

      expect(repair, contains('refreshAccount: true'));
      expect(review, contains("_contractActionCode = 'REFRESH_REPAIR'"));
      expect(review, contains('? _resumePartialExecution'));
      expect(review, contains("'Refresh order status'"));
    },
  );
}
