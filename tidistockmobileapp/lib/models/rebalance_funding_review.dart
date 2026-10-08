class RebalanceFundingReview {
  final bool show;
  final bool required;
  final bool canContinueWithAvailableFunds;
  final bool canAttemptWithInsufficientFunds;
  final double? desiredAmount;
  final double? fundedAmount;
  final double? shortfall;
  final String? selectedChoice;

  /// Spendable broker cash. `fundedAmount` is the calculation budget —
  /// shares already held in this model PLUS cash — so showing it alone as
  /// "Available today" read as ₹104 of buying power when the broker held
  /// ₹0.90 (2026-10-08 Tidi Fyers report).
  final double? availableCash;

  /// Market value of this model's verified holdings.
  final double? investedValue;

  const RebalanceFundingReview({
    required this.show,
    required this.required,
    required this.canContinueWithAvailableFunds,
    required this.canAttemptWithInsufficientFunds,
    required this.desiredAmount,
    required this.fundedAmount,
    required this.shortfall,
    required this.selectedChoice,
    this.availableCash,
    this.investedValue,
  });

  static double? _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  /// Mirrors AlphaB2B's `getFundingReview` contract projection.
  ///
  /// A selected calculation-only choice clears the funding decision only when
  /// the server returns a non-blocking EXECUTE action. The target and gap stay
  /// visible; no client-side choice can override another server refusal.
  factory RebalanceFundingReview.fromResponse(Map<String, dynamic> response) {
    final rawContract = response['rebalanceContract'];
    if (rawContract is! Map) {
      return const RebalanceFundingReview(
        show: false,
        required: false,
        canContinueWithAvailableFunds: false,
        canAttemptWithInsufficientFunds: false,
        desiredAmount: null,
        fundedAmount: null,
        shortfall: null,
        selectedChoice: null,
      );
    }
    final contract = Map<String, dynamic>.from(rawContract);
    final rawConsent = contract['fundingConsent'];
    final consent = rawConsent is Map
        ? Map<String, dynamic>.from(rawConsent)
        : const <String, dynamic>{};
    final rawContinuation = contract['fundingContinuation'];
    final continuation = rawContinuation is Map
        ? Map<String, dynamic>.from(rawContinuation)
        : const <String, dynamic>{};
    final rawFunding = contract['funding'];
    final fundingState = rawFunding is Map
        ? Map<String, dynamic>.from(rawFunding)
        : const <String, dynamic>{};
    final rawAction = contract['customerAction'];
    final action = rawAction is Map
        ? Map<String, dynamic>.from(rawAction)
        : const <String, dynamic>{};

    final approved =
        continuation['selected'] == true &&
        action['code']?.toString() == 'EXECUTE' &&
        action['blocking'] != true;
    final desired = _number(
      continuation['targetAmount'] ?? consent['desiredAmount'],
    );
    final funded = _number(
      continuation['calculationBudget'] ??
          response['activeBudget'] ??
          consent['fundedAmount'],
    );
    final shortfall = _number(
      continuation['remainingFundingRequired'] ??
          response['planShortfall'] ??
          consent['shortfall'],
    );
    final options = consent['options'] is List
        ? (consent['options'] as List).map((value) => value.toString()).toSet()
        : const <String>{};
    final choice = continuation['choice']?.toString();

    return RebalanceFundingReview(
      show: consent.isNotEmpty || (shortfall ?? 0) > 0,
      required: consent['required'] == true && !approved,
      canContinueWithAvailableFunds:
          !approved && options.contains('keep_intent') && (funded ?? 0) > 0,
      canAttemptWithInsufficientFunds:
          !approved &&
          options.contains('attempt_broker') &&
          (funded ?? 0) <= 0 &&
          choice != 'attempt_broker',
      desiredAmount: desired,
      fundedAmount: funded,
      shortfall: shortfall,
      selectedChoice: choice,
      availableCash: _number(
        fundingState['availableCash'] ?? response['liveAvailableCash'],
      ),
      investedValue: _number(response['verifiedSecuritiesValue']),
    );
  }
}
