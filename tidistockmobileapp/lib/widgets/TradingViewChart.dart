import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class TradingViewUrlChart extends StatelessWidget {
  final String symbol;
  final String exchange;

  const TradingViewUrlChart({
    super.key,
    required this.symbol,
    this.exchange = 'NSE',
  });

  @override
  Widget build(BuildContext context) {
    // Build TradingView URL dynamically — strip .NS/.BO suffix and normalize
    final cleanSymbol = symbol
        .replaceAll(RegExp(r'\.(NS|BO)$'), '')
        .replaceAll(' ', '_');
    final encodedSymbol = Uri.encodeComponent("$exchange:$cleanSymbol");
    final url = "https://www.tradingview.com/chart/?symbol=$encodedSymbol";

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(Uri.parse(url));

    return Scaffold(
      body: SafeArea(
        child: SizedBox.expand(
          child: WebViewWidget(controller: controller),
        ),
      ),
    );
  }
}
