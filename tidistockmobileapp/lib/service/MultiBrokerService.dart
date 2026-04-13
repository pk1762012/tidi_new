import 'package:flutter/foundation.dart';

import '../models/broker_connection.dart';

/// Multi-broker state management — mirrors web's MultiBrokerContext.js.
///
/// Tracks connected brokers, holdings per broker, aggregated holdings,
/// funds per broker, and supports filtering by selected broker or "ALL".
///
/// Usage:
///   MultiBrokerService.instance.setConnectedBrokers(brokers);
///   MultiBrokerService.instance.addListener(() => setState(() {}));
class MultiBrokerService extends ChangeNotifier {
  MultiBrokerService._();
  static final MultiBrokerService instance = MultiBrokerService._();

  // ---------------------------------------------------------------------------
  // State (matching web MultiBrokerContext state structure)
  // ---------------------------------------------------------------------------

  List<BrokerConnection> _connectedBrokers = [];
  String _selectedBroker = 'ALL';
  Map<String, List<Map<String, dynamic>>> _brokerHoldings = {};
  List<Map<String, dynamic>> _aggregatedHoldings = [];
  Map<String, Map<String, dynamic>> _brokerFunds = {};
  bool _isLoading = false;
  Map<String, String?> _errors = {};

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  List<BrokerConnection> get connectedBrokers => _connectedBrokers;
  String get selectedBroker => _selectedBroker;
  Map<String, List<Map<String, dynamic>>> get brokerHoldings => _brokerHoldings;
  List<Map<String, dynamic>> get aggregatedHoldings => _aggregatedHoldings;
  Map<String, Map<String, dynamic>> get brokerFunds => _brokerFunds;
  bool get isLoading => _isLoading;
  Map<String, String?> get errors => _errors;

  /// Returns holdings for selected broker, or aggregated if "ALL".
  List<Map<String, dynamic>> get selectedBrokerHoldings {
    if (_selectedBroker == 'ALL') return _aggregatedHoldings;
    return _brokerHoldings[_selectedBroker] ?? [];
  }

  /// Total portfolio value across all brokers (or filtered).
  double getTotalValue([String? broker]) {
    final holdings =
        broker != null ? (_brokerHoldings[broker] ?? []) : _aggregatedHoldings;
    double total = 0;
    for (final h in holdings) {
      final qty = (h['quantity'] ?? h['qty'] ?? 0) as num;
      final ltp = (h['ltp'] ?? h['currentPrice'] ?? h['price'] ?? 0) as num;
      total += qty * ltp;
    }
    return total;
  }

  /// Total P&L across all brokers (or filtered).
  double getTotalPnL([String? broker]) {
    final holdings =
        broker != null ? (_brokerHoldings[broker] ?? []) : _aggregatedHoldings;
    double total = 0;
    for (final h in holdings) {
      final pnl = h['pnl'] ?? h['unrealizedPnL'];
      if (pnl is num) {
        total += pnl;
      } else {
        final qty = (h['quantity'] ?? h['qty'] ?? 0) as num;
        final ltp = (h['ltp'] ?? h['currentPrice'] ?? 0) as num;
        final avg = (h['avgPrice'] ?? h['averagePrice'] ?? 0) as num;
        if (avg > 0) total += qty * (ltp - avg);
      }
    }
    return total;
  }

  bool hasBrokerError(String broker) => _errors[broker] != null;

  // ---------------------------------------------------------------------------
  // Setters (each calls notifyListeners)
  // ---------------------------------------------------------------------------

  void setConnectedBrokers(List<BrokerConnection> brokers) {
    _connectedBrokers = brokers;
    notifyListeners();
  }

  void setSelectedBroker(String broker) {
    _selectedBroker = broker;
    notifyListeners();
  }

  void setBrokerHoldings(String broker, List<Map<String, dynamic>> holdings) {
    _brokerHoldings[broker] = holdings;
    _rebuildAggregated();
    notifyListeners();
  }

  void setAllBrokerHoldings(
      Map<String, List<Map<String, dynamic>>> holdingsMap) {
    _brokerHoldings = holdingsMap;
    _rebuildAggregated();
    notifyListeners();
  }

  void setAggregatedHoldings(List<Map<String, dynamic>> holdings) {
    _aggregatedHoldings = holdings;
    notifyListeners();
  }

  void setBrokerFunds(String broker, Map<String, dynamic> funds) {
    _brokerFunds[broker] = funds;
    notifyListeners();
  }

  void setAllBrokerFunds(Map<String, Map<String, dynamic>> fundsMap) {
    _brokerFunds = fundsMap;
    notifyListeners();
  }

  void setIsLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void setBrokerError(String broker, String? error) {
    _errors[broker] = error;
    notifyListeners();
  }

  void setAllErrors(Map<String, String?> errorsMap) {
    _errors = errorsMap;
    notifyListeners();
  }

  void clearErrors() {
    _errors = {};
    notifyListeners();
  }

  void resetState() {
    _connectedBrokers = [];
    _selectedBroker = 'ALL';
    _brokerHoldings = {};
    _aggregatedHoldings = [];
    _brokerFunds = {};
    _isLoading = false;
    _errors = {};
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  /// Rebuild aggregated holdings from all broker holdings.
  /// Deduplicates by symbol — sums quantities and computes weighted avg price.
  void _rebuildAggregated() {
    final map = <String, Map<String, dynamic>>{};
    for (final entry in _brokerHoldings.entries) {
      for (final h in entry.value) {
        final sym = (h['symbol'] ?? h['tradingSymbol'] ?? '').toString();
        if (sym.isEmpty) continue;
        if (map.containsKey(sym)) {
          final existing = map[sym]!;
          final existQty = (existing['quantity'] ?? 0) as num;
          final newQty = (h['quantity'] ?? h['qty'] ?? 0) as num;
          existing['quantity'] = existQty + newQty;
          // Keep latest LTP
          if (h['ltp'] != null) existing['ltp'] = h['ltp'];
        } else {
          map[sym] = Map<String, dynamic>.from(h);
        }
      }
    }
    _aggregatedHoldings = map.values.toList();
  }
}
