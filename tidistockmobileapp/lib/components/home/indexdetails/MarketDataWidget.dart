import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:web_socket_channel/io.dart';
import 'MarketIndexBar.dart';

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

  bool _isLoading = true;
  bool _hasError = false;
  bool _hasReceivedData = false;

  IOWebSocketChannel? _channel;
  StreamSubscription? _wsSubscription;
  bool _wsConnected = false;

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
      _disconnect();
    }

    if (state == AppLifecycleState.resumed) {
      _startUiUpdateTimer();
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

          if (instrument.isEmpty || cmp == null || cmp <= 0) continue;

          final key = _instrumentMap[instrument];
          if (key == null) continue;

          final change = (prevClose != null && prevClose > 0)
              ? double.parse((cmp - prevClose).toStringAsFixed(2))
              : 0.0;
          final price = double.parse(cmp.toStringAsFixed(2));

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

        _isLoading = false;
        _hasError = false;
        _hasReceivedData = true;
        _hasPendingUpdate = true;
        _loadingTimeoutTimer?.cancel();
      }
    } catch (e) {
      debugPrint('[MarketData] Error parsing message: $e');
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
          _hasError = true;
          _isLoading = false;
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnect();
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
