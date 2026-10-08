import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/rebalance_funding_review.dart';

Map<String, dynamic> response({
  required double funded,
  required List<String> options,
  bool selected = false,
  String? choice,
  String action = 'ADD_FUNDS',
  bool blocking = true,
}) => {
  'activeBudget': funded,
  'rebalanceContract': {
    'schemaVersion': 1,
    'customerAction': {'code': action, 'blocking': blocking},
    'fundingConsent': {
      'required': true,
      'desiredAmount': 8222,
      'fundedAmount': funded,
      'shortfall': 8222 - funded,
      'options': options,
    },
    'fundingContinuation': {
      'selected': selected,
      'choice': choice,
      'targetAmount': 8222,
      'calculationBudget': funded,
      'remainingFundingRequired': 8222 - funded,
      'targetPreserved': true,
    },
  },
};

void main() {
  test(
    'zero funds offers broker attempt without a zero-budget continuation',
    () {
      final review = RebalanceFundingReview.fromResponse(
        response(funded: 0, options: ['add_funds', 'attempt_broker']),
      );

      expect(review.show, isTrue);
      expect(review.required, isTrue);
      expect(review.canAttemptWithInsufficientFunds, isTrue);
      expect(review.canContinueWithAvailableFunds, isFalse);
      expect(review.desiredAmount, 8222);
    },
  );

  test('positive funds offers calculation-only continuation', () {
    final review = RebalanceFundingReview.fromResponse(
      response(funded: 3000, options: ['reduce_to_funding', 'keep_intent']),
    );

    expect(review.canContinueWithAvailableFunds, isTrue);
    expect(review.canAttemptWithInsufficientFunds, isFalse);
  });

  test(
    'server-approved attempt unlocks review while target and gap stay visible',
    () {
      final review = RebalanceFundingReview.fromResponse(
        response(
          funded: 0,
          options: ['add_funds', 'attempt_broker'],
          selected: true,
          choice: 'attempt_broker',
          action: 'EXECUTE',
          blocking: false,
        ),
      );

      expect(review.required, isFalse);
      expect(review.show, isTrue);
      expect(review.canAttemptWithInsufficientFunds, isFalse);
      expect(review.desiredAmount, 8222);
      expect(review.shortfall, 8222);
    },
  );

  test('a selected choice cannot override another server refusal', () {
    final review = RebalanceFundingReview.fromResponse(
      response(
        funded: 0,
        options: ['add_funds', 'attempt_broker'],
        selected: true,
        choice: 'attempt_broker',
        action: 'RECONNECT_BROKER',
        blocking: true,
      ),
    );

    expect(review.required, isTrue);
  });

  test('splits held shares from spendable cash (2026-10-08 Tidi Fyers)', () {
    final base = response(funded: 103.99, options: ['add_funds']);
    base['verifiedSecuritiesValue'] = 103.09;
    base['liveAvailableCash'] = 0.9;
    (base['rebalanceContract'] as Map)['funding'] = {'availableCash': 0.9};
    final review = RebalanceFundingReview.fromResponse(base);
    expect(review.fundedAmount, 103.99);
    expect(review.investedValue, 103.09);
    expect(review.availableCash, 0.9);
  });

  test('legacy response without the split keeps both fields null', () {
    final review = RebalanceFundingReview.fromResponse(
      response(funded: 500, options: ['add_funds']),
    );
    expect(review.investedValue, isNull);
    expect(review.availableCash, isNull);
  });
}
