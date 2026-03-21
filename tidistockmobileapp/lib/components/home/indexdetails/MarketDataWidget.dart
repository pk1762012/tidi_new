import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'MarketIndexBar.dart';

/// Indices configuration matching rgx_app MarketIndices.js.
/// Primary symbols MUST match what the WebSocket actually sends.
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
    alternativeSymbols: ['Sensex', 'BSE SENSEX', 'SENSEX 30'],
  ),
  'bankNifty': _IndexConfig(
    symbol: 'BANKNIFTY',
    exchange: 'NSE',
    displayName: 'BankNifty',
    alternativeSymbols: ['NIFTY BANK', 'NIFTYBANK', 'Nifty Bank', 'BANK NIFTY'],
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
  final String token = dotenv.env['MARKET_DATA_PASSWORD'] ?? '';
  final String url = dotenv.env['MARKET_WS_URL'] ?? '';

  // Previous close prices (base for change calculation)
  final Map<String, double> _basePrices = {};
  String _comparisonType = 'loading'; // "prevClose", "opening", "loading"

  bool _isLoading = true;
  bool _hasError = false;
  bool _hasReceivedData = false;

  // Socket.IO connection (matching rgx_app WebSocketManager.js)
  sio.Socket? _socket;
  bool _socketConnected = false;

  // Track which symbols we accept data for, keyed by config key
  final Map<String, Set<String>> _subscribedSymbols = {};
  // Track which config keys have received data
  final Map<String, bool> _hasReceived = {};
  // Fallback timers for trying alternative symbols
  final Map<String, Timer> _fallbackTimers = {};

  // Throttle UI updates
  Timer? _uiUpdateTimer;
  bool _hasPendingUpdate = false;

  // Overall timeout to stop showing spinner if no data arrives
  Timer? _loadingTimeoutTimer;

  static final _rand = Random();

  /// Exponential backoff with jitter to prevent thundering herd.
  /// Base 3s, doubles each attempt, capped at 60s, plus random 0-3s jitter.
  Duration _reconnectDelay() {
    final base = 3 * pow(2, _reconnectAttempts.clamp(0, 4)); // 3, 6, 12, 24, 48 → cap 48
    final jitter = _rand.nextInt(3000); // 0–3 seconds random jitter
    return Duration(milliseconds: (base * 1000).toInt() + jitter);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startUiUpdateTimer();
    _fetchPreviousClose();
    _connectSocket();
    // If no data arrives within 15 seconds, show error with retry
    _loadingTimeoutTimer = Timer(const Duration(seconds: 15), () {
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
      _disconnectSocket();
    }

    if (state == AppLifecycleState.resumed) {
      _startUiUpdateTimer();
      if (nifty == 0.0) _fetchPreviousClose();
      _connectSocket();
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

  // ── Step 1: Fetch previous close from CCXT (matching rgx_app) ──────────

  Future<void> _fetchPreviousClose() async {
    try {
      final symbols = _indicesConfig.values
          .map((c) => {'symbol': c.symbol, 'exchange': c.exchange})
          .toList();

      final prevCloses = await AqApiService.instance.getIndicesPreviousClose(symbols);

      if (prevCloses.isNotEmpty) {
        for (final entry in _indicesConfig.entries) {
          final config = entry.value;
          // Check primary symbol
          double? price = prevCloses[config.symbol];
          // Check alternatives
          if (price == null) {
            for (final alt in config.alternativeSymbols) {
              if (prevCloses.containsKey(alt)) {
                price = prevCloses[alt];
                break;
              }
            }
          }
        } catch (e) {
          print("BankNifty PCR fallback failed: $e");
        }
      }

  // ── Step 2: Socket.IO connection (matching rgx_app WebSocketManager) ───

  void _connectSocket() {
    if (_socketConnected || _socket != null) return;

    final wsUrl = dotenv.env['AQ_CCXT_WS_URL'] ?? '';
    if (wsUrl.isEmpty) return;

    // Convert wss://websocket.alphaquark.in/ltp → https://websocket.alphaquark.in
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

      // Emit subscribe_me matching rgx_app
      _socket!.emit('subscribe_me', {
        'userEmail': AqApiService.instance.userEmail,
        'dbName': AqApiService.instance.advisorSubdomain,
      });

      // Wait briefly then subscribe to all indices
      Future.delayed(const Duration(milliseconds: 200), () {
        _subscribeAllIndices();
      });
    });

    _socket!.on('ltp_update', (data) {
      if (data == null || data is! Map) return;
      final symbol = data['symbol']?.toString() ?? '';
      final ltp = (data['ltp'] is num) ? (data['ltp'] as num).toDouble() : double.tryParse(data['ltp']?.toString() ?? '');
      if (symbol.isEmpty || ltp == null || ltp <= 0) return;

      _handleLtpUpdate(symbol, ltp);
    });

    _socket!.onDisconnect((_) {
      debugPrint('[MarketData] Socket.IO disconnected');
      _socketConnected = false;
    });

    _socket!.onConnectError((error) {
      debugPrint('[MarketData] Socket.IO connect error: $error');
      _socketConnected = false;
      if (mounted && _isLoading && !_hasReceivedData) {
        setState(() {
      // Last-resort fallback: CCXT data-fetcher for Nifty (^NSEI), BankNifty (^NSEBANK), Sensex (^BSESN)
      if (tempNifty == 0.0 || tempBankNifty == 0.0 || sensex == 0.0) {
        final today = DateTime.now();
        final yesterday = today.subtract(const Duration(days: 1));
        final fmt = (DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

        final ccxtFutures = <Future>[];
        if (tempNifty == 0.0) {
          ccxtFutures.add(AqApiService.instance.getIndexData(
            symbol: '^NSEI',
            startDate: fmt(yesterday),
            endDate: fmt(today),
          ).timeout(const Duration(seconds: 8)).then((resp) {
            if (resp.statusCode == 200) {
              final body = json.decode(resp.body);
              final dataList = body['data'];
              if (dataList is List && dataList.isNotEmpty) {
                final latest = dataList.last;
                final close = (latest['Close'] ?? 0).toDouble();
                final prevClose = dataList.length >= 2
                    ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                    : (latest['Open'] ?? close).toDouble();
                if (close > 0) {
                  tempNifty = double.parse(close.toStringAsFixed(2));
                  tempNiftyChange = double.parse((close - prevClose).toStringAsFixed(2));
                  gotData = true;
                  print("[MarketData CCXT] Nifty fallback: $tempNifty ($tempNiftyChange)");
                }
              }
            }
          }).catchError((e) => print("Nifty CCXT fetch failed: $e")));
        }

        if (tempBankNifty == 0.0) {
          ccxtFutures.add(AqApiService.instance.getIndexData(
            symbol: '^NSEBANK',
            startDate: fmt(yesterday),
            endDate: fmt(today),
          ).timeout(const Duration(seconds: 8)).then((resp) {
            if (resp.statusCode == 200) {
              final body = json.decode(resp.body);
              final dataList = body['data'];
              if (dataList is List && dataList.isNotEmpty) {
                final latest = dataList.last;
                final close = (latest['Close'] ?? 0).toDouble();
                final prevClose = dataList.length >= 2
                    ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                    : (latest['Open'] ?? close).toDouble();
                if (close > 0) {
                  tempBankNifty = double.parse(close.toStringAsFixed(2));
                  tempBankNiftyChange = double.parse((close - prevClose).toStringAsFixed(2));
                  gotData = true;
                  print("[MarketData CCXT] BankNifty fallback: $tempBankNifty ($tempBankNiftyChange)");
                }
              }
            }
          }).catchError((e) => print("BankNifty CCXT fetch failed: $e")));
        }

        if (sensex == 0.0) {
          ccxtFutures.add(AqApiService.instance.getIndexData(
            symbol: '^BSESN',
            startDate: fmt(yesterday),
            endDate: fmt(today),
          ).timeout(const Duration(seconds: 8)).then((resp) {
            if (resp.statusCode == 200) {
              final body = json.decode(resp.body);
              final dataList = body['data'];
              if (dataList is List && dataList.isNotEmpty) {
                final latest = dataList.last;
                final close = (latest['Close'] ?? 0).toDouble();
                final prevClose = dataList.length >= 2
                    ? (dataList[dataList.length - 2]['Close'] ?? close).toDouble()
                    : (latest['Open'] ?? close).toDouble();
                if (close > 0) {
                  sensex = double.parse(close.toStringAsFixed(2));
                  sensexChange = double.parse((close - prevClose).toStringAsFixed(2));
                  print("[MarketData CCXT] Sensex last-resort fallback: $sensex ($sensexChange)");
                }
              }
            }
          }).catchError((e) => print("Sensex CCXT last-resort fetch failed: $e")));
        }

        if (ccxtFutures.isNotEmpty) {
          await Future.wait(ccxtFutures);
        }
      }

      if (!mounted) return;
      final gotAnyData = gotData || tempNifty > 0.0 || tempBankNifty > 0.0;
      if (gotAnyData) _hasReceivedData = true;
      setState(() {
        nifty = tempNifty;
        niftyChange = tempNiftyChange;
        bankNifty = tempBankNifty;
        bankNiftyChange = tempBankNiftyChange;
        _isLoading = false;
        _hasError = !gotAnyData && !_hasReceivedData;
      });
    } catch (e) {
      print("HTTP fetch error: $e");
      if (!mounted) return;
      setState(() {
        if (_isLoading && !_hasReceivedData) {
          _hasError = true;
          _isLoading = false;
        });
      }
    });

    _socket!.connect();
  }

  void _disconnectSocket() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _loadingTimeoutTimer?.cancel();
    for (final t in _fallbackTimers.values) {
      t.cancel();
    }
    _fallbackTimers.clear();
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _socketConnected = false;
  }

  // ── Step 3: Subscribe with fallback (matching rgx_app subscribeWithFallback) ──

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

    // Subscribe via REST endpoint
    AqApiService.instance.subscribeArrayForLtp([
      {'symbol': sym, 'exchange': config.exchange},
    ]);
      _isConnected = true;
      _isConnecting = false;
      _reconnectAttempts = 0; // reset backoff on successful connection

    // Set fallback timer to try next symbol if no data received
    _fallbackTimers[key]?.cancel();
    _fallbackTimers[key] = Timer(const Duration(milliseconds: 1500), () {
      if (_hasReceived[key] != true && mounted) {
        _subscribeWithFallback(key, config, attempt + 1);
      }
    });
  }

  // ── Step 4: Handle incoming LTP updates ────────────────────────────────

  void _handleLtpUpdate(String symbol, double ltp) {
    if (!mounted) return;

    for (final entry in _indicesConfig.entries) {
      final key = entry.key;
      if (_subscribedSymbols[key]?.contains(symbol) != true) continue;

      _hasReceived[key] = true;
      _fallbackTimers[key]?.cancel();

      // Calculate change from base price
      double basePrice;
      if (_comparisonType == 'prevClose' && _basePrices.containsKey(key)) {
        basePrice = _basePrices[key]!;
      } else if (_comparisonType == 'opening') {
        if (!_basePrices.containsKey(key)) {
          _basePrices[key] = ltp;
        }
        basePrice = _basePrices[key]!;
      } else {
        basePrice = ltp;
      }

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

              if (!mounted) return;
              // Update fields without setState; the periodic timer will flush to UI
              nifty = tempNifty;
              niftyChange = tempNiftyChange;
              bankNifty = tempBankNifty;
              bankNiftyChange = tempBankNiftyChange;
              sensex = tempSensex;
              sensexChange = tempSensexChange;
              otherIndices = tempOther;
              _isLoading = false;
              _hasError = false;
              _hasReceivedData = true;
              _hasPendingUpdate = true;
            }
          } catch (e) {
            print("JSON decode error: $e");
          }
        },
        onDone: () {
          _isConnected = false;
          _isConnecting = false;
          _reconnectAttempts++;
          if (!mounted) return;
          Future.delayed(_reconnectDelay(), () {
            if (mounted) connectWebSocket();
          });
        },
        onError: (error) {
          _isConnected = false;
          _isConnecting = false;
          _reconnectAttempts++;
          if (!mounted) return;
          Future.delayed(_reconnectDelay(), () {
            if (mounted) connectWebSocket();
          });
        },
        cancelOnError: true,
      );
    } on TimeoutException {
      print("WebSocket connection timed out");
      _isConnecting = false;
      _isConnected = false;
      _reconnectAttempts++;
      if (!mounted) return;
      if (_isLoading && !_hasReceivedData) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
      Future.delayed(_reconnectDelay(), () {
        if (mounted) connectWebSocket();
      });
    } catch (e) {
      print("Connection error: $e");
      _isConnecting = false;
      _isConnected = false;
      _reconnectAttempts++;
      if (!mounted) return;
      if (_isLoading && !_hasReceivedData) {
      _isLoading = false;
      _hasError = false;
      _hasReceivedData = true;
      _hasPendingUpdate = true;
      _loadingTimeoutTimer?.cancel();
      break;
    }
  }

  void retryConnection() {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    _fetchPreviousClose();
    _disconnectSocket();
    _connectSocket();
    _loadingTimeoutTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _isLoading && !_hasReceivedData) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    });
      Future.delayed(_reconnectDelay(), () {
        if (mounted) connectWebSocket();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnectSocket();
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
      hasError: _hasError,
      onRetry: retryConnection,
    );
  }
}
