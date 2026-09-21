/// FUNDING_PENDING Repair legs (Phase 2, ccxt `fade4998`, 2026-09-20).
///
/// A BUY quantity the last frozen plan could not fund even after every sale
/// settles is carried by the backend as an exact Repair leg
/// (`isFundingPending`, `fundingRequired`, `frozenPrice`) instead of being
/// sent back to a whole-basket recalculation. These helpers summarise those
/// legs and build the `fund_pending` capital instruction the customer can
/// record: a top-up whose deployment the backend restricts to the recorded
/// gaps — buy-only, never a full reallocation. Same durable row shape as
/// Modify Investment so capital-authorization accounting is unchanged.
///
/// Port of Alphab2bapp `src/utils/fundPendingGap.js` (`604e4c8` / `eceb43c`).
library;

double _asDouble(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0;
}

class FundingPendingSummary {
  final int count;
  final double total;
  const FundingPendingSummary({required this.count, required this.total});

  static const FundingPendingSummary none =
      FundingPendingSummary(count: 0, total: 0);
}

/// Sum the funding gap across FUNDING_PENDING BUY legs. Each row is a
/// normalised repair trade (`transactionType`, `quantity`, `isFundingPending`,
/// `fundingRequired`, `frozenPrice`). `fundingRequired` wins when the backend
/// sent it; otherwise `quantity × (live price ?? frozenPrice)`.
FundingPendingSummary summarizeFundingPendingLegs(
  Iterable<Map<String, dynamic>> rows, {
  double Function(String symbol)? getPrice,
}) {
  var count = 0;
  var total = 0.0;
  for (final row in rows) {
    if (row['isFundingPending'] != true) continue;
    final side = (row['transactionType'] ?? row['orderType'] ?? '')
        .toString()
        .toUpperCase();
    if (side != 'BUY') continue;
    count++;
    final known = _asDouble(row['fundingRequired']);
    if (known > 0) {
      total += known;
      continue;
    }
    final symbol = (row['symbol'] ?? row['advSymbol'] ?? '').toString();
    var px = getPrice == null ? 0.0 : getPrice(symbol);
    if (px <= 0) px = _asDouble(row['frozenPrice']);
    final qty = _asDouble(row['quantity'] ?? row['advQTY']);
    if (px > 0 && qty > 0) total += qty * px;
  }
  return FundingPendingSummary(
    count: count,
    total: (total * 100).roundToDouble() / 100,
  );
}

/// Build the `subscription_amount_raw` row for a `fund_pending` instruction.
/// [preview] is the `/rebalance/investment-preview` response (must be
/// `status: 0` with a numeric `baseInvestmentAmount`). Throws a [StateError]
/// with a customer-readable message otherwise — never writes a guess.
Map<String, dynamic> fundPendingEntry({
  required Map<String, dynamic>? preview,
  required double gapAmount,
  required String dateTime,
}) {
  final gap = gapAmount.isFinite ? gapAmount.ceil() : 0;
  if (gap <= 0) throw StateError('No funding gap to record.');
  final status = preview?['status'];
  final priorBaseRaw = preview?['baseInvestmentAmount'];
  final priorBase = priorBaseRaw is num
      ? priorBaseRaw.toDouble()
      : double.tryParse(priorBaseRaw?.toString() ?? '');
  if (status != 0 || priorBase == null || !priorBase.isFinite) {
    throw StateError(
      'Your current investment amount could not be read. Please try again.',
    );
  }
  final base = (priorBase * 100).roundToDouble() / 100;
  final total = ((base + gap) * 100).roundToDouble() / 100;
  return {
    'investmentIntentVersion': 2,
    'inputMode': 'fund_pending',
    'enteredAmount': gap,
    'includePnl': false,
    'pnlQuoteId': null,
    'amount': total,
    'baseInvestmentAmount': base,
    'pnlAdjustment': 0,
    'changeMode': 'fund_pending',
    'changeAmount': gap,
    'dateTime': dateTime,
    'reason': 'complete_allocation_gap',
  };
}
