import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/models/portfolio_stock.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import 'package:tidistockmobileapp/mixins/ScreenProtectionMixin.dart';

import 'OrderReviewPage.dart';

class InvestmentModal extends StatefulWidget {
  final ModelPortfolio portfolio;
  final String email;
  final String? brokerName;

  /// When true, only allows saving the subscription amount (no order review).
  /// Used from Rebalance page's "Update Subscription Amount" button.
  final bool updateAmountOnly;

  const InvestmentModal({
    super.key,
    required this.portfolio,
    required this.email,
    this.brokerName,
    this.updateAmountOnly = false,
  });

  @override
  State<InvestmentModal> createState() => _InvestmentModalState();
}

class _InvestmentModalState extends State<InvestmentModal>
    with ScreenProtectionMixin {
  final TextEditingController _amountController = TextEditingController();
  final _currencyFormat = NumberFormat('#,##,###');
  List<_AllocationItem> allocations = [];
  String? errorMessage;

  // Modify Investment state (matching prod ModifyInvestmentModal.js)
  double? _currentInvestment; // fetched from subscription-raw-amount API
  bool _loadingCurrentAmount = true;
  String _investMode = 'topup'; // 'topup' or 'full'

  @override
  void initState() {
    super.initState();
    _fetchCurrentInvestment();
    _amountController.addListener(_calculateAllocation);
  }

  /// Fetch current investment amount from subscription-raw-amount API
  /// (matching prod ModifyInvestmentModal.js getSubscriptionData)
  Future<void> _fetchCurrentInvestment() async {
    try {
      final resp = await AqApiService.instance.getSubscriptionRawAmount(
        email: widget.email,
        modelName: widget.portfolio.modelName,
      );
      if (resp.statusCode == 200 && mounted) {
        final data = await compute(_parseJson, resp.body);
        final subData = data['data'];
        if (subData != null) {
          final rawAmounts =
              subData['subscription_amount_raw'] ??
              subData['subscriptionAmountRaw'] ??
              [];
          if (rawAmounts is List && rawAmounts.isNotEmpty) {
            // Get latest by dateTime (matching prod getLatestAmount)
            double? latestAmount;
            DateTime? latestDate;
            for (final entry in rawAmounts) {
              if (entry is Map) {
                final amt = (entry['amount'] is num)
                    ? (entry['amount'] as num).toDouble()
                    : double.tryParse(entry['amount']?.toString() ?? '');
                final dt = DateTime.tryParse(
                  entry['dateTime']?.toString() ?? '',
                );
                if (amt != null &&
                    (latestDate == null ||
                        (dt != null && dt.isAfter(latestDate)))) {
                  latestAmount = amt;
                  latestDate = dt;
                }
              }
            }
            _currentInvestment = latestAmount;
          }
        }
      }
    } catch (e) {
      debugPrint('[InvestmentModal] fetchCurrentInvestment error: $e');
    }
    if (mounted) {
      setState(() => _loadingCurrentAmount = false);
      // Set default amount
      if (_currentInvestment != null && _currentInvestment! > 0) {
        // Existing subscriber — leave input empty for top-up amount
        _amountController.text = '';
      } else {
        // New subscriber — prefill with recommended amount
        final latestRebalance = widget.portfolio.rebalanceHistory.isNotEmpty
            ? widget.portfolio.rebalanceHistory.last
            : null;
        final recommendedAmount = latestRebalance?.totalInvestmentValue;
        final defaultAmount =
            (recommendedAmount != null && recommendedAmount > 0)
            ? recommendedAmount.ceil()
            : widget.portfolio.minInvestment;
        _amountController.text = defaultAmount.toString();
      }
      _calculateAllocation();
    }
  }

  static Map<String, dynamic> _parseJson(String body) {
    return Map<String, dynamic>.from(const JsonCodec().decode(body) as Map);
  }

  /// The effective total amount sent to the backend (matching prod totalAmount)
  double get _effectiveTotal {
    final entered =
        double.tryParse(_amountController.text.replaceAll(',', '')) ?? 0;
    if (_investMode == 'topup') {
      return (_currentInvestment ?? 0) + entered;
    }
    return entered;
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _calculateAllocation() {
    final entered = double.tryParse(_amountController.text.replaceAll(',', ''));
    if (entered == null || entered <= 0) {
      setState(() {
        allocations = [];
        errorMessage = null;
      });
      return;
    }

    final amount = _effectiveTotal;
    if (amount < widget.portfolio.minInvestment) {
      setState(() {
        errorMessage =
            "Total must be at least \u20B9${_currencyFormat.format(widget.portfolio.minInvestment)}";
        allocations = [];
      });
      return;
    }

    if (widget.portfolio.maxNetWorth != null &&
        amount > widget.portfolio.maxNetWorth!) {
      setState(() {
        errorMessage =
            "Maximum investment: \u20B9${_currencyFormat.format(widget.portfolio.maxNetWorth!)}";
        allocations = [];
      });
      return;
    }

    // In modify mode, skip allocation preview — just validate amount
    if (_isModifyMode) {
      setState(() {
        errorMessage = null;
        allocations = [];
      });
      return;
    }

    final stocks = widget.portfolio.stocks;
    if (stocks.isEmpty) {
      setState(() {
        errorMessage =
            null; // Not an error — stocks may not be loaded for subscribed portfolios
        allocations = [];
      });
      return;
    }

    final totalWeight = stocks.fold(0.0, (sum, s) => sum + s.weight);
    if (totalWeight <= 0) return;

    final items = <_AllocationItem>[];

    for (final stock in stocks) {
      final weightPct = stock.weight / totalWeight;
      final allocatedAmt = amount * weightPct;
      final price = stock.price ?? 0;
      final qty = price > 0 ? (allocatedAmt / price).floor() : 0;
      final estCost = qty * price;

      items.add(
        _AllocationItem(
          stock: stock,
          weightPercent: weightPct * 100,
          allocatedAmount: allocatedAmt,
          estimatedQty: qty,
          estimatedPrice: price,
          estimatedCost: estCost,
        ),
      );
    }

    setState(() {
      allocations = items;
      errorMessage = null;
    });
  }

  double get _totalEstimatedCost =>
      allocations.fold(0.0, (sum, a) => sum + a.estimatedCost);

  int get _totalStocksWithQty =>
      allocations.where((a) => a.estimatedQty > 0).length;

  void _proceedToReview() async {
    final validAllocations = allocations
        .where((a) => a.estimatedQty > 0)
        .toList();
    if (validAllocations.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("No stocks can be purchased with this amount."),
        ),
      );
      return;
    }

    // Save subscription amount to backend (matching web app's insert-user-doc call).
    // This is critical: without it, /rebalance/calculate can't compute quantities
    // and re-rebalance won't know the user's investment amount.
    // Use effectiveTotal (topup adds to current, full replaces) — matching prod.
    final investmentAmount = _effectiveTotal;
    try {
      final modelId = widget.portfolio.rebalanceHistory.isNotEmpty
          ? widget.portfolio.rebalanceHistory.last.modelId
          : widget.portfolio.id;
      await AqApiService.instance.insertUserDoc(
        email: widget.email,
        model: widget.portfolio.modelName,
        advisor: widget.portfolio.advisor,
        broker: widget.brokerName ?? 'DummyBroker',
        modelId: modelId,
        subscriptionAmountRaw: [
          {
            'amount': investmentAmount,
            'dateTime': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      );
      debugPrint(
        '[InvestmentModal] Saved subscription amount: $investmentAmount',
      );
    } catch (e) {
      debugPrint('[InvestmentModal] insertUserDoc failed (non-fatal): $e');
    }

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderReviewPage(
          portfolio: widget.portfolio,
          email: widget.email,
          brokerName: widget.brokerName,
          allocations: validAllocations
              .map(
                (a) => {
                  'symbol': a.stock.symbol,
                  'exchange': a.stock.exchange ?? 'NSE',
                  'quantity': a.estimatedQty,
                  'price': a.estimatedPrice,
                  'transactionType': 'BUY',
                  'productType': 'CNC',
                  'orderType': 'MARKET',
                  'weight': a.weightPercent,
                },
              )
              .toList(),
          totalAmount: _totalEstimatedCost,
        ),
      ),
    );
  }

  String? _responseMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return (decoded['message'] ?? decoded['error'])?.toString();
      }
    } catch (_) {}
    return null;
  }

  bool get _isModifyMode =>
      _currentInvestment != null && _currentInvestment! > 0;

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: _isModifyMode
          ? "Modify Investment"
          : widget.updateAmountOnly
          ? "Update Amount"
          : "Invest",
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              children: [
                // Portfolio name
                Text(
                  widget.portfolio.modelName,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "Min: \u20B9${_currencyFormat.format(widget.portfolio.minInvestment)}",
                  style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 16),

                if (_loadingCurrentAmount)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else if (_isModifyMode) ...[
                  // ── Modify Investment Mode (matching prod ModifyInvestmentModal.js) ──
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Current investment
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.green.shade200),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Current Investment",
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              Text(
                                "\u20B9${_currencyFormat.format(_currentInvestment!.round())}",
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.green.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Explanation text (matching prod)
                        Text(
                          _investMode == 'topup'
                              ? "Enter the additional amount you'd like to invest on top of your existing ₹${_currencyFormat.format(_currentInvestment!.round())}."
                              : "Enter the total amount you want allocated to this portfolio (replaces existing amount).",
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade600,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Top-up vs Full Amount toggle
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _investMode = 'topup';
                                  _calculateAllocation();
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _investMode == 'topup'
                                        ? Colors.blue.shade600
                                        : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    "Top Up",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: _investMode == 'topup'
                                          ? Colors.white
                                          : Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _investMode = 'full';
                                  _calculateAllocation();
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _investMode == 'full'
                                        ? Colors.blue.shade600
                                        : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    "Full Amount",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: _investMode == 'full'
                                          ? Colors.white
                                          : Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Amount input
                        TextField(
                          controller: _amountController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            prefixText: "\u20B9 ",
                            prefixStyle: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                            hintText: _investMode == 'topup'
                                ? "Enter top-up amount"
                                : "Enter total amount",
                            hintStyle: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: Colors.grey.shade400,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Quick amount buttons
                        Row(
                          children: [25000, 50000, 100000, 500000]
                              .map(
                                (amt) => Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    child: OutlinedButton(
                                      onPressed: () => _amountController.text =
                                          amt.toString(),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        "${amt >= 100000 ? '${amt ~/ 100000}L' : '${amt ~/ 1000}K'}",
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),

                        // Total after top-up
                        if (_investMode == 'topup' &&
                            _amountController.text.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "Total after Top-up",
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                                Text(
                                  "\u20B9${_currencyFormat.format(_effectiveTotal.round())}",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.blue.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 16,
                            color: Colors.red.shade400,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              errorMessage!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.red.shade400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  // Min/Max info
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: Colors.grey.shade500,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Min investment: \u20B9${_currencyFormat.format(widget.portfolio.minInvestment)}"
                            "${widget.portfolio.maxNetWorth != null ? '  |  Max: \u20B9${_currencyFormat.format(widget.portfolio.maxNetWorth!)}' : ''}",
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // ── New Subscriber Mode (original flow) ──
                  _amountInput(),
                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        errorMessage!,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.red.shade400,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),

                  // Allocation preview
                  if (allocations.isNotEmpty) ...[
                    _allocationSummary(),
                    const SizedBox(height: 16),
                    _allocationTable(),
                  ],
                ],
              ],
            ),
          ),
          _bottomCta(),
        ],
      ),
    );
  }

  Widget _amountInput() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Investment Amount",
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amountController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              prefixText: "\u20B9 ",
              prefixStyle: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Quick amount buttons
          Row(
            children: [25000, 50000, 100000, 500000]
                .map(
                  (amt) => Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: OutlinedButton(
                        onPressed: () =>
                            _amountController.text = amt.toString(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          "${amt >= 100000 ? '${amt ~/ 100000}L' : '${amt ~/ 1000}K'}",
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _allocationSummary() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _summaryItem(
            "Est. Cost",
            "\u20B9${_currencyFormat.format(_totalEstimatedCost.round())}",
          ),
          Container(width: 1, height: 30, color: Colors.blue.shade200),
          _summaryItem(
            "Stocks",
            "$_totalStocksWithQty / ${allocations.length}",
          ),
          Container(width: 1, height: 30, color: Colors.blue.shade200),
          _summaryItem(
            "Unused",
            "\u20B9${_currencyFormat.format((double.tryParse(_amountController.text) ?? 0) - _totalEstimatedCost > 0 ? ((double.tryParse(_amountController.text) ?? 0) - _totalEstimatedCost).round() : 0)}",
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _allocationTable() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Allocation Preview",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          // Header
          Row(
            children: const [
              Expanded(
                flex: 3,
                child: Text(
                  "Stock",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  "Wt%",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                flex: 1,
                child: Text(
                  "Qty",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  "Est. Cost",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          ...allocations.map(
            (a) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      a.stock.symbol,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: a.estimatedQty > 0
                            ? Colors.black87
                            : Colors.grey.shade400,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      "${a.weightPercent.toStringAsFixed(1)}%",
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Text(
                      "${a.estimatedQty}",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: a.estimatedQty > 0
                            ? Colors.black87
                            : Colors.red.shade300,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      a.estimatedQty > 0
                          ? "\u20B9${_currencyFormat.format(a.estimatedCost.round())}"
                          : "—",
                      style: TextStyle(
                        fontSize: 13,
                        color: a.estimatedQty > 0
                            ? Colors.black87
                            : Colors.grey.shade400,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Save subscription amount (update-amount-only mode) and pop back.
  Future<void> _saveSubscriptionAmount() async {
    final investmentAmount =
        double.tryParse(_amountController.text.replaceAll(',', '')) ?? 0;
    if (investmentAmount < widget.portfolio.minInvestment) return;

    try {
      final modelId = widget.portfolio.rebalanceHistory.isNotEmpty
          ? widget.portfolio.rebalanceHistory.last.modelId
          : widget.portfolio.id;
      final response = await AqApiService.instance.insertUserDoc(
        email: widget.email,
        model: widget.portfolio.modelName,
        advisor: widget.portfolio.advisor,
        broker: widget.brokerName ?? 'DummyBroker',
        modelId: modelId,
        subscriptionAmountRaw: [
          {
            'amount': investmentAmount,
            'dateTime': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message =
            _responseMessage(response.body) ??
            'Unable to update the investment amount.';
        throw Exception(message);
      }

      try {
        await AqApiService.instance.resetExecutionToExecute(
          email: widget.email,
          modelName: widget.portfolio.modelName,
          advisor: widget.portfolio.advisor,
          broker: widget.brokerName ?? 'DummyBroker',
        );
      } catch (e) {
        debugPrint(
          '[InvestmentModal] reset after amount-only update failed: $e',
        );
      }
      CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
      CacheService.instance.invalidateByPrefix(
        'aq/subscription-raw:${widget.email}:${widget.portfolio.modelName}',
      );
      CacheService.instance.invalidateByPrefix(
        'aq/rebalance-status:${widget.email}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Investment amount set to \u20B9${_currencyFormat.format(investmentAmount.round())}",
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Failed to update: $e"),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  /// Save updated subscription amount (modify mode) and pop back.
  /// Matching prod ModifyInvestmentModal.js handleRebalanceConfirm.
  Future<void> _confirmModifyAllocation() async {
    final investmentAmount = _effectiveTotal;
    if (investmentAmount < widget.portfolio.minInvestment) return;

    debugPrint(
      '[InvestmentModal] _confirmModifyAllocation: mode=$_investMode, '
      'current=$_currentInvestment, entered=${_amountController.text}, '
      'effective=$investmentAmount, broker=${widget.brokerName}',
    );

    try {
      final modelId = widget.portfolio.rebalanceHistory.isNotEmpty
          ? widget.portfolio.rebalanceHistory.last.modelId
          : widget.portfolio.id;
      final brokerName = widget.brokerName ?? 'DummyBroker';
      final response = await AqApiService.instance.insertUserDoc(
        email: widget.email,
        model: widget.portfolio.modelName,
        advisor: widget.portfolio.advisor,
        broker: brokerName,
        modelId: modelId,
        subscriptionAmountRaw: [
          {
            'amount': investmentAmount,
            'dateTime': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message =
            _responseMessage(response.body) ??
            'Unable to update the investment amount.';
        throw Exception(message);
      }

      // Reset subscriberExecution status to 'toExecute' so the next
      // RebalanceReviewPage opens in "execute" mode instead of "already
      // aligned". Web ModifyInvestmentModal.js skips this because its
      // rebalance card unconditionally re-calculates on open, which
      // resets status server-side. On mobile, RebalanceReviewPage._initRebalance
      // fetches status FIRST and bails out early when `_alreadyExecuted`
      // is true — so calculate never runs and modify-investment becomes
      // a no-op (Bugs-Prod #15). Explicit reset here keeps the mobile flow
      // unblocked without depending on the backend calculate round-trip.
      try {
        await AqApiService.instance.resetExecutionToExecute(
          email: widget.email,
          modelName: widget.portfolio.modelName,
          advisor: widget.portfolio.advisor,
          broker: brokerName,
        );
        debugPrint(
          '[InvestmentModal] reset subscriberExecution → toExecute for broker=$brokerName',
        );
      } catch (e) {
        debugPrint(
          '[InvestmentModal] resetExecutionToExecute failed (non-fatal): $e',
        );
      }

      // Invalidate subscription and rebalance-status caches so the detail
      // page and the rebalance review page both read the fresh amount + status.
      CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
      CacheService.instance.invalidateByPrefix(
        'aq/subscription-raw:${widget.email}:${widget.portfolio.modelName}',
      );
      CacheService.instance.invalidateByPrefix(
        'aq/rebalance-status:${widget.email}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Investment updated to \u20B9${_currencyFormat.format(investmentAmount.round())}",
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Failed to update: $e"),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Widget _bottomCta() {
    if (_isModifyMode) {
      // Modify mode: simple "Confirm Allocation" button
      final entered =
          double.tryParse(_amountController.text.replaceAll(',', '')) ?? 0;
      final total = _effectiveTotal;
      final isValid =
          entered > 0 &&
          total >= widget.portfolio.minInvestment &&
          (widget.portfolio.maxNetWorth == null ||
              total <= widget.portfolio.maxNetWorth!);
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 10,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 50),
              child: ElevatedButton(
              onPressed: isValid ? _confirmModifyAllocation : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue.shade700,
                disabledBackgroundColor: Colors.grey.shade300,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: const Text(
                "Confirm Allocation",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Update-amount-only mode: just save the subscription amount and go back
    if (widget.updateAmountOnly) {
      final entered =
          double.tryParse(_amountController.text.replaceAll(',', '')) ?? 0;
      final isValid =
          entered > 0 &&
          entered >= widget.portfolio.minInvestment &&
          (widget.portfolio.maxNetWorth == null ||
              entered <= widget.portfolio.maxNetWorth!) &&
          errorMessage == null;
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 10,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 50),
              child: ElevatedButton(
              onPressed: isValid ? _saveSubscriptionAmount : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade700,
                disabledBackgroundColor: Colors.grey.shade300,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: const Text(
                "Save Investment Amount",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // New subscriber mode: "Review & Invest"
    final hasValid = allocations.any((a) => a.estimatedQty > 0);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 50),
              child: ElevatedButton(
            onPressed: hasValid && errorMessage == null
                ? _proceedToReview
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1A237E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: const Text(
              "Review & Invest",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AllocationItem {
  final PortfolioStock stock;
  final double weightPercent;
  final double allocatedAmount;
  final int estimatedQty;
  final double estimatedPrice;
  final double estimatedCost;

  _AllocationItem({
    required this.stock,
    required this.weightPercent,
    required this.allocatedAmount,
    required this.estimatedQty,
    required this.estimatedPrice,
    required this.estimatedCost,
  });
}
