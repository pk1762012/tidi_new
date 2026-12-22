import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';

/// True when a broker rejection says the scrip is under the exchange's
/// cautionary listing. Angel One refuses these over its API but accepts them
/// in its own app, so the only way through is a manual placement.
///
/// Same rule as Alphab2bapp `isCautionaryListingMessage`
/// (src/utils/rebalanceHelpers.js): both words must appear.
bool isCautionaryListingText(String? message) {
  final text = (message ?? '').toLowerCase();
  return text.contains('cautionary') && text.contains('listing');
}

/// Asks the customer what they actually bought/sold in the broker app and
/// records it (`PUT /manual-placement`). Returns true only when the server
/// confirmed the record.
///
/// The quantity is capped at [plannedQty]: this records an order the customer
/// already placed for this leg, it is not a way to change the advice. The
/// average price is required because it becomes the holding's cost basis.
Future<bool> showManualPlacementSheet({
  required BuildContext context,
  required String email,
  required String modelId,
  required String modelName,
  required String broker,
  required String symbol,
  required String exchange,
  required String side,
  required int plannedQty,
  double? suggestedPrice,
}) async {
  final recorded = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ManualPlacementSheet(
      email: email,
      modelId: modelId,
      modelName: modelName,
      broker: broker,
      symbol: symbol,
      exchange: exchange,
      side: side.toUpperCase(),
      plannedQty: plannedQty,
      suggestedPrice: suggestedPrice,
    ),
  );
  return recorded == true;
}

class _ManualPlacementSheet extends StatefulWidget {
  final String email;
  final String modelId;
  final String modelName;
  final String broker;
  final String symbol;
  final String exchange;
  final String side;
  final int plannedQty;
  final double? suggestedPrice;

  const _ManualPlacementSheet({
    required this.email,
    required this.modelId,
    required this.modelName,
    required this.broker,
    required this.symbol,
    required this.exchange,
    required this.side,
    required this.plannedQty,
    this.suggestedPrice,
  });

  @override
  State<_ManualPlacementSheet> createState() => _ManualPlacementSheetState();
}

class _ManualPlacementSheetState extends State<_ManualPlacementSheet> {
  late final TextEditingController _qty;
  late final TextEditingController _price;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qty = TextEditingController(text: '${widget.plannedQty}');
    final price = widget.suggestedPrice;
    _price = TextEditingController(
      text: price != null && price > 0 ? price.toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qty.text.trim());
    final price = double.tryParse(_price.text.trim());
    if (qty == null || qty < 1 || qty > widget.plannedQty) {
      setState(
        () => _error =
            'Enter the shares you actually ${widget.side == 'SELL' ? 'sold' : 'bought'} '
            '(1 to ${widget.plannedQty}).',
      );
      return;
    }
    if (price == null || price <= 0) {
      setState(
        () => _error = 'Enter the average price shown in your broker app.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await AqApiService.instance
          .markRebalanceLegManuallyPlaced(
            userEmail: widget.email,
            modelId: widget.modelId,
            modelName: widget.modelName,
            userBroker: widget.broker,
            symbol: widget.symbol,
            exchange: widget.exchange,
            transactionType: widget.side,
            actualQty: qty,
            actualPrice: price,
          );
      if (!mounted) return;
      if (response.statusCode >= 200 && response.statusCode < 300) {
        Navigator.of(context).pop(true);
        return;
      }
      String message = 'Could not record this order. Please try again.';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && (body['message'] ?? '').toString().isNotEmpty) {
          message = body['message'].toString();
        }
      } catch (_) {}
      setState(() {
        _saving = false;
        _error = message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Network error. Nothing was recorded; please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final verb = widget.side == 'SELL' ? 'sold' : 'bought';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Mark ${widget.symbol} as placed',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1F2937),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Only do this after the ${widget.side} order shows as executed in '
                'your ${widget.broker} app. Enter what you actually $verb so your '
                'portfolio stays accurate.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade700,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qty,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Shares $verb',
                        helperText: 'Max ${widget.plannedQty}',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _price,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Average price (₹)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        backgroundColor: const Color(0xFF2E7D32),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Confirm placed',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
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
