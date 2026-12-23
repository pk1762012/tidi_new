import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../service/ApiService.dart';
import '../../../service/BriefingAudioController.dart';
import '../../../service/RazorPayService.dart';
import 'ProCheckoutSheet.dart';
import '../HomeV2Sections.dart' show HomePlansCard;
import 'package:tidistockmobileapp/service/AppAnalytics.dart';

void showSubscriptionBottomCurtain(
  BuildContext context, {
  String? prefilledCoupon,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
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
    AppAnalytics.planViewed(product: 'tidi_pro');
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

  int _tab = 0; // 0 = TIDI Pro, 1 = Model portfolios

  static int _months(SubscriptionTier t) {
    switch (t.type) {
      case 'MONTHLY':
        return 1;
      case 'QUARTERLY':
        return 3;
      case 'HALF_YEARLY':
        return 6;
      case 'YEARLY':
        return 12;
    }
    final m = RegExp(r'\d+').firstMatch(t.label);
    return m == null ? 1 : int.parse(m.group(0)!);
  }

  SubscriptionTier? get _selectedTier {
    if (_tiers.isEmpty) return null;
    return _tiers.firstWhere((t) => t.type == selectedPlan, orElse: () => _tiers.first);
  }

  Future<void> _continueToCheckout() async {
    final tier = _selectedTier;
    if (tier == null || _loading) return;
    AppAnalytics.beginCheckout(
        product: 'tidi_pro', planId: tier.type, tier: tier.type, amount: tier.price);
    // Same four-step flow as the model portfolio purchase; it ends with the MITC.
    final type = await showProCheckout(context, tiers: _tiers, selected: tier.type);
    if (type == null || !mounted) return;
    setState(() {
      selectedPlan = type;
      _loading = true;
    });
    final opened = await razorpayService.openCheckout(type);
    if (!opened && mounted) setState(() => _loading = false);
  }

  static const _ink = Color(0xFF0F172A);
  static const _blue = Color(0xFF2563EB);

  Widget _check(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF16A34A)),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text,
                    style: const TextStyle(fontSize: 13.5, height: 1.35, color: Color(0xFF1E293B)))),
          ],
        ),
      );

  Widget _segment(String label, int i) {
    final on = _tab == i;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: on
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 6)]
                : null,
          ),
          child: Text(label,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: on ? _ink : const Color(0xFF64748B))),
        ),
      ),
    );
  }

  Widget _durationOption(SubscriptionTier t, bool bestValue) {
    final on = t.type == (_selectedTier?.type ?? '');
    final months = _months(t);
    final perMonth = (t.price / months).round();
    return GestureDetector(
      onTap: () => setState(() => selectedPlan = t.type),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFEFF6FF) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? _blue : const Color(0xFFE2E8F0), width: on ? 2 : 1),
        ),
        child: Row(
          children: [
            Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: on ? _blue : const Color(0xFF94A3B8), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(t.label,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                      if (bestValue) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                              color: const Color(0xFF16A34A),
                              borderRadius: BorderRadius.circular(6)),
                          child: const Text('BEST VALUE',
                              style: TextStyle(
                                  fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(months > 1 ? '₹$perMonth / month' : 'Billed monthly',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('₹${_fmt(t.price)}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                if (t.mrp > t.price)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('₹${_fmt(t.mrp)}',
                          style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF94A3B8),
                              decoration: TextDecoration.lineThrough)),
                      if (t.discountPercent > 0) ...[
                        const SizedBox(width: 4),
                        Text('${t.discountPercent}% off',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
                      ],
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _proTab() {
    final longest = _tiers.isEmpty
        ? ''
        : (_tiers.toList()..sort((a, b) => _months(b).compareTo(_months(a)))).first.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("What's included",
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
              const SizedBox(height: 2),
              const Text('Research by Manoj Kumar A · SEBI RA INH000020068',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
              const SizedBox(height: 10),
              _check("Today's stock picks with entry, target and stop-loss"),
              _check('All 10 fundamental screeners (8 are Pro-only)'),
              _check('The full morning market briefing'),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.storefront_rounded, size: 18, color: Color(0xFF16A34A)),
                  title: const Text('At TIDI branches too',
                      style: TextStyle(fontSize: 13.5, color: Color(0xFF1E293B))),
                  children: [
                    for (final b in const [
                      'Free stock market workshops',
                      'In-person guidance at any branch',
                      'Mentorship from professional traders',
                      'Discounts on trading floor charges',
                      'Offline learning materials',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 32, bottom: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('• $b',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text('Choose duration',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
        const SizedBox(height: 10),
        if (_tiersLoading)
          const Center(
              child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator()))
        else
          for (final t in _tiers) _durationOption(t, t.type == longest && _tiers.length > 1),
      ],
    );
  }

  Widget _portfoliosTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('How model portfolios work',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                const SizedBox(height: 2),
                const Text('Subscribed separately from TIDI Pro',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                const SizedBox(height: 10),
                _check('Ready-made portfolios managed by Manoj'),
                _check('You invest through your own broker; your money stays in your account'),
                _check('Rebalance alerts when the portfolio changes'),
                _check('Fee, billing period and minimum investment are shown for each portfolio below'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text('Choose a portfolio',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 10),
          const HomePlansCard(asTiles: true),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final tier = _selectedTier;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: title + close
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
            child: Column(
              children: [
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                ),
                Row(
                  children: [
                    const Expanded(
                      child: Text('TIDI Plans',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink)),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [_segment('TIDI Pro', 0), _segment('Model portfolios', 1)]),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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

                  if (_tab == 0) _proTab() else _portfoliosTab(),
                ],
              ),
            ),
          ),
          if (_tab == 0 && tier != null)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 10,
                      offset: const Offset(0, -3)),
                ],
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _loading ? null : _continueToCheckout,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _blue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text('Continue · ${tier.label} for ₹${_fmt(tier.price)}',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Integer rupees render without a trailing ".0".
  String _fmt(num v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();
}
