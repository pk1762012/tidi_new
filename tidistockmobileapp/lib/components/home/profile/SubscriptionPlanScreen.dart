import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import '../../../service/ApiService.dart';
import '../../../service/BriefingAudioController.dart';
import '../../../service/RazorPayService.dart';
import '../../mitc/MitcConsentSheet.dart';

void showSubscriptionBottomCurtain(
  BuildContext context, {
  String? prefilledCoupon,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => SubscriptionBottomCurtain(
      prefilledCoupon: prefilledCoupon,
    ),
  );
}

/// One purchasable membership tier, as returned by
/// `GET /api/user/subscription_prices`. The backend
/// (config/subscriptionTiers.ts) is the single source of truth: this screen
/// renders whatever tiers come back, so a price change or a new tier is a
/// backend-only change — no app build.
class SubscriptionTier {
  /// Enum value sent back on checkout, e.g. "MONTHLY", "QUARTERLY".
  final String type;

  /// Display label, e.g. "1 Month", "3 Months".
  final String label;

  /// Amount actually charged (INR).
  final num price;

  /// Struck-through "before" price (INR). 0/absent ⇒ no strike-through.
  final num mrp;

  /// Discount badge percentage, server-derived so it never drifts.
  final int discountPercent;

  const SubscriptionTier({
    required this.type,
    required this.label,
    required this.price,
    required this.mrp,
    required this.discountPercent,
  });

  factory SubscriptionTier.fromJson(Map<String, dynamic> j) {
    final num price = (j['price'] ?? 0) as num;
    final num mrp = (j['mrp'] ?? 0) as num;
    final dynamic pct = j['discountPercent'];
    return SubscriptionTier(
      type: (j['type'] ?? '').toString(),
      label: (j['label'] ?? '').toString(),
      price: price,
      mrp: mrp,
      discountPercent: pct is num ? pct.round() : 0,
    );
  }
}

/// Fallback used only if the prices endpoint is unreachable, so the sheet is
/// never blank. Kept in sync with the backend's current prices; the backend
/// response always wins when available.
const List<SubscriptionTier> _fallbackTiers = [
  SubscriptionTier(type: "MONTHLY", label: "1 Month", price: 250, mrp: 313, discountPercent: 20),
  SubscriptionTier(type: "QUARTERLY", label: "3 Months", price: 750, mrp: 938, discountPercent: 20),
  SubscriptionTier(type: "HALF_YEARLY", label: "6 Months", price: 1500, mrp: 1875, discountPercent: 20),
  SubscriptionTier(type: "YEARLY", label: "12 Months", price: 3000, mrp: 3750, discountPercent: 20),
];

class SubscriptionBottomCurtain extends StatefulWidget {
  final String? prefilledCoupon;

  const SubscriptionBottomCurtain({super.key, this.prefilledCoupon});

  @override
  State<SubscriptionBottomCurtain> createState() =>
      _SubscriptionBottomCurtainState();
}

class _SubscriptionBottomCurtainState extends State<SubscriptionBottomCurtain> {
  String selectedPlan = "";
  bool _loading = false;
  late final TextEditingController _couponController;
  bool _redeemingCoupon = false;
  String? _couponError;
  String? _couponSuccess;

  List<SubscriptionTier> _tiers = const [];
  bool _tiersLoading = true;

  late RazorpayService razorpayService;

  @override
  void initState() {
    super.initState();
    _couponController = TextEditingController(
      text: widget.prefilledCoupon?.trim() ?? '',
    );
    razorpayService = RazorpayService(
      onResult: (success) {
        // Service handles navigation on success and SnackBar on failure
        if (success) {
          BriefingAudioController.instance.refreshEntitlementAfterUpgrade();
        }
        if (mounted) {
          setState(() {
            _loading = false;
            if (!success) selectedPlan = "";
          });
        }
      },
    );
    _loadTiers();
  }

  Future<void> _loadTiers() async {
    try {
      final response = await ApiService().getSubscriptionPrices();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = json.decode(response.body);
        final list = (body['data']?['tiers'] as List?) ?? const [];
        final parsed = list
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionTier.fromJson)
            .where((t) => t.type.isNotEmpty && t.price > 0)
            .toList();
        if (parsed.isNotEmpty) {
          if (mounted) {
            setState(() {
              _tiers = parsed;
              _tiersLoading = false;
            });
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('[Subscription] prices fetch failed, using fallback: $e');
    }
    if (mounted) {
      setState(() {
        _tiers = _fallbackTiers;
        _tiersLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _couponController.dispose();
    // Do NOT dispose razorpayService here — listeners must survive
    // after the bottom sheet closes so Razorpay callbacks still fire.
    super.dispose();
  }

  Future<void> _applyCoupon() async {
    final code = _couponController.text.trim();
    if (code.isEmpty) {
      setState(() => _couponError = 'Enter a coupon or promo code');
      return;
    }
    setState(() {
      _redeemingCoupon = true;
      _couponError = null;
      _couponSuccess = null;
    });
    try {
      final response = await ApiService().redeemPromoCode(code);
      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body['status'] == true) {
        final data = body['data'];
        const storage = FlutterSecureStorage();
        await storage.write(
          key: 'is_stock_analysis_trial_active',
          value: data['isStockAnalysisTrialActive']?.toString() ?? 'false',
        );
        await storage.write(
          key: 'subscription_end_date',
          value: data['subscriptionEndDate']?.toString() ?? '',
        );
        await storage.write(
          key: 'is_subscribed',
          value: data['isSubscribed']?.toString() ?? 'false',
        );
        await storage.write(
          key: 'is_paid',
          value: data['isPaid']?.toString() ?? 'false',
        );
        await BriefingAudioController.instance.refreshEntitlementAfterUpgrade();
        if (mounted) {
          setState(() {
            _redeemingCoupon = false;
            _couponSuccess = 'Coupon $code applied successfully!';
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _redeemingCoupon = false;
            _couponError = body['message']?.toString() ?? 'Invalid coupon code';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _redeemingCoupon = false;
          _couponError = 'Could not verify coupon right now. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          color: Colors.white,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle Bar
                Container(
                  width: 55,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),

                // Title
                Text(
                  "Choose Your Membership Plan",
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: lightColorScheme.primary,
                  ),
                ),

                const SizedBox(height: 16),

                if (widget.prefilledCoupon != null &&
                    widget.prefilledCoupon!.trim().isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _couponController,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  hintText: 'Coupon / Promo Code',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: _redeemingCoupon ? null : _applyCoupon,
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                              ),
                              child: _redeemingCoupon
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Apply'),
                            ),
                          ],
                        ),
                        if (_couponError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _couponError!,
                            style: const TextStyle(color: Colors.red, fontSize: 12),
                          ),
                        ],
                        if (_couponSuccess != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _couponSuccess!,
                            style: const TextStyle(
                              color: Color(0xFF15803D),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Plan Tiles — rendered from the backend tier list
                if (_tiersLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: CircularProgressIndicator(),
                  )
                else
                  ..._tiers.map(_planTile),

                const SizedBox(height: 24),

                // Offline Benefits Section
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Offline Membership Benefits",
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: lightColorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _benefitItem("Access to free Stock Market Workshops"),
                    _benefitItem("Visit any branch and get in-person guidance"),
                    _benefitItem("Mentorship from professional traders"),
                    _benefitItem("Discounts on Trading Floor Charges"),
                    _benefitItem("Exclusive offline learning materials"),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------- PLAN TILE -------------------------------
  Widget _planTile(SubscriptionTier tier) {
    final String key = tier.type;
    final bool isSelected = selectedPlan == key;
    final bool isLoading = _loading && selectedPlan == key;
    final colorScheme = Theme.of(context).colorScheme;
    final bool hasDiscount = tier.mrp > tier.price && tier.discountPercent > 0;

    return GestureDetector(
      onTap: _loading
          ? null
          : () async {
              // SEBI RA: the client accepts the MITC before paying for research.
              if (!await ensureMitcSigned(context)) return;
              if (!mounted) return;
              setState(() {
                selectedPlan = key;
                _loading = true;
              });

              // tier.type is already the backend enum value (MONTHLY, …).
              final opened = await razorpayService.openCheckout(tier.type);

              if (!opened) {
                if (mounted) setState(() => _loading = false);
              }
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primary.withOpacity(0.12)
              : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? colorScheme.primary : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              blurRadius: 8,
              spreadRadius: 1,
              offset: const Offset(0, 3),
              color: Colors.black.withOpacity(0.07),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    tier.label,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? colorScheme.primary : Colors.black87,
                    ),
                  ),

                  if (hasDiscount)
                    Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        "${tier.discountPercent}% OFF",
                        style: TextStyle(
                          color: Colors.orange.shade800,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            if (isLoading)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasDiscount)
                    Text(
                      "₹${_fmt(tier.mrp)}",
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade500,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  Text(
                    "₹${_fmt(tier.price)}",
                    style: TextStyle(
                      fontSize: 18,
                      color:
                          isSelected ? colorScheme.primary : Colors.black87,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: isSelected ? colorScheme.primary : Colors.grey.shade600,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Integer rupees render without a trailing ".0".
  String _fmt(num v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();

  // ------------------------------- BENEFIT ITEM -------------------------------
  Widget _benefitItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "• ",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
