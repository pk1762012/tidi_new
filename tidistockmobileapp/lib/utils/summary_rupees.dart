import 'package:intl/intl.dart';

final NumberFormat _paiseRupees = NumberFormat('#,##,##0.00');

/// Formats a rupee amount for a summary tile so that Invested, Current and
/// P&L never disagree by rounding. All three values use the same paise
/// precision; independently rounding larger Invested/Current totals to whole
/// rupees can still hide a small but real gain or loss.
String summaryRupees(double amount) {
  return _paiseRupees.format(amount.abs());
}
