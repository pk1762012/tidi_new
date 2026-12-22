import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../market/StockChartPage.dart';

class MarketIndexBar extends StatefulWidget {
  final double nifty;
  final double niftyChange;
  final double bankNifty;
  final double bankNiftyChange;
  final double sensex;
  final double sensexChange;
  final Map<String, Map<String, double>> otherIndices;
  final bool isLoading;
  final bool hasError;
  final VoidCallback? onRetry;

  /// Kyzen-style strip of see-through cards for a dark/gradient header.
  final bool strip;

  const MarketIndexBar({
    super.key,
    required this.nifty,
    required this.niftyChange,
    required this.bankNifty,
    required this.bankNiftyChange,
    this.sensex = 0,
    this.sensexChange = 0,
    required this.otherIndices,
    this.isLoading = false,
    this.hasError = false,
    this.onRetry,
    this.strip = false,
  });

  @override
  State<MarketIndexBar> createState() => _MarketIndexBarState();
}

class _MarketIndexBarState extends State<MarketIndexBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
      lowerBound: 0.3,
      upperBound: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant MarketIndexBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nifty != widget.nifty || oldWidget.bankNifty != widget.bankNifty || oldWidget.sensex != widget.sensex) {
      if (!_controller.isAnimating) {
        _controller.forward().then((_) {
          if (mounted) _controller.reverse();
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _getChangeColor(double change) {
    if (change > 0) return Colors.green.shade800;
    if (change < 0) return Colors.red.shade800;
    return Colors.grey;
  }

  void _openTradingView(String symbol, {String exchange = 'NSE'}) {
    HapticFeedback.selectionClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockChartPage(symbol: symbol, exchange: exchange),
      ),
    );
  }

  // ================= Bottom Sheet for Other Indices =================
  void _openOtherIndicesSheet() {
    HapticFeedback.selectionClick();
    showAppSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (context, scrollController) {
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.18),
                      blurRadius: 30,
                      offset: const Offset(0, -10),
                    ),
                  ],
                ),
                child: Column(
                  children: [

                    // ───────── DRAG HANDLE + TITLE ─────────
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 12),
                      child: Column(
                        children: [
                          Container(
                            width: 42,
                            height: 5,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.grey.shade400,
                                  Colors.grey.shade300,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            "Other Indices",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ───────── COLUMN HINT ROW (NEW) ─────────

                    const Divider(height: 1),

                    // ───────── LIST ─────────
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        physics: const BouncingScrollPhysics(),
                        itemCount: widget.otherIndices.length,
                        separatorBuilder: (_, __) =>
                        const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final key =
                          widget.otherIndices.keys.elementAt(index);
                          final displayKey =
                          key.replaceAll('_', ' ');
                          final value =
                          widget.otherIndices[key]!;

                          return TweenAnimationBuilder<double>(
                            duration:
                            Duration(milliseconds: 250 + (index * 40)),
                            tween: Tween(begin: 0.94, end: 1),
                            curve: Curves.easeOut,
                            builder: (context, scale, child) {
                              return Opacity(
                                opacity: scale,
                                child: Transform.scale(
                                  scale: scale,
                                  child: child,
                                ),
                              );
                            },
                            child: _buildOtherIndexCard(
                              title: displayKey,
                              value: value['cmp']!,
                              change: value['change']!,
                              symbol: key,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLoadingState() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildSkeletonCard(),
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          _buildSkeletonCard(),
        ],
      ),
    );
  }

  Widget _buildSkeletonCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 70,
          height: 12,
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: 100,
          height: 20,
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 7),
        Container(
          width: 90,
          height: 16,
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.grey.shade400, size: 28),
          const SizedBox(height: 8),
          Text(
            "Unable to load market data",
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: TextButton.icon(
              onPressed: widget.onRetry,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text("Retry", style: TextStyle(fontSize: 13)),
              style: TextButton.styleFrom(
                foregroundColor: Colors.black87,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool showData = !widget.isLoading && !widget.hasError;
    if (widget.strip) return _buildStrip(showData);

    return Column(
      children: [
        // ================= Top Nifty / BankNifty Bar =================
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: showData ? () => _openTradingView("NIFTY") : null,
                child: _buildIndexCard(
                  title: "NIFTY 50",
                  value: widget.nifty,
                  change: widget.niftyChange,
                  loading: !showData && widget.nifty == 0,
                ),
              ),
              FadeTransition(
                opacity: _controller,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black,
                  ),
                ),
              ),
              InkWell(
                onTap: showData ? () => _openTradingView("BANKNIFTY") : null,
                child: _buildIndexCard(
                  title: "BANK NIFTY",
                  value: widget.bankNifty,
                  change: widget.bankNiftyChange,
                  loading: !showData && widget.bankNifty == 0,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),
        // ================= Other Indices Trigger =================
        if (widget.otherIndices.isNotEmpty)
          GestureDetector(
            onTap: _openOtherIndicesSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 26,
                  ),
                  SizedBox(width: 3),
                  Text(
                    "Other Indices",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ================= Header strip (on the blue home header) =================
  Widget _buildStrip(bool showData) {
    final cards = <(String, String, double, double)>[
      ('Nifty 50', 'NIFTY', widget.nifty, widget.niftyChange),
      ('Bank Nifty', 'BANKNIFTY', widget.bankNifty, widget.bankNiftyChange),
      if (widget.sensex > 0) ('Sensex', 'SENSEX', widget.sensex, widget.sensexChange),
      for (final e in widget.otherIndices.entries)
        if (e.key != 'SENSEX') (e.key, e.key, e.value['cmp'] ?? 0, e.value['change'] ?? 0),
    ];
    // Original TIDI look (white cards, black figures, tinted change pill),
    // laid out left to right so every index is one swipe away.
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final c = cards[i];
          final loading = c.$3 == 0;
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: showData && !loading ? () => _openTradingView(c.$2) : null,
            child: Container(
              width: 158,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: const [
                  BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4)),
                ],
              ),
              child: _buildIndexCard(
                title: c.$1.toUpperCase(),
                value: c.$3,
                change: c.$4,
                loading: loading,
              ),
            ),
          );
        },
      ),
    );
  }

  // ================= Nifty / Bank Nifty Card =================
  Widget _buildIndexCard({
    required String title,
    required double value,
    required double change,
    bool loading = false,
  }) {
    final percentageChange =
    (value - change != 0) ? (change / (value - change)) * 100 : 0;
    final changeColor = _getChangeColor(change);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: Colors.black,
          ),
        ),
        const SizedBox(height: 6),
        // Show "Loading..." when data hasn't arrived (matching rgx_app)
        loading
            ? Text(
                'Loading...',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.grey.shade400,
                ),
              )
            : Text(
                value.toStringAsFixed(2),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
        const SizedBox(height: 5),
        // Hide change row while loading (matching rgx_app)
        if (!loading)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: changeColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${change >= 0 ? '+' : ''}${change.toStringAsFixed(2)} '
                  '(${percentageChange.toStringAsFixed(2)}%)',
              style: TextStyle(
                color: changeColor,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        if (loading)
          const SizedBox(height: 20), // reserve space for change row
      ],
    );
  }

  Widget _buildOtherIndexCard({
    required String title,
    required double value,
    required double change,
    required String symbol,
  }) {
    final double previous = value - change;
    final double percentageChange =
    previous != 0 ? (change / previous) * 100 : 0;

    final Color changeColor = _getChangeColor(change);
    final bool isPositive = change >= 0;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openTradingView(symbol,
            exchange: symbol.toUpperCase().contains('SENSEX') ? 'BSE' : 'NSE'),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [

              // ───── LEFT : INDEX NAME ─────
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
              ),

              const SizedBox(width: 12),

              // ───── RIGHT : PRICE + CHANGE ─────
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [

                  // PRICE
                  Text(
                    value.toStringAsFixed(2),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),

                  const SizedBox(height: 4),

                  // CHANGE
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPositive
                            ? Icons.arrow_drop_up
                            : Icons.arrow_drop_down,
                        size: 20,
                        color: changeColor,
                      ),
                      Text(
                        "${isPositive ? '+' : ''}${change.toStringAsFixed(2)} "
                            "(${percentageChange.toStringAsFixed(2)}%)",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: changeColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }




}
