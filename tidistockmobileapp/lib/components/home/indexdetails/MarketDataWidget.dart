import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:web_socket_channel/io.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:web_socket_channel/io.dart';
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
/// Instrument name mapping from server → our display keys.
/// Server sends: NIFTY_50, NIFTY, NIFTY_BANK, BANKNIFTY, SENSEX, NIFTY_FIN_SERVICE
const _instrumentMap = {
  'NIFTY_50': 'nifty50',
  'NIFTY': 'nifty50',
  'NIFTY_BANK': 'bankNifty',
  'BANKNIFTY': 'bankNifty',
  'SENSEX': 'sensex',
  'NIFTY_FIN_SERVICE': 'finNifty',
  'FINNIFTY': 'finNifty',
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
  final String _password = dotenv.env['MARKET_DATA_PASSWORD'] ?? '';
  final String _wsUrl = dotenv.env['MARKET_WS_URL'] ?? '';

  // Previous close prices (base for change calculation)
  final Map<String, double> _basePrices = {};

  bool _isLoading = true;
  bool _hasReceivedData = false;

  IOWebSocketChannel? _channel;
  StreamSubscription? _wsSubscription;
  bool _wsConnected = false;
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

  // Overall timeout to stop showing spinner if no data arrives
  Timer? _loadingTimeoutTimer;

  // Reconnect timer
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  static const int _maxReconnectAttempts = 50;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startUiUpdateTimer();
    _fetchPreviousClose();
    _connectIndicesWs();
    _connectSocketIo();
    _connectWebSocket();
    _loadingTimeoutTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && _isLoading && !_hasReceivedData) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _disconnectAll();
      _disconnect();
    }
    if (state == AppLifecycleState.resumed) {
      _wsReconnectAttempts = 0;
      _startUiUpdateTimer();
      _connectIndicesWs();
      _connectSocketIo();
      if (!_hasReceivedData) _fetchPreviousClose();
      _connectWebSocket();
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

  // ── WebSocket connection to /ws/indices ──────────────────────────────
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

      final wsUri = 'wss://$host/ws/indices';
      debugPrint('[MarketData WS] Connecting to $wsUri');
      final ws = await WebSocket.connect(
        wsUri,
        headers: {
          if (token.isNotEmpty) 'Authorization': 'Bearer $token',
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
        onError: (_) => _onWsDisconnect(),
        cancelOnError: true,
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

  void _connectWebSocket() {
    if (_wsConnected || _channel != null) return;
    if (_wsUrl.isEmpty) {
      debugPrint('[MarketData] MARKET_WS_URL not configured');
      return;
    }

    try {
      // Clean password (remove surrounding quotes if present in .env)
      final cleanPassword = _password.replaceAll('"', '').replaceAll("'", '');

      _channel = IOWebSocketChannel.connect(
        _wsUrl,
        headers: {
          if (cleanPassword.isNotEmpty)
            'Authorization': 'Bearer $cleanPassword',
        },
      );

      _wsConnected = true;
      _reconnectAttempts = 0;
      debugPrint('[MarketData] WebSocket connecting to $_wsUrl');

      _wsSubscription = _channel!.stream.listen(
        (message) {
          _handleMessage(message);
        },
        onError: (error) {
          debugPrint('[MarketData] WebSocket error: $error');
          _wsConnected = false;
          _scheduleReconnect();
        },
        onDone: () {
          debugPrint('[MarketData] WebSocket closed');
          _wsConnected = false;
          _scheduleReconnect();
        },
      );
    } catch (e) {
      debugPrint('[MarketData] WebSocket connect failed: $e');
      _wsConnected = false;
      _scheduleReconnect();
    }
  }

  void _handleMessage(dynamic rawMessage) {
    if (!mounted) return;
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

    try {
      final msg = json.decode(rawMessage.toString());
      final type = msg['type']?.toString() ?? '';

      if (type == 'indices_snapshot') {
        final data = msg['data'];
        if (data is! List) return;

        for (final item in data) {
          final instrument = item['instrument']?.toString() ?? '';
          final cmp = (item['cmp'] is num)
              ? (item['cmp'] as num).toDouble()
              : double.tryParse(item['cmp']?.toString() ?? '');
          final prevClose = (item['prev_close'] is num)
              ? (item['prev_close'] as num).toDouble()
              : double.tryParse(item['prev_close']?.toString() ?? '');
      _socket!.emit('subscribe_me', {
        'userEmail': AqApiService.instance.userEmail,
        'dbName': AqApiService.instance.advisorSubdomain,
      });

      // Subscribe indices via Socket.IO as backup
      Future.delayed(const Duration(milliseconds: 200), () {
        _subscribeAllIndices();
      });
    });
          if (instrument.isEmpty || cmp == null || cmp <= 0) continue;

          final key = _instrumentMap[instrument];
          if (key == null) continue;

          final change = (prevClose != null && prevClose > 0)
              ? double.parse((cmp - prevClose).toStringAsFixed(2))
              : 0.0;
          final price = double.parse(cmp.toStringAsFixed(2));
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
              otherIndices['FinNifty'] = {'cmp': price, 'change': change};
              break;
          }
        }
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
        _hasError = false;
        _hasReceivedData = true;
        _hasPendingUpdate = true;
        _loadingTimeoutTimer?.cancel();
      }
    } catch (e) {
      debugPrint('[MarketData] Error parsing message: $e');
      _isLoading = false;
      _hasReceivedData = true;
      _hasPendingUpdate = true;
      break;
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_reconnectAttempts >= _maxReconnectAttempts) return;

    _reconnectAttempts++;
    final delay = Duration(seconds: _reconnectAttempts.clamp(1, 10));
    debugPrint('[MarketData] Reconnecting in ${delay.inSeconds}s (attempt $_reconnectAttempts)');

    _reconnectTimer = Timer(delay, () {
      if (mounted) {
        _cleanup();
        _connectWebSocket();
      }
    });
  }

  void _cleanup() {
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _channel?.sink.close();
    _channel = null;
    _wsConnected = false;
  }

  void _disconnect() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _loadingTimeoutTimer?.cancel();
    _reconnectTimer?.cancel();
    _cleanup();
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
  void retryConnection() {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    _reconnectAttempts = 0;
    _disconnect();
    _startUiUpdateTimer();
    _connectWebSocket();
    _loadingTimeoutTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && _isLoading && !_hasReceivedData) {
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
    _fetchPreviousClose();
    _connectIndicesWs();
    _connectSocketIo();
  }

  void _disconnectAll() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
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
    _disconnect();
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
