import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
  const MarketDataWidget({super.key, this.strip = false});

  /// Render as the see-through card strip inside the blue home header.
  final bool strip;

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

  // Previous close prices (base for change calculation via Socket.IO LTP)
  final Map<String, double> _basePrices = {};

  bool _isLoading = true;
  bool _hasReceivedData = false;

  // ── Primary: raw WebSocket /ws/indices (real-time, 1s broadcast from server) ──
  IOWebSocketChannel? _wsChannel;
  StreamSubscription? _wsSubscription;
  bool _wsConnected = false;
  bool _wsConnecting = false;
  int _wsReconnectAttempts = 0;

  // ── Fallback: tidistock-node REST /index/quote/:symbol (reliable, 30s cache) ──
  Timer? _restPollTimer;
  static const _restPollInterval = Duration(seconds: 30);

  // ── Secondary: Socket.IO /ltp (for individual stock LTP updates) ──
  sio.Socket? _socket;
  bool _socketConnected = false;
  final Map<String, Set<String>> _subscribedSymbols = {};
  final Map<String, bool> _hasReceived = {};
  final Map<String, Timer> _fallbackTimers = {};

  // Throttle UI updates
  Timer? _uiUpdateTimer;
  bool _hasPendingUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startUiUpdateTimer();
    _fetchPreviousClose(); // ccxt API for prev_close (dedicated endpoint)
    _connectIndicesSocketIo();
    _fetchIndicesFromBackend();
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
      _hasReceivedData = false;
      _wsReconnectAttempts = 0;
      _startUiUpdateTimer();
      _fetchPreviousClose();
      _connectIndicesSocketIo();
      _fetchIndicesFromBackend();
      _connectSocketIo();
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

  // ══════════════════════════════════════════════════════════════════════
  // PRIMARY: raw WebSocket /ws/indices (server broadcasts every 1s)
  // Server is Starlette/FastAPI with Bearer auth, sends indices_snapshot.
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _connectIndicesSocketIo() async {
    if (_wsConnecting || _wsConnected) return;
    _wsConnecting = true;

    try {
      await _wsSubscription?.cancel();
      await _wsChannel?.sink.close();

      final wsUrl = dotenv.env['MARKET_WS_URL'] ?? '';
      if (wsUrl.isEmpty) { _wsConnecting = false; return; }

      // Ensure the URL is wss:// and ends with /ws/indices
      final host = Uri.parse(wsUrl).host;
      final token = (dotenv.env['MARKET_DATA_PASSWORD'] ?? '')
          .replaceAll('"', '').replaceAll("'", '');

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
            final type = decoded['type']?.toString() ?? '';
            if (type == 'indices_snapshot') {
              final data = decoded['data'];
              if (data is List && data.isNotEmpty) {
                // Log first item for debugging
                debugPrint('[MarketData WS] snapshot: ${data.first}');
                _handleIndicesSnapshot(data);
              }
            }
            // Ignore heartbeat messages
          } catch (e) {
            debugPrint('[MarketData WS] decode error: $e');
          }
        },
        onDone: () {
          _wsConnected = false;
          _wsConnecting = false;
          _wsReconnectAttempts++;
          _scheduleWsReconnect();
        },
        onError: (e) {
          debugPrint('[MarketData WS] stream error: $e');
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

  void _scheduleWsReconnect() {
    if (!mounted) return;
    final delay = Duration(seconds: 3 * (1 << _wsReconnectAttempts.clamp(0, 4)));
    Future.delayed(delay, () {
      if (mounted) _connectIndicesSocketIo();
    });
  }

  void _handleIndicesSnapshot(List<dynamic> data) {
    if (!mounted) return;

    for (var item in data) {
      final instrument = (item['instrument'] ?? '').toString();
      final cmp = (item['cmp'] is num) ? (item['cmp'] as num).toDouble() : 0.0;
      final wsPrevClose = (item['prev_close'] is num) ? (item['prev_close'] as num).toDouble() : 0.0;
      if (cmp <= 0) continue;

      final price = double.parse(cmp.toStringAsFixed(2));
      final upper = instrument.toUpperCase();

      // Match NIFTY_50 → nifty50, SENSEX → sensex, NIFTY_BANK → bankNifty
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
        // Prefer prev_close from ccxt API (_basePrices) over WS value.
        if (wsPrevClose > 0 && !_basePrices.containsKey(matchedKey)) {
          _basePrices[matchedKey] = wsPrevClose;
        }
        final prevClose = _basePrices[matchedKey] ?? wsPrevClose;

        // Skip stale WS data: when cmp == prev_close the Redis cache is
        // returning yesterday's closing price (market closed / no live feed).
        // The REST endpoint has the authoritative value — don't overwrite it.
        if (prevClose > 0 && (price - prevClose).abs() < 0.01) continue;

        // Skip WS data from an older session: after hours the feed can keep
        // serving yesterday's snapshot (22 Dec 2026 it showed Monday's close
        // on Tuesday evening). Its prev_close then differs from the one we
        // already hold for today, so it must not overwrite today's value.
        if (wsPrevClose > 0 &&
            prevClose > 0 &&
            (wsPrevClose - prevClose).abs() > prevClose * 0.0005) {
          continue;
        }

        final change = prevClose > 0
            ? double.parse((price - prevClose).toStringAsFixed(2))
            : 0.0;

        switch (matchedKey) {
          case 'nifty50':
            nifty = price; niftyChange = change; break;
          case 'bankNifty':
            bankNifty = price; bankNiftyChange = change; break;
          case 'sensex':
            sensex = price; sensexChange = change; break;
          case 'finNifty':
            otherIndices['NIFTY FIN SERVICE'] = {'cmp': price, 'change': change};
            break;
        }
      }
    }

    _isLoading = false;
    _hasReceivedData = true;
    _hasPendingUpdate = true;
  }

  // ══════════════════════════════════════════════════════════════════════
  // FALLBACK REST: tidistock-node /index/quote/:symbol (30s poll)
  // Used for initial load and as fallback if Socket.IO /indices isn't up.
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _fetchIndicesFromBackend() async {
    _restPollTimer?.cancel();

    try {
      debugPrint('[MarketData] Fetching indices from tidistock-node REST API');
      final quotes = await AqApiService.instance.fetchAllIndicesQuotes();

      if (!mounted) return;

      if (quotes.isNotEmpty) {
        for (final entry in quotes.entries) {
          final key = entry.key;
          final q = entry.value;
          final cmp = q['cmp'] ?? 0.0;
          final prevClose = q['prev_close'] ?? 0.0;
          final change = q['change'] ?? (prevClose > 0 ? cmp - prevClose : 0.0);

          if (cmp <= 0) continue;

          final price = double.parse(cmp.toStringAsFixed(2));
          final chg = double.parse(change.toStringAsFixed(2));

          // Store prev_close for Socket.IO LTP change calculation
          if (prevClose > 0) _basePrices[key] = prevClose;

          switch (key) {
            case 'nifty50':
              nifty = price;
              niftyChange = chg;
              break;
            case 'bankNifty':
              bankNifty = price;
              bankNiftyChange = chg;
              break;
            case 'sensex':
              sensex = price;
              sensexChange = chg;
              break;
          }
        }

        _isLoading = false;
        _hasReceivedData = true;
        _hasPendingUpdate = true;
        debugPrint('[MarketData] REST fetch success: nifty=$nifty sensex=$sensex bankNifty=$bankNifty');
      } else {
        debugPrint('[MarketData] REST fetch returned empty — trying CCXT fallback');
        if (!_hasReceivedData) await _fetchCcxtFallback();
      }
    } catch (e) {
      debugPrint('[MarketData] REST fetch error: $e');
      if (!_hasReceivedData) await _fetchCcxtFallback();
    }

    // Schedule next poll
    if (mounted) {
      _restPollTimer = Timer(_restPollInterval, () {
        if (mounted) _fetchIndicesFromBackend();
      });
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // SECONDARY: Socket.IO /ltp (real-time updates between REST polls)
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
  // PREVIOUS CLOSE: ccxt POST /misc/indices-previous-close (dedicated API)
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
        debugPrint('[MarketData] Previous close fetched: $_basePrices');
      }
    } catch (e) {
      debugPrint('[MarketData] Previous close fetch failed: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // FALLBACK: CCXT historical (last resort if backend is down)
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _fetchCcxtFallback() async {
    try {
      final today = DateTime.now();
      final lookback = today.subtract(const Duration(days: 5));
      fmt(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      bool gotData = false;

      final ccxtFutures = <Future>[];
      if (nifty == 0.0) {
        ccxtFutures.add(AqApiService.instance.getIndexData(
          symbol: '^NSEI', startDate: fmt(lookback), endDate: fmt(today),
        ).timeout(const Duration(seconds: 8)).then((resp) {
          if (resp.statusCode == 200) {
            final dataList = (resp.body.isNotEmpty ? _tryParseList(resp.body) : null);
            if (dataList != null && dataList.isNotEmpty) {
              final close = (dataList.last['Close'] ?? 0).toDouble();
              final prev = dataList.length >= 2
                  ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                  : (dataList.last['Open'] ?? close).toDouble();
              if (close > 0) {
                nifty = double.parse(close.toStringAsFixed(2));
                niftyChange = double.parse((close - prev).toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        }).catchError((e) => debugPrint("Nifty CCXT: $e")));
      }

      if (bankNifty == 0.0) {
        ccxtFutures.add(AqApiService.instance.getIndexData(
          symbol: '^NSEBANK', startDate: fmt(lookback), endDate: fmt(today),
        ).timeout(const Duration(seconds: 8)).then((resp) {
          if (resp.statusCode == 200) {
            final dataList = (resp.body.isNotEmpty ? _tryParseList(resp.body) : null);
            if (dataList != null && dataList.isNotEmpty) {
              final close = (dataList.last['Close'] ?? 0).toDouble();
              final prev = dataList.length >= 2
                  ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                  : (dataList.last['Open'] ?? close).toDouble();
              if (close > 0) {
                bankNifty = double.parse(close.toStringAsFixed(2));
                bankNiftyChange = double.parse((close - prev).toStringAsFixed(2));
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
            final dataList = (resp.body.isNotEmpty ? _tryParseList(resp.body) : null);
            if (dataList != null && dataList.isNotEmpty) {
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
      if (gotData) {
        _hasReceivedData = true;
        _isLoading = false;
        _hasPendingUpdate = true;
      }
    } catch (e) {
      debugPrint("CCXT fallback error: $e");
    }
  }

  List<dynamic>? _tryParseList(String body) {
    try {
      final decoded = _safeJsonDecode(body);
      if (decoded is Map) return decoded['data'] as List?;
      if (decoded is List) return decoded;
    } catch (_) {}
    return null;
  }

  dynamic _safeJsonDecode(String s) {
    try {
      return const JsonDecoder().convert(s);
    } catch (_) {
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════

  void retryConnection() {
    setState(() { _isLoading = true; });
    _disconnectAll();
    _hasReceivedData = false;
    _wsReconnectAttempts = 0;
    _startUiUpdateTimer();
    _connectIndicesSocketIo();
    _fetchIndicesFromBackend();
    _connectSocketIo();
  }

  void _disconnectAll() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _restPollTimer?.cancel();
    _restPollTimer = null;
    for (final t in _fallbackTimers.values) { t.cancel(); }
    _fallbackTimers.clear();
    // Raw WebSocket /ws/indices
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _wsChannel?.sink.close();
    _wsChannel = null;
    _wsConnected = false;
    _wsConnecting = false;
    // Socket.IO /ltp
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
      hasError: false,
      onRetry: retryConnection,
      strip: widget.strip,
    );
  }
}
