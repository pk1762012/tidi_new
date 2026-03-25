import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:web_socket_channel/io.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'MarketIndexBar.dart';

/// Indices configuration matching rgx_app MarketIndices.js.
class _IndexConfig {
  final String symbol;
  final String exchange;
  final String displayName;
  final List<String> alternativeSymbols;

  const _IndexConfig({
    required this.symbol,
    required this.exchange,
    required this.displayName,
    this.alternativeSymbols = const [],
  });
}

const _indicesConfig = {
  'nifty50': _IndexConfig(
    symbol: 'NIFTY',
    exchange: 'NSE',
    displayName: 'Nifty 50',
    alternativeSymbols: ['NIFTY 50', 'Nifty 50', 'NIFTY_50'],
  ),
  'sensex': _IndexConfig(
    symbol: 'SENSEX',
    exchange: 'BSE',
    displayName: 'Sensex',
    alternativeSymbols: ['Sensex', 'BSE SENSEX', 'SENSEX 30', 'BSE_SENSEX'],
  ),
  'bankNifty': _IndexConfig(
    symbol: 'BANKNIFTY',
    exchange: 'NSE',
    displayName: 'BankNifty',
    alternativeSymbols: ['NIFTY BANK', 'NIFTYBANK', 'Nifty Bank', 'BANK NIFTY', 'NIFTY_BANK'],
  ),
  'finNifty': _IndexConfig(
    symbol: 'NIFTY FIN SERVICE',
    exchange: 'NSE',
    displayName: 'FinNifty',
    alternativeSymbols: ['FINNIFTY', 'NIFTY FINANCIAL SERVICES', 'Nifty Fin Service', 'NIFTY_FIN_SERVICE'],
  ),
};

class MarketDataWidget extends StatefulWidget {
  const MarketDataWidget({super.key});

  @override
  State<MarketDataWidget> createState() => MarketDataWidgetState();
}

class MarketDataWidgetState extends State<MarketDataWidget>
    with WidgetsBindingObserver {

  // Live prices
  double nifty = 0.0;
  double bankNifty = 0.0;
  double sensex = 0.0;
  double niftyChange = 0.0;
  double bankNiftyChange = 0.0;
  double sensexChange = 0.0;

  Map<String, Map<String, double>> otherIndices = {};

  // Previous close prices (base for change calculation)
  final Map<String, double> _basePrices = {};

  bool _isLoading = true;
  bool _hasReceivedData = false;

  // ── Primary: /ws/indices raw WebSocket (broadcasts live index data) ──
  IOWebSocketChannel? _wsChannel;
  StreamSubscription? _wsSubscription;
  bool _wsConnected = false;
  bool _wsConnecting = false;
  int _wsReconnectAttempts = 0;
  static final _rand = Random();

  // ── Secondary: Socket.IO /ltp (for individual stock LTP, rgx_app pattern) ──
  sio.Socket? _socket;
  bool _socketConnected = false;
  final Map<String, Set<String>> _subscribedSymbols = {};
  final Map<String, bool> _hasReceived = {};
  final Map<String, Timer> _fallbackTimers = {};

  // Throttle UI updates
  Timer? _uiUpdateTimer;
  bool _hasPendingUpdate = false;

  // Staleness check: if no WS data after this long, fetch via REST
  Timer? _stalenessTimer;
  static const _stalenessTimeout = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startUiUpdateTimer();
    _startStalenessTimer();
    _fetchPreviousClose();
    _connectIndicesWs();
    _connectSocketIo();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _disconnectAll();
    }
    if (state == AppLifecycleState.resumed) {
      _wsReconnectAttempts = 0;
      _hasReceivedData = false;
      _startUiUpdateTimer();
      _startStalenessTimer();
      _connectIndicesWs();
      _connectSocketIo();
      _fetchPreviousClose();
    }
  }

  void _startUiUpdateTimer() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (_hasPendingUpdate && mounted) {
        _hasPendingUpdate = false;
        setState(() {});
      }
    });
  }

  /// If no live data arrives within [_stalenessTimeout], fetch via REST as safety net.
  void _startStalenessTimer() {
    _stalenessTimer?.cancel();
    _stalenessTimer = Timer(_stalenessTimeout, () {
      if (mounted && !_hasReceivedData) {
        debugPrint('[MarketData] Staleness timeout — WS not delivering data, fetching REST fallback');
        _fetchRestLivePrices();
      }
    });
  }

  /// REST fallback: fetch live LTP for indices when WebSocket isn't delivering.
  Future<void> _fetchRestLivePrices() async {
    try {
      final orders = _indicesConfig.values
          .map((c) => {'symbol': c.symbol, 'exchange': c.exchange})
          .toList();
      final prices = await AqApiService.instance.fetchMarketDataLtp(orders);
      if (!mounted || prices.isEmpty) return;

      for (final entry in _indicesConfig.entries) {
        final config = entry.value;
        double? ltp = prices[config.symbol];
        if (ltp == null) {
          for (final alt in config.alternativeSymbols) {
            if (prices.containsKey(alt)) { ltp = prices[alt]; break; }
          }
        }
        if (ltp == null || ltp <= 0) continue;

        final basePrice = _basePrices[entry.key] ?? ltp;
        final change = double.parse((ltp - basePrice).toStringAsFixed(2));
        final price = double.parse(ltp.toStringAsFixed(2));

        switch (entry.key) {
          case 'nifty50': nifty = price; niftyChange = change; break;
          case 'bankNifty': bankNifty = price; bankNiftyChange = change; break;
          case 'sensex': sensex = price; sensexChange = change; break;
          case 'finNifty':
            otherIndices['NIFTY FIN SERVICE'] = {'cmp': price, 'change': change};
            break;
        }
      }

      _isLoading = false;
      _hasReceivedData = true;
      _hasPendingUpdate = true;
    } catch (e) {
      debugPrint('[MarketData] REST live price fallback error: $e');
    }
  }

  Duration _wsReconnectDelay() {
    final base = 3 * pow(2, _wsReconnectAttempts.clamp(0, 4));
    final jitter = _rand.nextInt(3000);
    return Duration(milliseconds: (base * 1000).toInt() + jitter);
  }

  // ══════════════════════════════════════════════════════════════════════
  // PRIMARY: /ws/indices WebSocket — live index data with prev_close
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _connectIndicesWs() async {
    if (_wsConnecting || _wsConnected) return;
    _wsConnecting = true;

    try {
      await _wsSubscription?.cancel();
      await _wsChannel?.sink.close();

      final wsUrl = dotenv.env['MARKET_WS_URL'] ?? '';
      if (wsUrl.isEmpty) {
        _wsConnecting = false;
        return;
      }
      final host = Uri.parse(wsUrl).host;
      final token = dotenv.env['MARKET_DATA_PASSWORD'] ?? '';

      // Clean password: strip surrounding quotes that .env files may include
      final cleanToken = token.replaceAll('"', '').replaceAll("'", '');

      final wsUri = 'wss://$host/ws/indices';
      debugPrint('[MarketData WS] Connecting to $wsUri');
      final ws = await WebSocket.connect(
        wsUri,
        headers: {
          if (cleanToken.isNotEmpty) 'Authorization': 'Bearer $cleanToken',
        },
      ).timeout(const Duration(seconds: 10));

      debugPrint('[MarketData WS] Connected successfully');
      _wsConnected = true;
      _wsConnecting = false;
      _wsReconnectAttempts = 0;
      _wsChannel = IOWebSocketChannel(ws);

      _wsSubscription = _wsChannel!.stream.listen(
        (message) {
          try {
            final decoded = json.decode(message);
            if (decoded['type'] == 'indices_snapshot') {
              _handleIndicesSnapshot(decoded['data'] as List<dynamic>);
            }
          } catch (e) {
            debugPrint('[MarketData WS] decode error: $e');
          }
        },
        onDone: () => _onWsDisconnect(),
        onError: (e) {
          debugPrint('[MarketData WS] stream error: $e');
          // Don't disconnect on transient errors — let the stream continue
        },
      );
    } on TimeoutException {
      _wsConnecting = false;
      _wsConnected = false;
      _scheduleWsReconnect();
    } catch (e) {
      debugPrint('[MarketData WS] connect error: $e');
      _wsConnecting = false;
      _wsConnected = false;
      _scheduleWsReconnect();
    }
  }

  void _onWsDisconnect() {
    _wsConnected = false;
    _wsConnecting = false;
    _wsReconnectAttempts++;
    _scheduleWsReconnect();
  }

  void _scheduleWsReconnect() {
    if (!mounted) return;
    Future.delayed(_wsReconnectDelay(), () {
      if (mounted) _connectIndicesWs();
    });
  }

  void _handleIndicesSnapshot(List<dynamic> data) {
    if (!mounted) return;
    _stalenessTimer?.cancel(); // WS is delivering data

    for (var item in data) {
      final instrument = (item['instrument'] ?? '').toString();
      final cmp = (item['cmp'] is num) ? (item['cmp'] as num).toDouble() : 0.0;
      final prevClose = (item['prev_close'] is num) ? (item['prev_close'] as num).toDouble() : 0.0;
      if (cmp <= 0) continue;

      final change = prevClose > 0
          ? double.parse((cmp - prevClose).toStringAsFixed(2))
          : 0.0;
      final price = double.parse(cmp.toStringAsFixed(2));
      final upper = instrument.toUpperCase();

      // Match instrument to config
      String? matchedKey;
      for (final entry in _indicesConfig.entries) {
        final config = entry.value;
        if (config.symbol.toUpperCase() == upper ||
            config.alternativeSymbols.any((s) => s.toUpperCase() == upper)) {
          matchedKey = entry.key;
          break;
        }
      }

      if (matchedKey != null) {
        // Store prev_close for base price
        if (prevClose > 0) _basePrices[matchedKey] = prevClose;

        switch (matchedKey) {
          case 'nifty50':
            nifty = price;
            niftyChange = change;
            break;
          case 'bankNifty':
            bankNifty = price;
            bankNiftyChange = change;
            break;
          case 'sensex':
            sensex = price;
            sensexChange = change;
            break;
          case 'finNifty':
            otherIndices['NIFTY FIN SERVICE'] = {'cmp': price, 'change': change};
            break;
        }
      } else {
        // Unknown index → put in otherIndices
        otherIndices[instrument] = {'cmp': price, 'change': change};
      }
    }

    _isLoading = false;
    _hasReceivedData = true;
    _hasPendingUpdate = true;
  }

  // ══════════════════════════════════════════════════════════════════════
  // SECONDARY: Socket.IO /ltp (for stock LTP, rgx_app pattern)
  // ══════════════════════════════════════════════════════════════════════

  void _connectSocketIo() {
    if (_socketConnected || _socket != null) return;

    final wsUrl = dotenv.env['AQ_CCXT_WS_URL'] ?? '';
    if (wsUrl.isEmpty) return;

    final baseUrl = wsUrl
        .replaceFirst('wss://', 'https://')
        .replaceFirst('ws://', 'http://')
        .replaceAll(RegExp(r'/ltp$'), '');

    _socket = sio.io('$baseUrl/ltp', <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
      'reconnection': true,
      'reconnectionAttempts': 999,
      'reconnectionDelay': 1000,
      'timeout': 20000,
    });

    _socket!.onConnect((_) {
      debugPrint('[MarketData] Socket.IO connected');
      _socketConnected = true;

      _socket!.emit('subscribe_me', {
        'userEmail': AqApiService.instance.userEmail,
        'dbName': AqApiService.instance.advisorSubdomain,
      });

      // Subscribe indices via Socket.IO as backup
      Future.delayed(const Duration(milliseconds: 200), () {
        _subscribeAllIndices();
      });
    });

    _socket!.on('ltp_update', (data) {
      if (data == null || data is! Map) return;
      final symbol = data['symbol']?.toString() ?? '';
      final ltp = (data['ltp'] is num)
          ? (data['ltp'] as num).toDouble()
          : double.tryParse(data['ltp']?.toString() ?? '');
      if (symbol.isEmpty || ltp == null || ltp <= 0) return;
      _handleSocketLtp(symbol, ltp);
    });

    _socket!.onDisconnect((_) {
      _socketConnected = false;
    });

    _socket!.onConnectError((_) {
      _socketConnected = false;
    });

    _socket!.connect();
  }

  void _subscribeAllIndices() {
    for (final entry in _indicesConfig.entries) {
      _subscribeWithFallback(entry.key, entry.value, 0);
    }
  }

  void _subscribeWithFallback(String key, _IndexConfig config, int attempt) {
    final candidates = [config.symbol, ...config.alternativeSymbols];
    if (attempt >= candidates.length) return;

    final sym = candidates[attempt];
    _hasReceived[key] = false;
    _subscribedSymbols.putIfAbsent(key, () => {});
    _subscribedSymbols[key]!.add(sym);

    AqApiService.instance.subscribeArrayForLtp([
      {'symbol': sym, 'exchange': config.exchange},
    ]);

    _fallbackTimers[key]?.cancel();
    _fallbackTimers[key] = Timer(const Duration(milliseconds: 1500), () {
      if (_hasReceived[key] != true && mounted) {
        _subscribeWithFallback(key, config, attempt + 1);
      }
    });
  }

  void _handleSocketLtp(String symbol, double ltp) {
    if (!mounted) return;

    for (final entry in _indicesConfig.entries) {
      final key = entry.key;
      if (_subscribedSymbols[key]?.contains(symbol) != true) continue;

      _hasReceived[key] = true;
      _fallbackTimers[key]?.cancel();

      final basePrice = _basePrices[key] ?? ltp;
      final change = double.parse((ltp - basePrice).toStringAsFixed(2));
      final price = double.parse(ltp.toStringAsFixed(2));

      switch (key) {
        case 'nifty50':
          nifty = price;
          niftyChange = change;
          break;
        case 'bankNifty':
          bankNifty = price;
          bankNiftyChange = change;
          break;
        case 'sensex':
          sensex = price;
          sensexChange = change;
          break;
        case 'finNifty':
          otherIndices['NIFTY FIN SERVICE'] = {'cmp': price, 'change': change};
          break;
      }

      _isLoading = false;
      _hasReceivedData = true;
      _hasPendingUpdate = true;
      break;
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // FALLBACK: Previous close + CCXT historical
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _fetchPreviousClose() async {
    try {
      final symbols = _indicesConfig.values
          .map((c) => {'symbol': c.symbol, 'exchange': c.exchange})
          .toList();

      final prevCloses = await AqApiService.instance.getIndicesPreviousClose(symbols);
      if (prevCloses.isNotEmpty) {
        for (final entry in _indicesConfig.entries) {
          final config = entry.value;
          double? price = prevCloses[config.symbol];
          if (price == null) {
            for (final alt in config.alternativeSymbols) {
              if (prevCloses.containsKey(alt)) {
                price = prevCloses[alt];
                break;
              }
            }
          }
          if (price != null && price > 0) {
            _basePrices[entry.key] = price;
          }
        }
      }
    } catch (e) {
      debugPrint("[MarketData] Previous close fetch failed: $e");
    }

    // If WebSocket hasn't delivered data yet, try CCXT as fallback
    if (!_hasReceivedData) {
      await _fetchCcxtFallback();
    }
  }

  Future<void> _fetchCcxtFallback() async {
    try {
      final today = DateTime.now();
      final lookback = today.subtract(const Duration(days: 5));
      final fmt = (DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      double tempNifty = nifty;
      double tempNiftyChange = niftyChange;
      double tempBankNifty = bankNifty;
      double tempBankNiftyChange = bankNiftyChange;
      bool gotData = false;

      final ccxtFutures = <Future>[];
      if (tempNifty == 0.0) {
        ccxtFutures.add(AqApiService.instance.getIndexData(
          symbol: '^NSEI', startDate: fmt(lookback), endDate: fmt(today),
        ).timeout(const Duration(seconds: 8)).then((resp) {
          if (resp.statusCode == 200) {
            final dataList = json.decode(resp.body)['data'];
            if (dataList is List && dataList.isNotEmpty) {
              final close = (dataList.last['Close'] ?? 0).toDouble();
              final prev = dataList.length >= 2
                  ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                  : (dataList.last['Open'] ?? close).toDouble();
              if (close > 0) {
                tempNifty = double.parse(close.toStringAsFixed(2));
                tempNiftyChange = double.parse((close - prev).toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        }).catchError((e) => debugPrint("Nifty CCXT: $e")));
      }

      if (tempBankNifty == 0.0) {
        ccxtFutures.add(AqApiService.instance.getIndexData(
          symbol: '^NSEBANK', startDate: fmt(lookback), endDate: fmt(today),
        ).timeout(const Duration(seconds: 8)).then((resp) {
          if (resp.statusCode == 200) {
            final dataList = json.decode(resp.body)['data'];
            if (dataList is List && dataList.isNotEmpty) {
              final close = (dataList.last['Close'] ?? 0).toDouble();
              final prev = dataList.length >= 2
                  ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                  : (dataList.last['Open'] ?? close).toDouble();
              if (close > 0) {
                tempBankNifty = double.parse(close.toStringAsFixed(2));
                tempBankNiftyChange = double.parse((close - prev).toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        }).catchError((e) => debugPrint("BankNifty CCXT: $e")));
      }

      if (sensex == 0.0) {
        ccxtFutures.add(AqApiService.instance.getIndexData(
          symbol: '^BSESN', startDate: fmt(lookback), endDate: fmt(today),
        ).timeout(const Duration(seconds: 8)).then((resp) {
          if (resp.statusCode == 200) {
            final dataList = json.decode(resp.body)['data'];
            if (dataList is List && dataList.isNotEmpty) {
              final close = (dataList.last['Close'] ?? 0).toDouble();
              final prev = dataList.length >= 2
                  ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                  : (dataList.last['Open'] ?? close).toDouble();
              if (close > 0) {
                sensex = double.parse(close.toStringAsFixed(2));
                sensexChange = double.parse((close - prev).toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        }).catchError((e) => debugPrint("Sensex CCXT: $e")));
      }

      if (ccxtFutures.isNotEmpty) await Future.wait(ccxtFutures);

      if (!mounted) return;
      if (gotData || tempNifty > 0.0 || tempBankNifty > 0.0) {
        _hasReceivedData = true;
        setState(() {
          nifty = tempNifty;
          niftyChange = tempNiftyChange;
          bankNifty = tempBankNifty;
          bankNiftyChange = tempBankNiftyChange;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("CCXT fallback error: $e");
    }
  }

  // ══════════════════════════════════════════════════════════════════════

  void retryConnection() {
    setState(() { _isLoading = true; });
    _disconnectAll();
    // Reset so fresh connections and CCXT fallback can run
    _wsReconnectAttempts = 0;
    _hasReceivedData = false;
    _startUiUpdateTimer();
    _startStalenessTimer();
    _fetchPreviousClose();
    _connectIndicesWs();
    _connectSocketIo();
  }

  void _disconnectAll() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _stalenessTimer?.cancel();
    for (final t in _fallbackTimers.values) { t.cancel(); }
    _fallbackTimers.clear();
    // WS
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _wsChannel?.sink.close();
    _wsChannel = null;
    _wsConnected = false;
    _wsConnecting = false;
    // Socket.IO
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _socketConnected = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnectAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allOtherIndices = <String, Map<String, double>>{
      if (sensex > 0) 'SENSEX': {'cmp': sensex, 'change': sensexChange},
      ...otherIndices,
    };

    return MarketIndexBar(
      nifty: nifty,
      niftyChange: niftyChange,
      bankNifty: bankNifty,
      bankNiftyChange: bankNiftyChange,
      sensex: sensex,
      sensexChange: sensexChange,
      otherIndices: allOtherIndices,
      isLoading: _isLoading,
      hasError: false, // never show error — always show loading shimmer
      onRetry: retryConnection,
    );
  }
}
