/// NSE cash-market clock, client side. The server is authoritative
/// (holidays, special sessions); this only tells the customer before a tap
/// what the server would tell them after it — "The market is closed. No
/// rebalance orders were sent." (QA 2026-09-21, items 4 and 5, both after
/// 15:30 IST).
bool isNseClosedNow({DateTime? nowUtc}) {
  final ist = (nowUtc ?? DateTime.now().toUtc())
      .add(const Duration(hours: 5, minutes: 30));
  if (ist.weekday == DateTime.saturday || ist.weekday == DateTime.sunday) {
    return true;
  }
  final minutes = ist.hour * 60 + ist.minute;
  const open = 9 * 60 + 15;
  const close = 15 * 60 + 30;
  return minutes < open || minutes >= close;
}
