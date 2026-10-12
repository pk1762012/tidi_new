/// Classification for a BUY held until the protected sells complete.
const awaitingSellClassification = 'AWAITING_SELL_COMPLETION';

class OrderResult {
  final String symbol;
  final String transactionType; // buy, sell
  final int quantity;
  final int? filledQuantity;
  final int? unfilledQuantity;
  final double? price;
  final String? orderId;
  final String? publisherTag;
  final String status; // pending, success, failed, partial
  final String? exchange;
  final String? productType;
  final String? orderType;
  final String? brokerStatus;
  final String? message;
  final String? classification;

  /// Display-only: a confirmed row from an EARLIER batch, shown beside a
  /// retry so the customer sees the whole basket. It was not re-submitted.
  /// Without a label these rows read as freshly generated orders (Tidi QA
  /// #19, 2026-10-07 Dhan retry: PCJEWELLER/ESSARSHPNG/FOODSIN).
  final bool carriedForward;

  OrderResult({
    required this.symbol,
    required this.transactionType,
    required this.quantity,
    this.filledQuantity,
    this.unfilledQuantity,
    this.price,
    this.orderId,
    this.publisherTag,
    this.status = 'pending',
    this.exchange,
    this.productType,
    this.orderType,
    this.brokerStatus,
    this.message,
    this.classification,
    this.carriedForward = false,
  });

  factory OrderResult.fromJson(Map<String, dynamic> json) {
    final quantity = _safeInt(
      json['quantity'] ??
          json['requestedQuantity'] ??
          json['qty'] ??
          json['filledQuantity'] ??
          json['filled_quantity'] ??
          json['tradedQty'],
    );
    final filledRaw = _firstPresent(json, const [
      'filledShares',
      'filledQuantity',
      'filled_quantity',
      'tradedQty',
      'traded_quantity',
    ]);
    final unfilledRaw = _firstPresent(json, const [
      'unfilledShares',
      'unfilledQuantity',
      'unfilled_quantity',
      'pendingQuantity',
    ]);
    final filled = filledRaw == null ? null : _safeInt(filledRaw);
    final unfilled = unfilledRaw == null ? null : _safeInt(unfilledRaw);
    final status = _parseStatusWithRebalance(
      json['orderStatus'] ??
          json['order_status'] ??
          json['trade_place_status'] ??
          json['status'],
      json['rebalance_status'],
      quantity: quantity,
      filledQuantity: filled,
      unfilledQuantity: unfilled,
    );
    return OrderResult(
      symbol:
          json['tradingSymbol'] ??
          json['trading_symbol'] ??
          json['symbol'] ??
          '',
      transactionType:
          json['transactionType'] ??
          json['transaction_type'] ??
          json['type'] ??
          'buy',
      quantity: quantity,
      filledQuantity: filled,
      unfilledQuantity: unfilled,
      // Working LIMIT orders normally have averagePrice=0 until a fill, but
      // already carry the broker's executable limit in `price`. Select the
      // first positive value so the UI does not hide that broker truth.
      price: _firstPositiveDouble(json, const [
        'averageEntryPrice',
        'averagePrice',
        'average_price',
        'avgPrice',
        'avg_price',
        'executedPrice',
        'tradedPrice',
        'price',
        'limitPrice',
      ]),
      orderId:
          (json['orderId'] ??
                  json['order_id'] ??
                  json['uniqueOrderId'] ??
                  json['brokerOrderId'] ??
                  '')
              .toString(),
      publisherTag:
          (json['publisherTag'] ??
                  json['tag'] ??
                  json['orderTag'] ??
                  json['order_tag'])
              ?.toString(),
      // Check all possible status field names returned by different brokers.
      // Also check rebalance_status — prod MPStatusModal.js treats
      // rebalance_status "failed"/"failure" as failed (lines 38-39).
      status: status,
      exchange: json['exchange'],
      productType: json['productType'] ?? json['product_type'],
      orderType: json['orderType'] ?? json['order_type'],
      brokerStatus: _firstPresent(json, const [
        'orderStatus',
        'order_status',
        'trade_place_status',
      ])?.toString(),
      // Prioritize orderStatusMessage (contains broker rejection reasons like
      // "insufficient funds") over message (often a generic fetch status).
      message:
          json['orderStatusMessage'] ??
          json['rejectionReason'] ??
          json['status_message'] ??
          json['message_aq'] ??
          json['message'],
      classification: (json['classification'] ?? json['errorClassification'])
          ?.toString(),
      carriedForward: json['carriedForward'] == true,
    );
  }

  OrderResult asCarriedForward() => OrderResult(
    symbol: symbol,
    transactionType: transactionType,
    quantity: quantity,
    filledQuantity: filledQuantity,
    unfilledQuantity: unfilledQuantity,
    price: price,
    orderId: orderId,
    publisherTag: publisherTag,
    status: status,
    exchange: exchange,
    productType: productType,
    orderType: orderType,
    brokerStatus: brokerStatus,
    message: message,
    classification: classification,
    carriedForward: true,
  );

  static double? _safeDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static double? _firstPositiveDouble(
    Map<String, dynamic> json,
    List<String> keys,
  ) {
    double? zero;
    for (final key in keys) {
      final parsed = _safeDouble(json[key]);
      if (parsed == null) continue;
      if (parsed > 0) return parsed;
      zero ??= parsed;
    }
    return zero;
  }

  static int _safeInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static dynamic _firstPresent(Map<String, dynamic> json, List<String> keys) {
    for (final key in keys) {
      if (json.containsKey(key) &&
          json[key] != null &&
          json[key].toString().trim().isNotEmpty) {
        return json[key];
      }
    }
    return null;
  }

  /// Combines orderStatus and rebalance_status to determine final status.
  /// Matches prod MPStatusModal.js isStockFailed() which checks both fields.
  static String _parseStatusWithRebalance(
    dynamic orderStatus,
    dynamic rebalanceStatus, {
    required int quantity,
    int? filledQuantity,
    int? unfilledQuantity,
  }) {
    final parsed = _parseStatus(orderStatus);
    if (parsed == 'success') {
      // A broker status word must not override its own quantity evidence.
      // ICICI has returned COMPLETE with 0 filled and all shares pending.
      if (filledQuantity != null &&
          filledQuantity <= 0 &&
          (unfilledQuantity ?? 0) > 0) {
        return 'pending';
      }
      if (filledQuantity != null &&
          filledQuantity > 0 &&
          (filledQuantity < quantity || (unfilledQuantity ?? 0) > 0)) {
        return 'partial';
      }
    }
    if (parsed != 'pending') return parsed;
    if ((filledQuantity ?? 0) > 0 &&
        ((quantity > 0 && filledQuantity! < quantity) ||
            (unfilledQuantity ?? 0) > 0)) {
      return 'partial';
    }
    // If orderStatus is ambiguous/pending but rebalance_status signals failure,
    // treat as failed (matching prod MPStatusModal.js lines 38-39).
    if (rebalanceStatus != null) {
      final rs = rebalanceStatus.toString().toLowerCase().trim();
      if (rs == 'failed' || rs == 'failure') return 'failed';
    }
    return parsed;
  }

  static String _parseStatus(dynamic status) {
    if (status == null) return 'pending';
    final s = status.toString().toLowerCase().trim();

    // Partial must be checked before the broad `contains('filled')` success
    // test; otherwise "partially filled" is silently promoted to success.
    if (s.contains('partial')) return 'partial';

    // Success statuses (Zerodha: 'complete', Angel One: 'traded', etc.)
    if (s == 'success' ||
        s == 'complete' ||
        s == 'completed' ||
        s == 'traded' ||
        s == 'executed' ||
        s == 'filled' ||
        s.contains('success') ||
        s.contains('complete') ||
        s.contains('executed') ||
        s.contains('traded') ||
        s.contains('filled')) {
      return 'success';
    }

    // Failure statuses
    if (s == 'rejected' ||
        s == 'failed' ||
        s == 'failure' ||
        s == 'not_attempted' ||
        s == 'not_submitted' ||
        s == 'cancelled' ||
        s == 'canceled' ||
        s.contains('reject') ||
        s.contains('fail') ||
        s.contains('cancel')) {
      return 'failed';
    }

    // 'open', 'trigger pending', 'pending', 'transit', 'placed', unknown → pending
    return 'pending';
  }

  Map<String, dynamic> toApiJson() => {
    'symbol': symbol,
    'tradingSymbol': symbol,
    'transactionType': transactionType,
    'quantity': quantity,
    'filledQuantity': effectiveFilledQuantity,
    'filledShares': effectiveFilledQuantity,
    'unfilledShares': remainingQuantity,
    'averagePrice': price ?? 0,
    'exchange': exchange ?? 'NSE',
    'orderType': orderType ?? 'MARKET',
    'productType': productType ?? 'DELIVERY',
    'orderId': orderId ?? '',
    'orderStatus': status == 'success'
        ? 'complete'
        : (status == 'failed' ? 'rejected' : status),
    'rebalance_status': status == 'success'
        ? 'success'
        : (status == 'partial'
              ? 'partial'
              : (status == 'pending' ? 'pending' : 'failed')),
    'orderStatusMessage': message ?? '',
    if (classification != null) 'classification': classification,
    if (carriedForward) 'carriedForward': true,
  };

  bool get isSuccess => status == 'success';
  bool get isFailed => status == 'failed';
  bool get isPartial => status == 'partial';

  bool get isSellAuthorizationFailure =>
      classification == 'SELL_AUTH_REVOKED' ||
      classification == 'SELL_AUTH_REQUIRED';

  /// A dependent leg that was deliberately never sent to the broker. Shown
  /// grey with a pause icon, never as a red failure.
  bool get isNotAttempted =>
      classification == 'DEPENDENT_LEG_NOT_ATTEMPTED' || isAwaitingSell;

  /// A BUY held by the Publisher's sell-first gate while a sell is still
  /// working at the broker (2026-10-12: a slow ESSARSHPNG LIMIT sell made
  /// both held buys read "FAILED"). It is waiting, not failed.
  bool get isAwaitingSell => classification == awaitingSellClassification;

  /// Actual executed quantity. Legacy full-success rows did not carry a
  /// separate fill field, so only those safely fall back to requested qty.
  int get effectiveFilledQuantity =>
      filledQuantity ?? (isSuccess ? quantity : 0);

  int get remainingQuantity {
    if (unfilledQuantity != null) return unfilledQuantity!;
    final remaining = quantity - effectiveFilledQuantity;
    return remaining < 0 ? 0 : remaining;
  }
}

const portalSellAuthorizationBrokers = <String>{
  'upstox',
  'icici',
  'icici direct',
  'kotak',
  'kotak securities',
  'hdfc',
  'hdfc securities',
  'iifl',
  'iifl securities',
  'motilal oswal',
  'groww',
  'axis',
  'axis securities',
  'aliceblue',
  'alice blue',
};

/// Compatibility fallback for an older execution backend that returned only
/// generic FAILURE rows for portal-authorized brokers. Exact backend
/// classifications remain authoritative. The fallback is intentionally
/// limited to an all-zero-fill SELL phase and refuses to override any stronger
/// classification (token, funds, rate limit, restricted scrip, ambiguity).
bool shouldRecoverPortalSellAuthorization({
  required String brokerName,
  required int expectedSellCount,
  required List<OrderResult> results,
}) {
  if (!portalSellAuthorizationBrokers.contains(
        brokerName.trim().toLowerCase(),
      ) ||
      expectedSellCount <= 0) {
    return false;
  }
  final sells = results
      .where((row) => row.transactionType.trim().toUpperCase() == 'SELL')
      .toList();
  if (sells.length < expectedSellCount) return false;
  const allowed = <String?>{
    null,
    '',
    'SELL_AUTH_REQUIRED',
    'SELL_AUTH_REVOKED',
  };
  return sells.every(
    (row) =>
        row.isFailed &&
        row.effectiveFilledQuantity == 0 &&
        allowed.contains(row.classification) &&
        !_isStaticIpRejection(row) &&
        _reasonPermitsSellAuthorizationFallback(row),
  );
}

/// The fallback exists because some portal brokers return only a bare
/// FAILURE. When the broker DID say why — "Orders not allowed between 15:15
/// and 15:20", "IOC Order … allowed in Normal Session only", insufficient
/// funds, a circuit band — that reason is positive evidence the refusal was
/// not about sell authorization, and sending the customer to the EDIS screen
/// (2026-10-08 Tidi ICICI report, after the mandate had already been added)
/// hides the real cause. Only a generic/empty message, or one that itself
/// names the authorization rail, may fall back to EDIS recovery.
bool _reasonPermitsSellAuthorizationFallback(OrderResult row) {
  final message = (row.message ?? '').trim().toLowerCase();
  if (message.isEmpty || _genericFailureMessages.contains(message)) {
    return true;
  }
  return _sellAuthorizationWords.any(message.contains);
}

const _genericFailureMessages = <String>{
  'failure',
  'failed',
  'rejected',
  'error',
  'order rejected',
  'order failed',
  'order failure',
};

const _sellAuthorizationWords = <String>[
  'mandate',
  'edis',
  'e-dis',
  'tpin',
  'ddpi',
  'poa',
  'sell auth',
];

/// A portal broker may return a generic failed row even when the actionable
/// cause is its developer-app IP allowlist. That can never be repaired by
/// EDIS/TPIN, so do not let the legacy all-zero-fill fallback relabel it as
/// sell authorization.
bool _isStaticIpRejection(OrderResult row) {
  final text =
      '${row.classification ?? ''} ${row.message ?? ''} '
              '${row.brokerStatus ?? ''}'
          .toLowerCase();
  return text.contains('udapi1154') ||
      text.contains('static ip') ||
      text.contains('ip restriction') ||
      text.contains('ip whitelist') ||
      text.contains('whitelisted ip') ||
      text.contains('request origin ip');
}

/// Merge a quantity-safe retry into the original visible row. The retry is
/// submitted only for the previous unfilled quantity, but the order-details
/// screen must continue to show the customer's full requested quantity and
/// cumulative fills across both attempts.
OrderResult mergeRetryOrderResult(OrderResult previous, OrderResult retry) {
  final previousFilled = previous.effectiveFilledQuantity;
  final retryFilled = retry.effectiveFilledQuantity;
  final totalFilled = (previousFilled + retryFilled)
      .clamp(0, previous.quantity)
      .toInt();
  final remaining = previous.quantity - totalFilled;
  final status = remaining == 0
      ? 'success'
      : totalFilled > 0
      ? 'partial'
      : retry.status;

  double? mergedPrice;
  if (totalFilled > 0) {
    final previousValue = (previous.price ?? 0) * previousFilled;
    final retryValue = (retry.price ?? 0) * retryFilled;
    final pricedQuantity =
        (previous.price == null ? 0 : previousFilled) +
        (retry.price == null ? 0 : retryFilled);
    mergedPrice = pricedQuantity > 0
        ? (previousValue + retryValue) / pricedQuantity
        : retry.price ?? previous.price;
  }

  return OrderResult(
    symbol: previous.symbol,
    transactionType: previous.transactionType,
    quantity: previous.quantity,
    filledQuantity: totalFilled,
    unfilledQuantity: remaining,
    price: mergedPrice ?? retry.price ?? previous.price,
    orderId: retry.orderId ?? previous.orderId,
    publisherTag: retry.publisherTag ?? previous.publisherTag,
    status: status,
    exchange: retry.exchange ?? previous.exchange,
    productType: retry.productType ?? previous.productType,
    orderType: retry.orderType ?? previous.orderType,
    brokerStatus: retry.brokerStatus ?? previous.brokerStatus,
    message: retry.message ?? previous.message,
    classification: retry.classification,
  );
}

/// Build one cumulative customer-facing result across protected recovery
/// batches. A broker-verified Repair contains only legs that still need work,
/// so already completed legs from the earlier batch would otherwise disappear
/// from the final screen. Current-batch rows always win for the same symbol and
/// side; only previously successful, non-retried rows are carried forward.
List<OrderResult> mergeRecoveryDisplayResults(
  List<OrderResult> previous,
  List<OrderResult> current,
) {
  String key(OrderResult row) {
    final symbol = row.symbol
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[-.]EQ$'), '')
        .replaceAll(RegExp(r'\.(NS|BSE)$'), '');
    return '$symbol:${row.transactionType.trim().toUpperCase()}';
  }

  final currentKeys = current.map(key).toSet();
  return [
    for (final row in previous)
      if (row.isSuccess && !currentKeys.contains(key(row)))
        row.carriedForward ? row : row.asCarriedForward(),
    ...current,
  ];
}

/// A portfolio snapshot can omit an unobserved Publisher leg. Preserve every
/// original leg and update only exact tagged matches from the broker-backed
/// snapshot; never infer identity from symbol or shrink the protected basket.
List<OrderResult> mergePublisherOrderResults(
  List<OrderResult> current,
  List<OrderResult> polled,
) {
  final byTag = <String, OrderResult>{
    for (final row in polled)
      if (row.publisherTag != null && row.publisherTag!.isNotEmpty)
        row.publisherTag!: row,
  };
  return [
    for (final row in current)
      if (row.publisherTag != null &&
          byTag.containsKey(row.publisherTag) &&
          !_heldLegWithoutBrokerEvidence(row, byTag[row.publisherTag]!))
        byTag[row.publisherTag]!
      else
        row,
  ];
}

/// A held (never-sent) leg keeps its "waiting" presentation until the broker
/// shows evidence of an order for it. A later snapshot that merely repeats
/// "not submitted" must not repaint it as a red failure.
bool _heldLegWithoutBrokerEvidence(OrderResult current, OrderResult polled) =>
    current.isNotAttempted &&
    polled.isFailed &&
    (polled.orderId ?? '').isEmpty &&
    polled.effectiveFilledQuantity == 0;

/// Merge a portfolio poll into the batch currently shown on the execution
/// screen without replacing it with a cumulative holdings snapshot.
///
/// `user-portfolio/latest` is a holdings read model. It may reuse an older
/// order id and put the current holding in `quantity` (for example 12 shares)
/// while the batch that just ran requested only 2. Only an exact broker order
/// id or Publisher tag is therefore safe evidence for updating a visible row;
/// unmatched historical holdings stay out of this execution detail screen.
List<OrderResult> mergeExecutionPollResults(
  List<OrderResult> current,
  List<OrderResult> polled,
) {
  final byOrderId = <String, OrderResult>{
    for (final row in polled)
      if (row.orderId != null && row.orderId!.isNotEmpty) row.orderId!: row,
  };
  final byPublisherTag = <String, OrderResult>{
    for (final row in polled)
      if (row.publisherTag != null && row.publisherTag!.isNotEmpty)
        row.publisherTag!: row,
  };

  return [
    for (final previous in current)
      _exactPolledResult(previous, byOrderId, byPublisherTag) ?? previous,
  ];
}

OrderResult? _exactPolledResult(
  OrderResult previous,
  Map<String, OrderResult> byOrderId,
  Map<String, OrderResult> byPublisherTag,
) {
  final polled = previous.orderId?.isNotEmpty == true
      ? byOrderId[previous.orderId]
      : previous.publisherTag?.isNotEmpty == true
      ? byPublisherTag[previous.publisherTag]
      : null;
  if (polled == null) return null;

  // Retain the batch's requested quantity even when the holdings projection
  // carries a cumulative position quantity for the same broker row.
  return OrderResult(
    symbol: previous.symbol,
    transactionType: previous.transactionType,
    quantity: previous.quantity,
    filledQuantity: polled.filledQuantity,
    unfilledQuantity: polled.unfilledQuantity,
    price: polled.price ?? previous.price,
    orderId: polled.orderId ?? previous.orderId,
    publisherTag: polled.publisherTag ?? previous.publisherTag,
    status: polled.status,
    exchange: polled.exchange ?? previous.exchange,
    productType: polled.productType ?? previous.productType,
    orderType: polled.orderType ?? previous.orderType,
    brokerStatus: polled.brokerStatus ?? previous.brokerStatus,
    message: polled.message ?? previous.message,
    classification: polled.classification ?? previous.classification,
  );
}

/// Refresh only the Publisher legs whose exact tags are present in Zerodha's
/// current order book. A missing tag is not a failed order and an old OPEN
/// snapshot must never roll a terminal result back to pending.
List<OrderResult> mergePublisherBrokerStatuses(
  List<OrderResult> current,
  List<Map<String, dynamic>> brokerOrders,
) {
  final byTag = <String, Map<String, dynamic>>{};
  for (final order in brokerOrders) {
    final tag =
        (order['tag'] ??
                order['publisherTag'] ??
                order['orderTag'] ??
                order['order_tag'])
            ?.toString();
    if (tag != null && tag.isNotEmpty) byTag[tag] = order;
  }

  return [
    for (final previous in current)
      if (previous.isSuccess ||
          previous.isFailed ||
          previous.publisherTag == null ||
          !byTag.containsKey(previous.publisherTag))
        previous
      else
        _publisherBrokerResult(previous, byTag[previous.publisherTag]!),
  ];
}

OrderResult _publisherBrokerResult(
  OrderResult previous,
  Map<String, dynamic> brokerOrder,
) {
  final rawStatus =
      (brokerOrder['orderStatus'] ??
              brokerOrder['order_status'] ??
              brokerOrder['status'])
          ?.toString();
  if (rawStatus == null || rawStatus.isEmpty) return previous;

  final filled = OrderResult._safeInt(
    brokerOrder['filledShares'] ??
        brokerOrder['filledQuantity'] ??
        brokerOrder['filled_quantity'],
  );
  final normalizedStatus =
      rawStatus.toUpperCase() == 'OPEN' &&
          previous.quantity > 0 &&
          filled >= previous.quantity
      ? 'COMPLETE'
      : rawStatus.toUpperCase() == 'OPEN' && filled > 0
      ? 'PARTIAL'
      : rawStatus;

  return OrderResult.fromJson({
    'symbol': previous.symbol,
    'transactionType': previous.transactionType,
    'quantity': previous.quantity,
    'publisherTag': previous.publisherTag,
    'orderId':
        brokerOrder['orderId'] ??
        brokerOrder['order_id'] ??
        brokerOrder['brokerOrderId'] ??
        previous.orderId,
    'orderStatus': normalizedStatus,
    'filledQuantity': filled,
    'unfilledQuantity':
        brokerOrder['unfilledShares'] ??
        brokerOrder['unfilledQuantity'] ??
        brokerOrder['unfilled_quantity'],
    'averagePrice':
        brokerOrder['averagePrice'] ??
        brokerOrder['average_price'] ??
        previous.price,
    'exchange': brokerOrder['exchange'] ?? previous.exchange,
    'orderType': brokerOrder['orderType'] ?? previous.orderType,
    'productType': brokerOrder['productType'] ?? previous.productType,
    'orderStatusMessage':
        brokerOrder['orderStatusMessage'] ??
        brokerOrder['status_message'] ??
        brokerOrder['message'] ??
        previous.message,
    'classification': brokerOrder['classification'] ?? previous.classification,
  });
}
