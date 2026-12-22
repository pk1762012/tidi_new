// Scans tab: fundamental scans and the technical stock scanner together.
import 'package:flutter/material.dart';

import '../../../service/ApiService.dart';
import 'FundamentalScansScreen.dart';
import 'StockScanner.dart';

class ScansHub extends StatefulWidget {
  const ScansHub({super.key});

  @override
  State<ScansHub> createState() => _ScansHubState();
}

class _ScansHubState extends State<ScansHub> {
  int _tab = 0; // 0 fundamental, 1 technical
  List<dynamic>? _stocks;
  bool _loadingStocks = false;

  Future<void> _loadStocks() async {
    if (_stocks != null || _loadingStocks) return;
    setState(() => _loadingStocks = true);
    void take(dynamic data, {required bool fromCache}) {
      if (!mounted) return;
      final list = data is List ? data : const [];
      if (fromCache && list.isEmpty && (_stocks?.isNotEmpty ?? false)) return;
      setState(() {
        _stocks = list;
        _loadingStocks = false;
      });
    }

    try {
      await ApiService().getCachedFNOStockAnalysis(onData: take);
    } catch (_) {
      try {
        await ApiService().getCachedNifty50StockAnalysis(onData: take);
      } catch (_) {
        if (mounted) setState(() => _loadingStocks = false);
      }
    }
  }

  Widget _seg(String label, int index) {
    final active = _tab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _tab = index);
          if (index == 1) _loadStocks();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? Colors.black : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : const Color(0xFF374151))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(children: [
            _seg('Fundamental scans', 0),
            _seg('Technical scanner', 1),
          ]),
        ),
        Expanded(
          child: IndexedStack(
            index: _tab,
            children: [
              const FundamentalScansScreen(embedded: true),
              _stocks == null
                  ? const Center(child: CircularProgressIndicator())
                  : StockScanner(
                      key: ValueKey(_stocks!.length),
                      preloadedStocks: _stocks!,
                      embedded: true,
                    ),
            ],
          ),
        ),
      ],
    );
  }
}
