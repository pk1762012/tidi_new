import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';

import 'StockChartPage.dart';

/// Default ETF list — overridden by BEST_ETFS config from DB if available.
const List<Map<String, String>> _defaultEtfs = [
  {'symbol': 'NIFTYBEES', 'name': 'Nippon India ETF Nifty BeES', 'exchange': 'NSE'},
  {'symbol': 'JUNIORBEES', 'name': 'Nippon India ETF Nifty Next 50', 'exchange': 'NSE'},
  {'symbol': 'ITBEES', 'name': 'Nippon India ETF Nifty IT', 'exchange': 'NSE'},
  {'symbol': 'GOLDBEES', 'name': 'Nippon India ETF Gold BeES', 'exchange': 'NSE'},
  {'symbol': 'SILVERBEES', 'name': 'Nippon India Silver ETF', 'exchange': 'NSE'},
  {'symbol': 'AUTOBEES', 'name': 'Nippon India ETF Nifty Auto', 'exchange': 'NSE'},
  {'symbol': 'CPSEETF', 'name': 'Nippon India CPSE ETF', 'exchange': 'NSE'},
  {'symbol': 'CONSUMBEES', 'name': 'Nippon India ETF Consumption', 'exchange': 'NSE'},
  {'symbol': 'MODEFENCE', 'name': 'Motilal Oswal Nifty India Defence ETF', 'exchange': 'NSE'},
  {'symbol': 'MOREALTY', 'name': 'Motilal Oswal Nifty REITs & InvITs ETF', 'exchange': 'NSE'},
];

class BestEtfPage extends StatefulWidget {
  const BestEtfPage({super.key});

  @override
  State<BestEtfPage> createState() => _BestEtfPageState();
}

class _BestEtfPageState extends State<BestEtfPage> {
  final _storage = const FlutterSecureStorage();
  final _api = ApiService();

  List<Map<String, String>> _etfs = [];
  // symbol → {ltp, prev_close}
  Map<String, Map<String, double>> _prices = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadEtfs();
  }

  Future<void> _loadEtfs() async {
    // Try loading ETF list from DB config (stored by SplashScreen)
    final configJson = await _storage.read(key: 'BEST_ETFS');
    if (configJson != null && configJson.isNotEmpty) {
      try {
        final List<dynamic> parsed = jsonDecode(configJson);
        _etfs = parsed
            .map((e) => {
                  'symbol': (e['symbol'] ?? '') as String,
                  'name': (e['name'] ?? '') as String,
                  'exchange': (e['exchange'] ?? 'NSE') as String,
                })
            .where((e) => e['symbol']!.isNotEmpty)
            .toList();
      } catch (_) {
        _etfs = List.from(_defaultEtfs);
      }
    } else {
      _etfs = List.from(_defaultEtfs);
    }

    if (mounted) setState(() {});
    await _fetchPrices();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _fetchPrices() async {
    final futures = <Future>[];
    for (final etf in _etfs) {
      final symbol = etf['symbol']!;
      futures.add(_fetchSinglePrice(symbol));
    }
    await Future.wait(futures);
  }

  Future<void> _fetchSinglePrice(String symbol) async {
    // Try multiple symbol formats (.NS needed for Yahoo Finance lookup)
    for (final sym in ['$symbol.NS', symbol, '$symbol-EQ']) {
      try {
        final resp = await _api.getMarketQuote(sym);
        if (resp.statusCode == 200) {
          final body = jsonDecode(resp.body);
          final data = body['data'] ?? body;
          final ltp = (data['cmp'] ?? data['last'] ?? data['ltp'] ?? 0)
              .toDouble();
          final prevClose =
              (data['prev_close'] ?? data['previousClose'] ?? ltp).toDouble();
          if (ltp > 0) {
            _prices[symbol] = {'ltp': ltp, 'prev_close': prevClose};
            if (mounted) setState(() {});
            return;
          }
        }
      } catch (_) {}
    }
  }

  void _openChart(String symbol, {String exchange = 'NSE'}) {
    HapticFeedback.selectionClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockChartPage(symbol: symbol, exchange: exchange),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: const Text('Best ETFs',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _loading = true);
          _prices.clear();
          await _fetchPrices();
          if (mounted) setState(() => _loading = false);
        },
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          itemCount: _etfs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final etf = _etfs[index];
            final symbol = etf['symbol']!;
            final name = etf['name'] ?? symbol;
            final exchange = etf['exchange'] ?? 'NSE';
            final price = _prices[symbol];

            return _buildEtfCard(
              symbol: symbol,
              name: name,
              exchange: exchange,
              ltp: price?['ltp'],
              prevClose: price?['prev_close'],
              index: index,
            );
          },
        ),
      ),
    );
  }

  Widget _buildEtfCard({
    required String symbol,
    required String name,
    required String exchange,
    double? ltp,
    double? prevClose,
    required int index,
  }) {
    final hasPrice = ltp != null && ltp > 0;
    final change = hasPrice && prevClose != null ? ltp - prevClose : 0.0;
    final changePct =
        hasPrice && prevClose != null && prevClose > 0
            ? (change / prevClose) * 100
            : 0.0;
    final isPositive = change >= 0;
    final changeColor = change > 0
        ? Colors.green.shade700
        : change < 0
            ? Colors.red.shade700
            : Colors.grey;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: 1,
      shadowColor: Colors.black12,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openChart(symbol, exchange: exchange),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              // Rank badge
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFF2E7D32).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF2E7D32),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              // Symbol + Name
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      symbol,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Price + Change
              if (hasPrice)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '\u20B9${ltp.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: changeColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isPositive
                                ? Icons.arrow_drop_up
                                : Icons.arrow_drop_down,
                            size: 16,
                            color: changeColor,
                          ),
                          Text(
                            '${isPositive ? '+' : ''}${change.toStringAsFixed(2)} '
                            '(${changePct.toStringAsFixed(2)}%)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: changeColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else if (_loading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.grey.shade400,
                  ),
                )
              else
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
            ],
          ),
        ),
      ),
    );
  }
}
