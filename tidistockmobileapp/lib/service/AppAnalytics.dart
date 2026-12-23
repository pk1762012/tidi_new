import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';

/// Payment-funnel analytics for TIDI Wealth.
///
/// Every event goes to Firebase Analytics (GA4) and, for the standard
/// commerce events, to Meta App Events (Tidi Meta app) so ads can be judged
/// on purchases. Calls never throw and never block the UI: analytics must not
/// be able to break a checkout.
///
/// Funnel: plan_viewed -> begin_checkout -> mitc_opened -> mitc_signed
///         -> payment_opened -> purchase | payment_failed
///
/// No personal data (name, phone, email) is ever sent; only product, plan,
/// tier and amount.
class AppAnalytics {
  AppAnalytics._();

  static final FirebaseAnalytics _ga = FirebaseAnalytics.instance;
  static final FacebookAppEvents _meta = FacebookAppEvents();

  static const String currency = 'INR';

  static Map<String, Object> _params(Map<String, Object?> raw) {
    final out = <String, Object>{};
    raw.forEach((k, v) {
      if (v == null) return;
      if (v is num || v is String) {
        out[k] = v is String && v.length > 100 ? v.substring(0, 100) : v;
      } else {
        out[k] = v.toString();
      }
    });
    return out;
  }

  static Future<void> _safe(String what, Future<void> Function() fn) async {
    try {
      await fn();
    } catch (e) {
      debugPrint('[AppAnalytics] $what failed: $e');
    }
  }

  static Future<void> _log(String name, Map<String, Object?> p) =>
      _safe(name, () => _ga.logEvent(name: name, parameters: _params(p)));

  /// A plan / product page was opened (model portfolio, TIDI Pro plans).
  static Future<void> planViewed({
    required String product,
    String? planId,
    String? planName,
  }) async {
    await _log('plan_viewed', {'product': product, 'plan_id': planId, 'plan_name': planName});
    await _safe('meta view', () => _meta.logViewContent(
          id: planId ?? product,
          type: product,
          currency: currency,
        ));
  }

  /// User pressed the pay button (before MITC / Razorpay).
  static Future<void> beginCheckout({
    required String product,
    String? planId,
    String? planName,
    String? tier,
    num? amount,
  }) async {
    await _safe('ga begin_checkout', () => _ga.logBeginCheckout(
          currency: currency,
          value: amount?.toDouble(),
          parameters: _params({'product': product, 'plan_id': planId, 'plan_name': planName, 'tier': tier}),
        ));
    await _safe('meta checkout', () => _meta.logInitiatedCheckout(
          totalPrice: amount?.toDouble(),
          currency: currency,
          contentType: product,
          contentId: planId ?? product,
        ));
  }

  static Future<void> mitcOpened({String? planId}) =>
      _log('mitc_opened', {'plan_id': planId});

  static Future<void> mitcSigned({String? planId}) =>
      _log('mitc_signed', {'plan_id': planId});

  static Future<void> mitcFailed({String? planId, String? reason}) =>
      _log('mitc_failed', {'plan_id': planId, 'reason': reason});

  /// The Razorpay sheet was opened for an order.
  static Future<void> paymentOpened({
    required String product,
    String? planId,
    String? tier,
    num? amount,
  }) async {
    await _safe('ga add_payment_info', () => _ga.logAddPaymentInfo(
          currency: currency,
          value: amount?.toDouble(),
          paymentType: 'razorpay',
          parameters: _params({'product': product, 'plan_id': planId, 'tier': tier}),
        ));
    await _safe('meta payment info', () => _meta.logEvent(
          name: 'fb_mobile_add_payment_info',
          parameters: {'fb_success': 1, 'fb_content_type': product},
        ));
  }

  static Future<void> purchase({
    required String product,
    String? planId,
    String? tier,
    num? amount,
    String? orderId,
  }) async {
    await _safe('ga purchase', () => _ga.logPurchase(
          currency: currency,
          value: amount?.toDouble(),
          transactionId: orderId,
          parameters: _params({'product': product, 'plan_id': planId, 'tier': tier}),
        ));
    if (amount != null && amount > 0) {
      await _safe('meta purchase', () => _meta.logPurchase(
            amount: amount.toDouble(),
            currency: currency,
            parameters: {'fb_content_type': product, 'fb_content_id': planId ?? product},
          ));
    }
  }

  static Future<void> paymentFailed({
    required String product,
    String? planId,
    num? amount,
    required bool cancelled,
  }) =>
      _log('payment_failed', {
        'product': product,
        'plan_id': planId,
        'value': amount,
        'currency': currency,
        'cancelled': cancelled ? 1 : 0,
      });

  /// Course/workshop sign-up recorded as an offline lead (fee collected at the branch).
  static Future<void> academyRegistered({required String product, String? planId}) async {
    await _log('academy_registration', {'product': product, 'plan_id': planId});
    await _safe('meta lead', () => _meta.logEvent(
          name: 'Lead',
          parameters: _params({'content_type': product, 'content_id': planId}),
        ));
  }
}
