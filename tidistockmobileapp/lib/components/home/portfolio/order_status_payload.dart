/// Extract the newest execution-ledger rows from user-portfolio/latest.
///
/// The endpoint returns both `advice_executed` (the broker-order ledger) and
/// `user_net_pf_model` (confirmed holdings). A working OPEN order belongs only
/// in the former until it fills, so status screens must prefer the execution
/// ledger. Falling back to holdings keeps compatibility with older responses.
List<dynamic> extractOrderStatusRows(dynamic payload) {
  if (payload is List) return payload;
  if (payload is! Map) return const [];

  final root = payload;
  final data = root['data'] is Map ? root['data'] as Map : root;

  final adviceRows = _rowsFromSnapshot(data['advice_executed']);
  if (adviceRows.isNotEmpty) return adviceRows;

  final direct =
      data['order_results'] ??
      data['orderResults'] ??
      data['orders'] ??
      root['order_results'] ??
      root['orderResults'] ??
      root['orders'];
  if (direct is List && direct.isNotEmpty) return direct;

  final holdingRows = _rowsFromSnapshot(data['user_net_pf_model']);
  if (holdingRows.isNotEmpty) return holdingRows;

  if (!identical(data, root)) {
    return _rowsFromSnapshot(root['user_net_pf_model']);
  }
  return const [];
}

List<dynamic> _rowsFromSnapshot(dynamic snapshot) {
  if (snapshot is List) {
    if (snapshot.isEmpty) return const [];
    final latest = snapshot.last;
    if (latest is List) return latest;
    return _rowsFromSnapshot(latest);
  }
  if (snapshot is! Map) return const [];
  final rows =
      snapshot['order_results'] ??
      snapshot['orderResults'] ??
      snapshot['stocks'] ??
      snapshot['holdings'];
  return rows is List ? rows : const [];
}
