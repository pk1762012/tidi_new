import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/svg.dart';

import '../components/home/profile/SubscriptionPlanScreen.dart';
import '../service/ApiService.dart';

class SubscriptionPromptDialog extends StatefulWidget {
  final BuildContext parentContext;
  final bool showPromoCode;

  const SubscriptionPromptDialog({super.key, required this.parentContext, this.showPromoCode = true});

  static Future<bool?> show(BuildContext parentContext, {bool showPromoCode = true}) {
    return showDialog<bool>(
      context: parentContext,
      barrierDismissible: true,
      builder: (BuildContext dialogContext) {
        return SubscriptionPromptDialog(parentContext: parentContext, showPromoCode: showPromoCode);
      },
    );
  }

  @override
  State<SubscriptionPromptDialog> createState() => _SubscriptionPromptDialogState();
}

class _SubscriptionPromptDialogState extends State<SubscriptionPromptDialog> {
  final TextEditingController _promoController = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _success;

  Future<void> _redeemCode() async {
    final code = _promoController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Please enter a promo code');
      return;
    }

    setState(() { _loading = true; _error = null; });

    try {
      final response = await ApiService().redeemPromoCode(code);
      final body = json.decode(response.body);

      if (response.statusCode == 200 && body['status'] == true) {
        final data = body['data'];
        const storage = FlutterSecureStorage();
        await storage.write(key: 'is_stock_analysis_trial_active', value: data['isStockAnalysisTrialActive']?.toString() ?? 'false');
        await storage.write(key: 'subscription_end_date', value: data['subscriptionEndDate']?.toString() ?? '');
        await storage.write(key: 'is_subscribed', value: data['isSubscribed']?.toString() ?? 'false');
        await storage.write(key: 'is_paid', value: data['isPaid']?.toString() ?? 'false');

        if (mounted) {
          setState(() { _loading = false; _success = 'Promo code applied! Search is now unlocked.'; });
          await Future.delayed(const Duration(milliseconds: 1200));
          if (mounted) Navigator.pop(context, true);
        }
      } else {
        setState(() { _loading = false; _error = body['message'] ?? 'Invalid promo code'; });
      }
    } catch (e) {
      setState(() { _loading = false; _error = 'Something went wrong. Please try again.'; });
    }
  }

  @override
  void dispose() {
    _promoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 2 / 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SvgPicture.asset(
                  'assets/images/tidi_join.svg',
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            Text(
              'Access to this feature is limited to TIDI Wealth members. Please join to continue.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),

            const SizedBox(height: 20),

            if (widget.showPromoCode) ...[
              // Promo code section
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _promoController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        hintText: "Enter promo code",
                        hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                        ),
                        isDense: true,
                      ),
                      style: const TextStyle(fontSize: 14, letterSpacing: 1.5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: ElevatedButton(
                      onPressed: _loading ? null : _redeemCode,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      child: _loading
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Apply', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                    ),
                  ),
                ],
              ),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),

              if (_success != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_success!, style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.w600)),
                ),

              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: Divider(color: Colors.grey.shade300)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text("or", style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                    ),
                    Expanded(child: Divider(color: Colors.grey.shade300)),
                  ],
                ),
              ),
            ],

            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                if (widget.parentContext.mounted) {
                  showSubscriptionBottomCurtain(widget.parentContext);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              child: const Text(
                'Join Now',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
