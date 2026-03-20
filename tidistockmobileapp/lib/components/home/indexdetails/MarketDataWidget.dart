import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/DataRepository.dart';
import 'MarketIndexBar.dart';

class MarketDataWidget extends StatefulWidget {
  const MarketDataWidget({super.key});

  @override
  State<MarketDataWidget> createState() => MarketDataWidgetState();
}

class MarketDataWidgetState extends State<MarketDataWidget>
    with WidgetsBindingObserver {

  double nifty = 0.0;
  double bankNifty = 0.0;
  double sensex = 0.0;
  double niftyChange = 0.0;
  double bankNiftyChange = 0.0;
  double sensexChange = 0.0;

  Map<String, Map<String, double>> otherIndices = {};
  final String token = dotenv.env['MARKET_DATA_PASSWORD'] ?? '';
  final String url = dotenv.env['MARKET_WS_URL'] ?? '';

  IOWebSocketChannel? channel;
  StreamSubscription? _channelSubscription;
  bool _isConnected = false;
  bool _isConnecting = false;
  int _reconnectAttempts = 0;

  bool _isLoading = true;
  bool _hasError = false;
  bool _hasReceivedData = false;

  // Throttle: buffer WS updates & flush to UI at ~3fps
  Timer? _uiUpdateTimer;
  bool _hasPendingUpdate = false;

  // Fallback: periodic HTTP refresh when WebSocket is down
  Timer? _httpFallbackTimer;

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
    _fetchInitialData();
    connectWebSocket();
    _startHttpFallbackTimer();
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

  void _startHttpFallbackTimer() {
    _httpFallbackTimer?.cancel();
    _httpFallbackTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_isConnected && mounted) {
        _fetchInitialData();
      }
    });
  }

  void _closeWs() {
    _isConnected = false;
    _isConnecting = false;
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _httpFallbackTimer?.cancel();
    _httpFallbackTimer = null;
    _channelSubscription?.cancel();
    _channelSubscription = null;

    channel?.sink.close();
    channel = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _closeWs();
    }

    if (state == AppLifecycleState.resumed) {
      _reconnectAttempts = 0; // fresh start on resume
      _startUiUpdateTimer();
      _startHttpFallbackTimer();
      // Skip HTTP fetch on resume if we already have valid data (4.3)
      if (nifty == 0.0) {
        _fetchInitialData();
      }
      connectWebSocket();
    }
  }

  Future<void> _fetchInitialData() async {
    try {
      final apiService = ApiService();

      double tempNifty = nifty;
      double tempNiftyChange = niftyChange;
      double tempBankNifty = bankNifty;
      double tempBankNiftyChange = bankNiftyChange;

      bool gotData = false;

      // Try primary index/quote endpoint first
      try {
        final results = await Future.wait([
          apiService.getMarketQuote('NIFTY 50'),
          apiService.getMarketQuote('NIFTY BANK'),
        ]).timeout(const Duration(seconds: 8));

        final niftyResponse = results[0];
        final bankNiftyResponse = results[1];

        if (niftyResponse.statusCode == 200) {
          final body = await DataRepository.parseJsonMap(niftyResponse.body);
          final data = body['data'] ?? body;
          final cmp = (data['cmp'] ?? data['last'] ?? data['ltp'] ?? 0).toDouble();
          final prevClose = (data['prev_close'] ?? data['previousClose'] ?? cmp).toDouble();
          if (cmp > 0) {
            tempNifty = double.parse(cmp.toStringAsFixed(2));
            tempNiftyChange = double.parse((cmp - prevClose).toStringAsFixed(2));
            gotData = true;
          }
        }

        if (bankNiftyResponse.statusCode == 200) {
          final body = await DataRepository.parseJsonMap(bankNiftyResponse.body);
          final data = body['data'] ?? body;
          final cmp = (data['cmp'] ?? data['last'] ?? data['ltp'] ?? 0).toDouble();
          final prevClose = (data['prev_close'] ?? data['previousClose'] ?? cmp).toDouble();
          if (cmp > 0) {
            tempBankNifty = double.parse(cmp.toStringAsFixed(2));
            tempBankNiftyChange = double.parse((cmp - prevClose).toStringAsFixed(2));
            gotData = true;
          }
        }
      } catch (e) {
        print("Primary index/quote failed: $e");
      }

      // Fetch Sensex — try live index/quote first, fall back to CCXT historical
      if (sensex == 0) {
        bool gotSensex = false;

        // Try live quote endpoint (same as Nifty/BankNifty)
        for (final sensexSymbol in ['SENSEX', 'BSE SENSEX', 'S&P BSE SENSEX']) {
          if (gotSensex) break;
          try {
            final sensexResp = await apiService.getMarketQuote(sensexSymbol)
                .timeout(const Duration(seconds: 6));
            if (sensexResp.statusCode == 200) {
              final body = await DataRepository.parseJsonMap(sensexResp.body);
              final data = body['data'] ?? body;
              final cmp = (data['cmp'] ?? data['last'] ?? data['ltp'] ?? 0).toDouble();
              final prevClose = (data['prev_close'] ?? data['previousClose'] ?? cmp).toDouble();
              print("[MarketData HTTP] Sensex quote ($sensexSymbol): cmp=$cmp prev_close=$prevClose raw_data=$data");
              if (cmp > 0) {
                sensex = double.parse(cmp.toStringAsFixed(2));
                sensexChange = double.parse((cmp - prevClose).toStringAsFixed(2));
                gotSensex = true;
              }
            }
          } catch (_) {}
        }

        // Fallback: CCXT data-fetcher (^BSESN) for historical data
        if (!gotSensex) {
          try {
            final today = DateTime.now();
            final yesterday = today.subtract(const Duration(days: 1));
            final fmt = (DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
            final sensexResp = await AqApiService.instance.getIndexData(
              symbol: '^BSESN',
              startDate: fmt(yesterday),
              endDate: fmt(today),
            ).timeout(const Duration(seconds: 8));
            if (sensexResp.statusCode == 200) {
              final body = json.decode(sensexResp.body);
              final dataList = body['data'];
              if (dataList is List && dataList.isNotEmpty) {
                final latest = dataList.last;
                final close = (latest['Close'] ?? 0).toDouble();
                double prevClose;
                if (dataList.length >= 2) {
                  prevClose = (dataList[dataList.length - 2]['Close'] ?? close).toDouble();
                } else {
                  prevClose = (latest['Open'] ?? close).toDouble();
                }
                if (close > 0) {
                  sensex = double.parse(close.toStringAsFixed(2));
                  sensexChange = double.parse((close - prevClose).toStringAsFixed(2));
                }
              }
            }
          } catch (e) {
            print("Sensex CCXT fetch failed: $e");
          }
        }
      }

      // Fallback: use pre_market_summary + option-chain PCR in parallel
      if (!gotData) {
        final fallbackResults = await Future.wait([
          apiService.getPreMarketSummary().catchError((_) => http.Response('{}', 0)),
          apiService.getOptionPulsePCR('NIFTY').catchError((_) => http.Response('{}', 0)),
          apiService.getOptionPulsePCR('BANKNIFTY').catchError((_) => http.Response('{}', 0)),
        ]).timeout(const Duration(seconds: 10), onTimeout: () => [
          http.Response('{}', 0),
          http.Response('{}', 0),
          http.Response('{}', 0),
        ]);

        // Pre-market summary for Nifty
        try {
          final summaryResponse = fallbackResults[0];
          if (summaryResponse.statusCode == 200) {
            final body = await DataRepository.parseJsonMap(summaryResponse.body);
            final data = body['data'];
            if (data != null) {
              final niftySpot = data['nifty_spot'] ?? data['gift_nifty']?['data'];
              if (niftySpot != null) {
                final last = (niftySpot['last'] ?? 0).toDouble();
                if (last > 0) {
                  final pctStr = (niftySpot['pct_change'] ?? '+0%').toString().replaceAll('%', '');
                  final pct = double.tryParse(pctStr) ?? 0;
                  final prevClose = pct != 0 ? last / (1 + pct / 100) : last;
                  tempNifty = double.parse(last.toStringAsFixed(2));
                  tempNiftyChange = double.parse((last - prevClose).toStringAsFixed(2));
                  gotData = true;
                }
              }
            }
          }
        } catch (e) {
          print("Pre-market summary fallback failed: $e");
        }

        // Nifty PCR for more accurate underlying value
        try {
          final niftyPcrResponse = fallbackResults[1];
          if (niftyPcrResponse.statusCode == 200) {
            final body = await DataRepository.parseJsonMap(niftyPcrResponse.body);
            final pcrData = body['data'];
            if (pcrData != null) {
              final uv = (pcrData['underlyingValue'] ?? 0).toDouble();
              if (uv > 0) {
                tempNifty = double.parse(uv.toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        } catch (e) {
          print("Nifty PCR fallback failed: $e");
        }

        // BankNifty PCR
        try {
          final bankNiftyPcrResponse = fallbackResults[2];
          if (bankNiftyPcrResponse.statusCode == 200) {
            final body = await DataRepository.parseJsonMap(bankNiftyPcrResponse.body);
            final pcrData = body['data'];
            if (pcrData != null) {
              final uv = (pcrData['underlyingValue'] ?? 0).toDouble();
              if (uv > 0) {
                tempBankNifty = double.parse(uv.toStringAsFixed(2));
                gotData = true;
              }
            }
          }
        } catch (e) {
          print("BankNifty PCR fallback failed: $e");
        }
      }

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
        }
      });
    }
  }

  void retryConnection() {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    _fetchInitialData();
    connectWebSocket();
  }

  Future<void> connectWebSocket() async {
    if (_isConnecting || _isConnected) return;

    try {
      _isConnecting = true;

      await _channelSubscription?.cancel();
      await channel?.sink.close();

      final uri = Uri(
        scheme: 'wss',
        host: Uri.parse(url).host,
        path: '/ws/indices',
      );

      final ws = await WebSocket.connect(
        uri.toString(),
        headers: {
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      _isConnected = true;
      _isConnecting = false;
      _reconnectAttempts = 0; // reset backoff on successful connection

      channel = IOWebSocketChannel(ws);

      _channelSubscription = channel!.stream.listen(
            (message) {
          try {
            final decoded = json.decode(message);
            if (decoded['type'] == "indices_snapshot") {
              final data = decoded['data'] as List<dynamic>;

              double tempNifty = nifty;
              double tempNiftyChange = niftyChange;
              double tempBankNifty = bankNifty;
              double tempBankNiftyChange = bankNiftyChange;
              double tempSensex = sensex;
              double tempSensexChange = sensexChange;

              Map<String, Map<String, double>> tempOther = {};

              for (var item in data) {
                final instrument = item['instrument'] ?? '';
                final cmp = (item['cmp'] != null)
                    ? double.parse((item['cmp'] as num).toStringAsFixed(2))
                    : 0.0;
                final prevClose = (item['prev_close'] != null)
                    ? double.parse((item['prev_close'] as num).toStringAsFixed(2))
                    : cmp;
                final change = cmp - prevClose;

                final upper = instrument.toUpperCase();
                if (upper == "SENSEX" || upper == "BSE_SENSEX") {
                  print("[MarketData WS] Sensex raw: instrument=$instrument cmp=${item['cmp']} prev_close=${item['prev_close']} computed_change=$change");
                }
                if (upper == "NIFTY_50" || upper == "NIFTY") {
                  // Prefer NIFTY_50 over NIFTY (more precise)
                  if (upper == "NIFTY_50" || tempNifty == 0) {
                    tempNifty = cmp;
                    tempNiftyChange = change;
                  }
                } else if (upper == "NIFTY_BANK" || upper == "BANKNIFTY") {
                  if (upper == "NIFTY_BANK" || tempBankNifty == 0) {
                    tempBankNifty = cmp;
                    tempBankNiftyChange = change;
                  }
                } else if (upper == "SENSEX" || upper == "BSE_SENSEX") {
                  tempSensex = cmp;
                  tempSensexChange = change;
                } else if (upper == "NIFTY_FIN_SERVICE") {
                  // Known index — put in otherIndices for the sheet
                  tempOther[instrument] = {"cmp": cmp, "change": change};
                } else {
                  tempOther[instrument] = {
                    "cmp": cmp,
                    "change": change,
                  };
                }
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
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
      Future.delayed(_reconnectDelay(), () {
        if (mounted) connectWebSocket();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _uiUpdateTimer?.cancel();
    _httpFallbackTimer?.cancel();
    _closeWs();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    // Merge Sensex into otherIndices so it appears in the "Other Indices" sheet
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
