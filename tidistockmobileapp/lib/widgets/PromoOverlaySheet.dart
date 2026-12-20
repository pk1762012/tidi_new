import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:tidistockmobileapp/components/home/academy/WorkshopPage.dart';
import 'package:tidistockmobileapp/components/home/market/FundamentalScansScreen.dart';
import 'package:tidistockmobileapp/components/home/portfolio/ModelPortfolioListPage.dart';
import 'package:tidistockmobileapp/components/home/profile/SubscriptionPlanScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/SubscriptionService.dart';

enum PromoRouteKind {
  subscription,
  course,
  workshop,
  fundamentalScans,
  modelPortfolios,
  externalUrl,
}

/// Pure route-classification helper for [PromoOverlaySheet] and unit tests.
class PromoOverlayHelper {
  static PromoRouteKind classifyRoute(String rawRoute) {
    final normalized = rawRoute.trim().toLowerCase();
    switch (normalized) {
      case 'subscription':
      case 'plans':
      case 'pro':
      case 'upgrade':
        return PromoRouteKind.subscription;
      case 'course':
      case 'academy':
      case 'financial_planning':
        return PromoRouteKind.course;
      case 'workshop':
      case 'workshops':
        return PromoRouteKind.workshop;
      case 'fundamental_scans':
      case 'scans':
      case 'screeners':
        return PromoRouteKind.fundamentalScans;
      case 'model_portfolios':
      case 'portfolios':
        return PromoRouteKind.modelPortfolios;
      case 'url':
      case 'web':
      case 'external':
        return PromoRouteKind.externalUrl;
      default:
        return PromoRouteKind.subscription;
    }
  }
}

/// Server-driven promotional bottom sheet driven by `/api/app-config`'s
/// `promoOverlays`, respecting `frequencyHours`, per-campaign dismissal,
/// and Kannada/English copy.
class PromoOverlaySheet extends StatelessWidget {
  final PromoOverlayConfig promo;
  final VoidCallback? onOpenAcademyTab;

  const PromoOverlaySheet({
    super.key,
    required this.promo,
    this.onOpenAcademyTab,
  });

  /// Checks eligibility against [AppConfigService] and shows the highest-priority
  /// eligible overlay once. Returns `true` if a sheet was displayed.
  static Future<bool> maybeShow(
    BuildContext context, {
    VoidCallback? onOpenAcademyTab,
  }) async {
    await AppConfigService.instance.init();
    final isSubscribed = await SubscriptionService.hasPaidAccess();
    final promo = AppConfigService.instance.selectEligiblePromoOverlay(
      isSubscribed: isSubscribed,
    );
    if (promo == null || !context.mounted) return false;

    await AppConfigService.instance.recordPromoOverlayShown(promo.id);
    if (!context.mounted) return false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: promo.dismissible,
      enableDrag: promo.dismissible,
      backgroundColor: Colors.transparent,
      builder: (_) => PromoOverlaySheet(
        promo: promo,
        onOpenAcademyTab: onOpenAcademyTab,
      ),
    );
    return true;
  }

  Future<void> _handleCta(BuildContext context) async {
    Navigator.of(context).pop();
    final kind = PromoOverlayHelper.classifyRoute(promo.ctaRoute);

    // Record attribution fire-and-forget
    AppConfigService.instance.postUserAttribution(
      source: 'promo_overlay',
      medium: promo.ctaRoute,
      campaign: promo.id,
      referralCode: promo.couponCode,
    );

    switch (kind) {
      case PromoRouteKind.subscription:
        if (context.mounted) {
          showSubscriptionBottomCurtain(
            context,
            prefilledCoupon: promo.couponCode,
          );
        }
        break;
      case PromoRouteKind.course:
        if (onOpenAcademyTab != null) {
          onOpenAcademyTab!();
        }
        break;
      case PromoRouteKind.workshop:
        if (context.mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const WorkshopPage()),
          );
        }
        break;
      case PromoRouteKind.fundamentalScans:
        if (context.mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const FundamentalScansScreen()),
          );
        }
        break;
      case PromoRouteKind.modelPortfolios:
        if (context.mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ModelPortfolioListPage()),
          );
        }
        break;
      case PromoRouteKind.externalUrl:
        final target = promo.ctaTarget;
        if (target != null && target.isNotEmpty) {
          final uri = Uri.tryParse(target);
          if (uri != null && await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          promo.badgeFor(lang),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => AppConfigService.instance.toggleLanguage(),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          isKn ? 'English' : 'ಕನ್ನಡ',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (promo.dismissible)
                        IconButton(
                          onPressed: () {
                            AppConfigService.instance.dismissPromoOverlay(promo.id);
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.close_rounded, size: 20),
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                        ),
                    ],
                  ),
                  if (promo.imageUrl != null && promo.imageUrl!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: CachedNetworkImage(
                          imageUrl: promo.imageUrl!,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    promo.titleFor(lang),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    promo.bodyFor(lang),
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: Color(0xFF475569),
                    ),
                  ),
                  if (promo.couponCode != null && promo.couponCode!.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: promo.couponCode!));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isKn
                                  ? 'ಕೂಪನ್ ${promo.couponCode!} ಕಾಪಿ ಮಾಡಲಾಗಿದೆ'
                                  : 'Coupon ${promo.couponCode!} copied',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF22C55E),
                            style: BorderStyle.solid,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.local_offer_outlined,
                              size: 18,
                              color: Color(0xFF15803D),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isKn
                                    ? 'ಕೂಪನ್ ಕೋಡ್: ${promo.couponCode!}'
                                    : 'Coupon Code: ${promo.couponCode!}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF166534),
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.copy_rounded,
                              size: 16,
                              color: Color(0xFF15803D),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => _handleCta(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        promo.ctaLabelFor(lang),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (promo.dismissible) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () {
                            AppConfigService.instance.dismissPromoOverlay(
                              promo.id,
                              permanent: false,
                            );
                            Navigator.of(context).pop();
                          },
                          child: Text(
                            isKn ? 'ನಂತರ ನೆನಪಿಸಿ' : 'Remind me later',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            AppConfigService.instance.dismissPromoOverlay(
                              promo.id,
                              permanent: true,
                            );
                            Navigator.of(context).pop();
                          },
                          child: Text(
                            isKn ? 'ಮತ್ತೆ ತೋರಿಸಬೇಡಿ' : "Don't show again",
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
