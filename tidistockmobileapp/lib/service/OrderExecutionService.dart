import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/order_result.dart';
import 'package:tidistockmobileapp/service/AdvisorConfigService.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/BrokerSessionService.dart';

/// Exception thrown when broker is Zerodha and requires WebView basket flow.
/// ExecutionStatusPage catches this and switches to WebView mode.
/// Supports batching (Kite basket reliably processes ~10 orders per submission).
class ZerodhaBasketRequiredException implements Exception {
  final String apiKey;
  /// Batches of basket items (each batch <= 10 items).
  /// If only 1 batch, it's equivalent to the old flat basketItems.
  final List<List<Map<String, dynamic>>> batches;
  final List<Map<String, dynamic>> stockDetails;
  /// Stock details split into the same batches as basket items,
  /// so each batch's record-orders call only sends its own stocks.
  final List<List<Map<String, dynamic>>> stockDetailsBatches;

  ZerodhaBasketRequiredException({
    required this.apiKey,
    required this.batches,
    required this.stockDetails,
    required this.stockDetailsBatches,
  });

  /// Convenience: flat list of all basket items across batches.
  List<Map<String, dynamic>> get basketItems =>
      batches.expand((b) => b).toList();
}

/// Exception thrown when broker is Fyers and requires WebView basket flow.
/// Matching web's Fyers Publisher SDK (batches of 10).
class FyersBasketRequiredException implements Exception {
  final String clientId;
  /// Batches of basket items (each batch <= 10 items).
  final List<List<Map<String, dynamic>>> batches;
  final List<Map<String, dynamic>> stockDetails;

  FyersBasketRequiredException({
    required this.clientId,
    required this.batches,
    required this.stockDetails,
  });

  List<Map<String, dynamic>> get basketItems =>
      batches.expand((b) => b).toList();
}

/// Thrown when `POST /rebalance/process-trade` returns HTTP 409 with
/// `recompute: true` (rebalance plan freeze — see
/// docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md "Rebalance Plan Freeze").
/// The server-frozen plan the caller held (`plan_id`/`plan_version`) is no
/// longer executable — superseded, expired, drifted vs. live holdings/cash,
/// or already consumed. NO order was placed. The caller MUST NOT resubmit
/// the same plan_id; it must route the user back to a fresh
/// `/rebalance/calculate` (which mints a brand-new plan) instead.
class RecomputeRequiredException implements Exception {
  final String message;
  final String? code;
  RecomputeRequiredException(this.message, {this.code});
  @override
  String toString() => message;
}

class OrderExecutionService {
  OrderExecutionService._();
  static final OrderExecutionService instance = OrderExecutionService._();

  String _lastUsedBrokerName = '';
  String get lastUsedBrokerName => _lastUsedBrokerName;

  /// Canonical broker name map — ensures consistent naming across the app.
  /// Matches RGX connectBroker.js broker identifiers.
  static const Map<String, String> _brokerAliases = {
    'zerodha': 'Zerodha',
    'angel one': 'Angel One',
    'angelone': 'Angel One',
    'groww': 'Groww',
    'upstox': 'Upstox',
    'icicidirect': 'ICICI Direct',
    'icici direct': 'ICICI Direct',
    'icici': 'ICICI Direct',
    'hdfc': 'Hdfc Securities',
    'hdfc securities': 'Hdfc Securities',
    'fyers': 'Fyers',
    'motilal': 'Motilal Oswal',
    'motilal oswal': 'Motilal Oswal',
    'dhan': 'Dhan',
    'aliceblue': 'AliceBlue',
    'alice blue': 'AliceBlue',
    'kotak': 'Kotak',
    'axis': 'Axis Securities',
    'axis securities': 'Axis Securities',
    'axis direct': 'Axis Securities',
    'dummybroker': 'DummyBroker',
  };

  /// Normalize broker name to canonical form for consistent API calls.
  static String normalizeBrokerName(String name) {
    final lower = name.toLowerCase().trim();
    return _brokerAliases[lower] ?? name;
  }

  /// Select the best broker for execution.
  /// Priority: primary + effectively connected > effectively connected > connected.
  BrokerConnection? _selectBroker(List<BrokerConnection> connections) {
    for (final c in connections) {
      if (c.isPrimary && c.isEffectivelyConnected) return c;
    }
    for (final c in connections) {
      if (c.isEffectivelyConnected) return c;
    }
    for (final c in connections) {
      if (c.isConnected) return c;
    }
    return null;
  }

  /// Pre-flight broker session validation (matching RGX validateBrokerSession).
  /// Checks if the broker token is still valid and session is fresh.
  Future<void> _validateBrokerSession(BrokerConnection broker) async {
    // Check token expiry
    if (broker.isTokenExpired) {
      throw Exception('session expired for ${broker.broker}. Please reconnect.');
    }

    // Check if session was established today (IST) — brokers like Angel One,
    // AliceBlue, Dhan require daily re-authentication
    final brokerLower = broker.broker.toLowerCase();
    final needsDailyAuth = ['angel one', 'angelone', 'aliceblue', 'alice blue', 'dhan']
        .contains(brokerLower);

    if (needsDailyAuth) {
      final isFresh = await BrokerSessionService.instance.isSessionFresh(broker.broker);
      if (!isFresh) {
        debugPrint('[OrderExecution] Session for ${broker.broker} is stale (not today)');
        // Don't block execution — the CCXT server will validate the actual token
        // Just log a warning for debugging
      }
    }

    // Validate that essential credentials exist
    final hasToken = (broker.jwtToken != null && broker.jwtToken!.isNotEmpty) ||
        (broker.apiKey != null && broker.apiKey!.isNotEmpty);
    if (!hasToken) {
      throw Exception('No credentials found for ${broker.broker}. Please reconnect.');
    }
  }

  /// Execute a list of orders through the connected broker via CCXT
  /// rebalance/process-trade endpoint (matching the RGX web app flow).
  ///
  /// For Zerodha: throws [ZerodhaBasketRequiredException] — caller must
  /// handle the WebView basket flow.
  ///
  /// For other brokers: calls CCXT rebalance/process-trade and returns results.
  ///
  /// Post-execution pipeline (matching RGX):
  ///   1. model-portfolio-db-update
  ///   2. rebalance/update/subscriber-execution
  ///   3. rebalance/record-publisher-results (Fyers only)
  ///   4. rebalance/add-user/status-check-queue
  Future<List<OrderResult>> executeOrders({
    required List<Map<String, dynamic>> orders,
    required String email,
    required String modelName,
    required String modelId,
    required String advisor,
    required void Function(int completed, int total, OrderResult latest) onOrderUpdate,
    List<Map<String, dynamic>>? caPendingInfo,
    // Rebalance plan freeze (see RecomputeRequiredException doc comment
    // above). [frozenUniqueId] is the `uniqueId` the server returned from
    // `/rebalance/calculate` and the one the frozen plan (if any) is keyed
    // to — it MUST be reused verbatim on process-trade when a plan_id is
    // attached, or ccxt's ownership guard rejects the call as PLAN_MISMATCH
    // (the plan's stored unique_id would not match a locally-generated one).
    // When [planId] is null (flag off, or no plan minted), none of this is
    // used and a fresh uniqueId is generated exactly as before.
    String? frozenUniqueId,
    String? planId,
    Object? planVersion,
  }) async {
    // 1. Get user's connected broker info
    AqApiService.instance.invalidateUserCache(); // ensure fresh credentials
    final brokerResp = await AqApiService.instance.getConnectedBrokers(email);
    if (brokerResp.statusCode != 200) {
      throw Exception('Failed to fetch broker credentials');
    }

    dynamic brokerData;
    try {
      brokerData = jsonDecode(brokerResp.body);
    } catch (e) {
      debugPrint('[OrderExecution] Failed to parse broker response: $e');
      throw Exception('Invalid broker response from server');
    }
    if (brokerData is! Map<String, dynamic>) {
      throw Exception('Unexpected broker response format');
    }

    // 2. Parse connections and select PRIMARY broker
    final connections = BrokerConnection.parseApiResponse(brokerData);
    if (connections.isEmpty) {
      throw Exception('No connected broker found');
    }

    final selected = _selectBroker(connections);
    if (selected == null) {
      throw Exception('No connected broker found. Please reconnect your broker.');
    }

    debugPrint('[OrderExecution] Selected broker: ${selected.broker} (primary=${selected.isPrimary})');

    // Fetch full user details to get credentials (matching RGX flow).
    // The GET /api/user/brokers endpoint intentionally strips credentials,
    // so we use GET /api/user/getUser/:email (like prod web app) to obtain
    // jwtToken, apiKey, secretKey, etc.
    final userDetails = await AqApiService.instance.getUserDetails(email);
    BrokerConnection credBroker = selected;
    if (userDetails != null) {
      final connectedBrokers = userDetails['connected_brokers'] as List<dynamic>? ?? [];
      final match = connectedBrokers.cast<Map<String, dynamic>>().where(
        (b) => (b['broker'] as String? ?? '').toLowerCase() == selected.broker.toLowerCase(),
      );
      if (match.isNotEmpty) {
        credBroker = BrokerConnection.fromJson(match.first);
      } else {
        // Fallback: use legacy top-level credentials from user document
        credBroker = BrokerConnection(
          broker: selected.broker,
          clientCode: userDetails['clientCode'] as String? ?? selected.clientCode,
          apiKey: userDetails['apiKey'] as String? ?? selected.apiKey,
          secretKey: userDetails['secretKey'] as String? ?? selected.secretKey,
          jwtToken: userDetails['jwtToken'] as String? ?? selected.jwtToken,
          viewToken: userDetails['viewToken'] as String? ?? selected.viewToken,
          sid: userDetails['sid'] as String? ?? selected.sid,
          serverId: userDetails['serverId'] as String? ?? selected.serverId,
          status: selected.status,
          tokenExpire: selected.tokenExpire,
          isPrimary: selected.isPrimary,
        );
      }
    }

    // Pre-flight session validation (matching RGX validateBrokerSession)
    await _validateBrokerSession(credBroker);

    // Normalize broker name for consistent API calls
    final brokerName = normalizeBrokerName(credBroker.broker);
    _lastUsedBrokerName = brokerName;
    final apiKey = credBroker.apiKey ?? '';
    final jwtToken = credBroker.jwtToken ?? '';

    // Generate unique_id matching RGX pattern — UNLESS a frozen plan is
    // being attached, in which case the plan is keyed to the uniqueId the
    // server minted it against (frozenUniqueId) and we MUST reuse that one
    // verbatim (see doc comment on the [frozenUniqueId] parameter above).
    final attachFrozenPlan = planId != null &&
        AdvisorConfigService.instance.rebalanceFreezePlan &&
        frozenUniqueId != null &&
        frozenUniqueId.isNotEmpty;
    final uniqueId = attachFrozenPlan
        ? frozenUniqueId
        : '${modelId}_${DateTime.now().millisecondsSinceEpoch}_$email';

    // 3. Build trade list in CCXT format (matching RGX RebalanceModal.js)
    final trades = orders.map((o) => <String, dynamic>{
      'user_email': email,
      'tradingSymbol': o['symbol'] ?? o['tradingSymbol'] ?? '',
      'transactionType': (o['transactionType'] ?? 'BUY').toString().toUpperCase(),
      'exchange': o['exchange'] ?? 'NSE',
      'segment': 'EQUITY',
      'productType': 'DELIVERY',
      'orderType': o['orderType'] ?? 'MARKET',
      'price': o['price'] ?? 0,
      'quantity': o['quantity'] ?? 0,
      'token': o['token'] ?? '',
      'priority': 0,
      'user_broker': brokerName,
    }).toList();

    // 3. Zerodha uses WebView basket — throw exception for caller to handle
    // Matching web's brokerPublisher.js: symbol conversion + batch of 60.
    if (brokerName.toLowerCase() == 'zerodha') {
      // Symbol conversion: convert generic symbols to Zerodha format
      // (matching web's convertSymbolsToZerodha in brokerPublisher.js)
      final symbols = orders
          .map((o) => (o['symbol'] ?? o['tradingSymbol'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();
      final symbolMap = await AqApiService.instance.convertSymbolsToZerodha(symbols);

      // Build Kite basket items with converted symbols
      final allBasketItems = orders.map((o) {
        final origSymbol = (o['symbol'] ?? o['tradingSymbol'] ?? '').toString();
        final converted = symbolMap[origSymbol];
        // Use converted symbol if available, fallback to stripping "-EQ" suffix
        final tradingSymbol = converted?['zerodha_symbol']?.toString() ??
            origSymbol.replaceAll(RegExp(r'-EQ$'), '');
        final exchange = converted?['exchange']?.toString() ??
            (o['exchange'] ?? 'NSE').toString();
        return <String, dynamic>{
          'variety': 'regular',
          'tradingsymbol': tradingSymbol,
          'exchange': exchange,
          'transaction_type': (o['transactionType'] ?? 'BUY').toString().toUpperCase(),
          'order_type': 'MARKET',
          'quantity': o['quantity'] ?? 0,
          'product': 'CNC',
          'readonly': false,
          'price': 0,
        };
      }).toList();

      // Batch into groups of 10 — Kite basket form POST only reliably processes
      // ~10 orders per submission (unlike the web Publisher SDK which handles 60).
      const maxBatchSize = 10;
      final batches = <List<Map<String, dynamic>>>[];
      for (var i = 0; i < allBasketItems.length; i += maxBatchSize) {
        batches.add(allBasketItems.sublist(
          i,
          i + maxBatchSize > allBasketItems.length
              ? allBasketItems.length
              : i + maxBatchSize,
        ));
      }

      // Prepare stock details for record-orders call after basket
      final stockDetails = orders.map((o) => <String, dynamic>{
        'user_email': email,
        'trade_given_by': advisor,
        'tradingSymbol': o['symbol'] ?? o['tradingSymbol'] ?? '',
        'transactionType': (o['transactionType'] ?? 'BUY').toString().toUpperCase(),
        'exchange': o['exchange'] ?? 'NSE',
        'segment': 'EQUITY',
        'productType': 'DELIVERY',
        'orderType': 'MARKET',
        'price': o['price'] ?? 0,
        'quantity': o['quantity'] ?? 0,
        'priority': 0,
        'user_broker': 'Zerodha',
      }).toList();

      // Split stockDetails into the same batch grouping as basket items
      final stockDetailsBatches = <List<Map<String, dynamic>>>[];
      for (var i = 0; i < stockDetails.length; i += maxBatchSize) {
        stockDetailsBatches.add(stockDetails.sublist(
          i,
          i + maxBatchSize > stockDetails.length
              ? stockDetails.length
              : i + maxBatchSize,
        ));
      }

      // Update DB before showing basket
      try {
        await AqApiService.instance.updateZerodhaRecoBeforeBasket(
          stockDetails: stockDetails,
          email: email,
          advisor: advisor,
        );
      } catch (e) {
        debugPrint('[OrderExecution] updateZerodhaReco failed (non-fatal): $e');
      }

      final zerodhaApiKey = apiKey.isNotEmpty
          ? apiKey
          : (dotenv.env['ZERODHA_API_KEY'] ?? dotenv.env['REACT_APP_ZERODHA_API_KEY'] ?? '');

      throw ZerodhaBasketRequiredException(
        apiKey: zerodhaApiKey,
        batches: batches,
        stockDetails: stockDetails,
        stockDetailsBatches: stockDetailsBatches,
      );
    }

    // 3b. Fyers uses WebView basket — matching web's Fyers Publisher SDK
    if (brokerName.toLowerCase() == 'fyers') {
      // Build Fyers basket items with "EXCHANGE:SYMBOL-EQ" format
      // (matching web's convertToFyersBasketItem in brokerPublisher.js)
      final allBasketItems = orders.map((o) {
        final symbol = (o['symbol'] ?? o['tradingSymbol'] ?? '').toString();
        final exchange = (o['exchange'] ?? 'NSE').toString();
        final fyersSymbol = '$exchange:$symbol-EQ';
        return <String, dynamic>{
          'symbol': fyersSymbol,
          'quantity': o['quantity'] ?? 0,
          'side': (o['transactionType'] ?? 'BUY').toString().toUpperCase() == 'BUY' ? 1 : -1,
          'type': 2, // MARKET
          'productType': 'CNC',
          'limitPrice': 0,
          'stopPrice': 0,
        };
      }).toList();

      // Batch into groups of 10 (Fyers API limit, matching web)
      const maxBatchSize = 10;
      final batches = <List<Map<String, dynamic>>>[];
      for (var i = 0; i < allBasketItems.length; i += maxBatchSize) {
        batches.add(allBasketItems.sublist(
          i,
          i + maxBatchSize > allBasketItems.length
              ? allBasketItems.length
              : i + maxBatchSize,
        ));
      }

      final stockDetails = orders.map((o) => <String, dynamic>{
        'user_email': email,
        'trade_given_by': advisor,
        'tradingSymbol': o['symbol'] ?? o['tradingSymbol'] ?? '',
        'transactionType': (o['transactionType'] ?? 'BUY').toString().toUpperCase(),
        'exchange': o['exchange'] ?? 'NSE',
        'segment': 'EQUITY',
        'productType': 'DELIVERY',
        'orderType': 'MARKET',
        'price': o['price'] ?? 0,
        'quantity': o['quantity'] ?? 0,
        'priority': 0,
        'user_broker': 'Fyers',
      }).toList();

      final fyersClientId = credBroker.clientCode ?? '';

      throw FyersBasketRequiredException(
        clientId: fyersClientId,
        batches: batches,
        stockDetails: stockDetails,
      );
    }

    // 4. Non-Zerodha: call CCXT rebalance/process-trade
    // Matching prod ProcessTrades.js: send both clientCode and accessToken.
    final clientCode = credBroker.clientCode ?? '';
    final response = await AqApiService.instance.processTrade(
      email: email,
      broker: brokerName,
      modelName: modelName,
      modelId: modelId,
      advisor: advisor,
      uniqueId: uniqueId,
      trades: trades,
      clientCode: clientCode.isNotEmpty ? clientCode : null,
      accessToken: jwtToken.isNotEmpty ? jwtToken : null,
      caPendingInfo: caPendingInfo,
      planId: planId,
      planVersion: planVersion,
    );

    // 5. Parse results
    final results = <OrderResult>[];

    debugPrint('[OrderExecution] process-trade HTTP ${response.statusCode}');
    debugPrint('[OrderExecution] process-trade BODY: ${response.body}');

    // Rebalance plan freeze: HTTP 409 + `recompute: true` means the frozen
    // plan is dead (superseded / expired / drifted / already consumed). NO
    // order was placed by ccxt in this case — do NOT mark orders as failed
    // (that would look like a real broker rejection); throw instead so the
    // caller routes the user back to a fresh /rebalance/calculate rather
    // than resubmitting the same dead plan_id.
    if (response.statusCode == 409) {
      Map<String, dynamic>? body409;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) body409 = Map<String, dynamic>.from(decoded);
      } catch (_) {}
      if (body409?['recompute'] == true) {
        final msg = (body409?['message'] as String?) ??
            'This rebalance is no longer current. Please review the latest '
                'recommendation and try again.';
        debugPrint('[OrderExecution] process-trade 409 recompute required: '
            'code=${body409?['code']} message=$msg');
        throw RecomputeRequiredException(msg, code: body409?['code']?.toString());
      }
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      debugPrint('[OrderExecution] process-trade response keys: ${data is Map ? data.keys.toList() : 'not-map'}');

      // Session expired check (matching prod UpdateRebalanceModal.js)
      if (data is Map && data['sessionExpired'] == true) {
        throw Exception('session expired for $brokerName. Please reconnect your broker.');
      }

      // Extract order results — prod reads response.data.results (line 648 UpdateRebalanceModal.js).
      // Prioritize 'results' key to match prod, then fall back to other keys.
      final innerData = data is Map ? data['data'] : null;

      // Helper: pick the first key whose value is a non-empty List
      List? _pickList(Map<String, dynamic> m, List<String> keys) {
        for (final k in keys) {
          final v = m[k];
          if (v is List && v.isNotEmpty) return v;
        }
        return null;
      }

      final tradeDetails = (data is Map
              ? _pickList(Map<String, dynamic>.from(data),
                  ['results', 'tradeDetails', 'order_results'])
              : null) ??
          (innerData is Map
              ? _pickList(Map<String, dynamic>.from(innerData),
                  ['results', 'tradeDetails', 'order_results'])
              : null) ??
          (innerData is Map && innerData['user_net_pf_model'] is Map
              ? (innerData['user_net_pf_model']['order_results'] as List?)
              : null) ??
          [];

      debugPrint('[OrderExecution] tradeDetails type=${tradeDetails.runtimeType} length=${tradeDetails.length}');

      if (tradeDetails.isNotEmpty) {
        for (int i = 0; i < tradeDetails.length; i++) {
          debugPrint('[OrderExecution] tradeDetails[$i]: ${tradeDetails[i]}');
          final result = OrderResult.fromJson(
            tradeDetails[i] is Map
                ? Map<String, dynamic>.from(tradeDetails[i])
                : <String, dynamic>{},
          );
          debugPrint('[OrderExecution] parsed result[$i]: status=${result.status} message=${result.message}');
          results.add(result);
          onOrderUpdate(i + 1, orders.length, result);
        }
      } else {
        // No detailed results — mark as pending (not success) since we
        // have no trade confirmation from the broker.
        for (int i = 0; i < orders.length; i++) {
          final result = OrderResult(
            symbol: orders[i]['symbol'] ?? orders[i]['tradingSymbol'] ?? '',
            transactionType: orders[i]['transactionType'] ?? 'BUY',
            quantity: orders[i]['quantity'] ?? 0,
            price: (orders[i]['price'] as num?)?.toDouble(),
            status: 'pending',
            message: 'Order submitted — awaiting confirmation',
          );
          results.add(result);
          onOrderUpdate(i + 1, orders.length, result);
        }
      }
    } else {
      // Extract error message from response body if possible
      String errorMsg = 'Order placement failed (HTTP ${response.statusCode})';
      try {
        final errData = jsonDecode(response.body);
        final serverMsg = errData['message'] ?? errData['error'] ?? errData['msg'];
        if (serverMsg != null) errorMsg = serverMsg.toString();
      } catch (_) {}

      debugPrint('[OrderExecution] process-trade failed: ${response.statusCode} ${response.body}');
      for (int i = 0; i < orders.length; i++) {
        final result = OrderResult(
          symbol: orders[i]['symbol'] ?? orders[i]['tradingSymbol'] ?? '',
          transactionType: orders[i]['transactionType'] ?? 'BUY',
          quantity: orders[i]['quantity'] ?? 0,
          status: 'failed',
          message: errorMsg,
        );
        results.add(result);
        onOrderUpdate(i + 1, orders.length, result);
      }
    }

    // ── Post-execution pipeline (matching prod UpdateRebalanceModal.js) ──
    // updateSubscriberExecution and addToStatusCheckQueue are called by
    // ExecutionStatusPage._updateExecutionStatus() — the single call site
    // for both, avoiding double-enqueue.

    return results;
  }

  /// Execute orders via DummyBroker flow — records trades in ccxt-india
  /// without actually placing broker orders. The user manually executes
  /// orders in their own broker app.
  ///
  /// Mirrors the web frontend's DummyBrokerHoldingConfirmation.js pattern:
  ///   1. POST /rebalance/process-trade
  ///   2. PUT  /rebalance/update/subscriber-execution
  ///   3. POST /rebalance/add-user/status-check-queue
  Future<List<OrderResult>> executeDummyBrokerOrders({
    required List<Map<String, dynamic>> orders,
    required String email,
    required String modelName,
    required String modelId,
    required String advisor,
    required void Function(int completed, int total, OrderResult latest) onOrderUpdate,
  }) async {
    _lastUsedBrokerName = 'DummyBroker';

    // Build trades in the CCXT format (matching RGX DummyBrokerHoldingConfirmation.js)
    final trades = orders.map((o) => <String, dynamic>{
      'user_email': email,
      'tradingSymbol': o['symbol'] ?? o['tradingSymbol'] ?? '',
      'transactionType': (o['transactionType'] ?? 'BUY').toString().toUpperCase(),
      'exchange': o['exchange'] ?? 'NSE',
      'segment': 'EQUITY',
      'productType': 'DELIVERY',
      'orderType': o['orderType'] ?? 'MARKET',
      'price': o['price'] ?? 0,
      'quantity': o['quantity'] ?? 0,
      'token': o['token'] ?? '',
      'priority': 0,
      'user_broker': 'DummyBroker',
    }).toList();

    final results = <OrderResult>[];

    // Step 1: Process trades
    final tradeResp = await AqApiService.instance.processDummyBrokerTrade(
      email: email,
      modelName: modelName,
      modelId: modelId,
      advisor: advisor,
      trades: trades,
    );

    if (tradeResp.statusCode == 200) {
      for (int i = 0; i < orders.length; i++) {
        final result = OrderResult(
          symbol: orders[i]['symbol'] ?? orders[i]['tradingSymbol'] ?? '',
          transactionType: orders[i]['transactionType'] ?? 'BUY',
          quantity: orders[i]['quantity'] ?? 0,
          price: (orders[i]['price'] as num?)?.toDouble(),
          status: 'success',
          message: 'Recorded (execute manually in your broker)',
        );
        results.add(result);
        onOrderUpdate(i + 1, orders.length, result);
      }
    } else {
      debugPrint('[OrderExecution] DummyBroker process-trade failed: ${tradeResp.statusCode} ${tradeResp.body}');
      for (int i = 0; i < orders.length; i++) {
        final result = OrderResult(
          symbol: orders[i]['symbol'] ?? orders[i]['tradingSymbol'] ?? '',
          transactionType: orders[i]['transactionType'] ?? 'BUY',
          quantity: orders[i]['quantity'] ?? 0,
          status: 'failed',
          message: 'Trade recording failed (HTTP ${tradeResp.statusCode})',
        );
        results.add(result);
        onOrderUpdate(i + 1, orders.length, result);
      }
      return results;
    }

    // Step 2: Update subscriber execution status with explicit status
    // (matching ExecutionStatusPage._updateExecutionStatus logic)
    final successCount = results.where((r) => r.status == 'success').length;
    final String execStatus;
    if (successCount == results.length) {
      execStatus = 'executed';
    } else if (successCount > 0) {
      execStatus = 'partial';
    } else {
      execStatus = 'toExecute'; // all failed → stay as toExecute
    }
    try {
      final subExecResp = await AqApiService.instance.updateSubscriberExecution(
        email: email,
        modelName: modelName,
        advisor: advisor,
        broker: 'DummyBroker',
        executionStatus: execStatus,
      );
      debugPrint('[OrderExecution] DummyBroker updateSubscriberExecution: HTTP ${subExecResp.statusCode} ${subExecResp.body}');
    } catch (e) {
      debugPrint('[OrderExecution] DummyBroker updateSubscriberExecution failed: $e');
    }

    // Step 3: Add to status check queue
    try {
      await AqApiService.instance.addToStatusCheckQueue(
        email: email,
        modelName: modelName,
        advisor: advisor,
        broker: 'DummyBroker',
      );
    } catch (e) {
      debugPrint('[OrderExecution] DummyBroker addToStatusCheckQueue failed: $e');
    }

    return results;
  }

  /// Update the model portfolio database after execution
  Future<void> updatePortfolioAfterExecution({
    required String modelId,
    required List<OrderResult> results,
    required String email,
    required String broker,
  }) async {
    final orderResults = results.map((r) => r.toApiJson()).toList();
    await AqApiService.instance.updatePortfolioAfterExecution(
      modelId: modelId,
      orderResults: orderResults,
      userEmail: email,
      userBroker: broker,
    );
  }
}
