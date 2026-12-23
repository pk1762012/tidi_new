import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../components/login/PaymentSuccess.dart';
import '../main.dart';
import 'ApiService.dart';
import 'AppAnalytics.dart';
import 'AqApiService.dart';
import 'CacheService.dart';

class RazorpayService {
  late Razorpay _razorpay;
  final FlutterSecureStorage secureStorage = FlutterSecureStorage();

  void Function(bool success)? _onResultCallback;
  bool _isProcessing = false;
  String? _currentCheckoutType;
  Map<String, String> _pendingMetadata = {};

  // Analytics context for the open Razorpay order (no personal data).
  String _aProduct = 'unknown';
  String? _aPlanId;
  String? _aTier;
  num? _aAmount;
  String? _aOrderId;

  void _trackOpen(String product, dynamic amountPaise, String? orderId,
      {String? planId, String? tier}) {
    _aProduct = product;
    _aPlanId = planId;
    _aTier = tier;
    final paise = num.tryParse('${amountPaise ?? ''}');
    _aAmount = paise == null ? null : paise / 100;
    _aOrderId = orderId?.toString();
    AppAnalytics.paymentOpened(
        product: product, planId: planId, tier: tier, amount: _aAmount);
  }

  bool get isProcessing => _isProcessing;

  RazorpayService({void Function(bool success)? onResult}) {
    _onResultCallback = onResult;
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  // --------------- CHECKOUT METHODS ---------------

  Future<bool> openCheckout(String duration) async {
    debugPrint('[RazorpayService] openCheckout called with duration: $duration');
    if (_isProcessing) {
      debugPrint('[RazorpayService] Already processing, returning false');
      return false;
    }
    _isProcessing = true;

    try {
      final apiService = ApiService();
      debugPrint('[RazorpayService] Calling createSubscriptionOrder...');
      final response = await apiService.createSubscriptionOrder(duration);
      debugPrint('[RazorpayService] API response status: ${response.statusCode}');
      debugPrint('[RazorpayService] API response body: ${response.body}');

      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          String? phone = await secureStorage.read(key: 'phone_number');
          final jsonData = json.decode(response.body);

          final razorpayKey = dotenv.env['RAZORPAY_KEY'] ?? '';
          final orderId = jsonData['data']['orderId'];

          debugPrint('[RazorpayService] openCheckout - key: ${razorpayKey.substring(0, razorpayKey.length.clamp(0, 12))}..., orderId: $orderId');

          var options = {
            'key': razorpayKey,
            'amount': jsonData['data']['amount'],
            'currency': 'INR',
            'name': 'TIDI Wealth',
            'order_id': orderId,
            'description':
                '${duration.replaceAll('_', ' ').toUpperCase()} Membership',
            'timeout': 60,
            'prefill': {'contact': phone ?? ''}
          };

          _trackOpen('tidi_pro', jsonData['data']['amount'], orderId?.toString(),
              planId: duration, tier: duration);
          _razorpay.open(options);
          return true;
        } catch (e) {
          _isProcessing = false;
          debugPrint('[RazorpayService] openCheckout error: $e');
          _showError('Unable to open payment screen. Please try again.');
          return false;
        }
      } else {
        _isProcessing = false;
        _showError(
            'Unable to create order (${response.statusCode}). Please try again later.');
        return false;
      }
    } catch (e) {
      _isProcessing = false;
      _showError('Network error. Please check your connection and try again.');
      return false;
    }
  }

  // Courses and workshops are NOT paid in the app (fees must not settle into
  // the SEBI-registered Razorpay account). The backend records an unpaid lead
  // and the branch team calls the customer to collect the fee offline. The old
  // create_course_order / workshop/register routes reject with 409 on purpose,
  // so these must call the *_offline routes (backend 851b05e, Jun 2026).
  Future<bool> openCourseCheckout(String courseId, String branchId) async {
    if (_isProcessing) return false;
    _isProcessing = true;
    try {
      final response =
          await ApiService().registerCourseOffline(courseId, branchId);
      return _finishOfflineRegistration(response, 'course', planId: courseId);
    } catch (e) {
      _isProcessing = false;
      _showError('Network error. Please check your connection and try again.');
      return false;
    }
  }

  Future<bool> openWorkshopCheckout(
    String date,
    String branchId, {
    String? participantName,
    String? participantPhone,
    bool? hasStockExperience,
    bool? hasDematAccount,
  }) async {
    if (_isProcessing) return false;
    _isProcessing = true;
    try {
      final response = await ApiService().registerWorkshopOffline(
        date,
        branchId,
        participantName: participantName,
        participantPhone: participantPhone,
        hasStockExperience: hasStockExperience,
        hasDematAccount: hasDematAccount,
      );
      return _finishOfflineRegistration(response, 'workshop', planId: date);
    } catch (e) {
      _isProcessing = false;
      _showError('Network error. Please check your connection and try again.');
      return false;
    }
  }

  bool _finishOfflineRegistration(http.Response response, String product,
      {String? planId}) {
    _isProcessing = false;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String msg = 'Could not register right now. Please try again.';
      try {
        final m = json.decode(response.body)['message'];
        if (m is String && m.isNotEmpty) msg = m;
      } catch (_) {}
      _showError(msg);
      return false;
    }
    bool already = false;
    try {
      already = json.decode(response.body)['data']?['alreadyRegistered'] == true;
    } catch (_) {}
    CacheService.instance
        .invalidateByPrefix('api/user/get_course_transactions');
    CacheService.instance.invalidateByPrefix('api/workshop/register');
    AppAnalytics.academyRegistered(product: product, planId: planId);
    _showInfo(already
        ? "You're already registered. Our team will call you shortly."
        : "You're registered! Our team will call you to confirm your seat "
            "and collect the fee at the branch.");
    _onResultCallback?.call(true);
    return true;
  }

  void _showInfo(String message) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<bool> openModelPortfolioCheckout({
    required String planId,
    required String planName,
    required String strategyId,
    required String pricingTier,
    required int amount,
  }) async {
    debugPrint('[RazorpayService] openModelPortfolioCheckout called - planId: $planId, strategyId: $strategyId, tier: $pricingTier, amount: $amount');

    if (_isProcessing) {
      debugPrint('[RazorpayService] openModelPortfolioCheckout - already processing, returning false');
      return false;
    }
    _isProcessing = true;

    try {
      String? phone = await secureStorage.read(key: 'phone_number');
      String? email = await secureStorage.read(key: 'user_email');

      debugPrint('[RazorpayService] openModelPortfolioCheckout - calling TIDI createModelPortfolioOrder API...');
      final response = await ApiService().createModelPortfolioOrder(
        planId: planId,
        planName: planName,
        strategyId: strategyId,
        pricingTier: pricingTier,
        amount: amount,
      );

      debugPrint('[RazorpayService] openModelPortfolioCheckout - API response status: ${response.statusCode}');
      debugPrint('[RazorpayService] openModelPortfolioCheckout - API response body: ${response.body}');

      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          final jsonData = json.decode(response.body);

          final razorpayKey = dotenv.env['RAZORPAY_KEY'] ?? '';
          final orderId = jsonData['data']['orderId'];
          final amountInPaise = jsonData['data']['amount'] ?? amount;

          debugPrint('[RazorpayService] openModelPortfolioCheckout - key: ${razorpayKey.substring(0, razorpayKey.length.clamp(0, 12))}..., orderId: $orderId');

          _currentCheckoutType = 'model_portfolio';
          _pendingMetadata = {
            'planId': planId,
            'strategyId': strategyId,
            'pricingTier': pricingTier,
            'amount': amount.toString(),
            'userEmail': email ?? '',
          };

          var options = {
            'key': razorpayKey,
            'amount': amountInPaise,
            'currency': 'INR',
            'name': 'TIDI Wealth',
            'order_id': orderId,
            'description': '$planName - ${pricingTier.replaceAll('_', ' ').toUpperCase()}',
            'timeout': 120,
            'prefill': {'contact': phone ?? ''}
          };

          debugPrint('[RazorpayService] openModelPortfolioCheckout - opening Razorpay with options: $options');
          _trackOpen('model_portfolio', amountInPaise, orderId?.toString(),
              planId: planId, tier: pricingTier);
          _razorpay.open(options);
          return true;
        } catch (e) {
          _isProcessing = false;
          _currentCheckoutType = null;
          debugPrint('[RazorpayService] openModelPortfolioCheckout parse/open error: $e');
          _showError('Unable to open payment screen. Please try again.');
          return false;
        }
      } else {
        _isProcessing = false;
        debugPrint('[RazorpayService] create-order failed: ${response.statusCode} - ${response.body}');
        _showError('Unable to create order (${response.statusCode}). Please try again later.');
        return false;
      }
    } catch (e) {
      _isProcessing = false;
      _currentCheckoutType = null;
      debugPrint('[RazorpayService] openModelPortfolioCheckout network error: $e');
      _showError('Network error. Please check your connection and try again.');
      return false;
    }
  }

  // --------------- HANDLERS ---------------

  void _handleSuccess(PaymentSuccessResponse response) async {
    _isProcessing = false;
    AppAnalytics.purchase(
        product: _aProduct,
        planId: _aPlanId,
        tier: _aTier,
        amount: _aAmount,
        orderId: response.orderId ?? _aOrderId);

    if (_currentCheckoutType == 'model_portfolio') {
      try {
        final verifyResp = await ApiService().verifyModelPortfolioPayment(
          razorpayOrderId: response.orderId ?? '',
          razorpayPaymentId: response.paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );
        if (verifyResp.statusCode >= 200 && verifyResp.statusCode < 300) {
          // Register subscription with AlphaQuark
          final sid = _pendingMetadata['strategyId'];
          final uemail = _pendingMetadata['userEmail'];
          if (sid != null && sid.isNotEmpty && uemail != null && uemail.isNotEmpty) {
            try {
              await AqApiService.instance.subscribeStrategy(
                strategyId: sid,
                email: uemail,
                action: 'subscribe',
              );
              debugPrint('[RazorpayService] AQ subscribeStrategy success');
            } catch (e) {
              debugPrint('[RazorpayService] AQ subscribeStrategy error (non-fatal): $e');
            }
          }
          CacheService.instance.invalidateByPrefix('aq/admin/plan/portfolios');
          CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
          _navigateToSuccess();
          _onResultCallback?.call(true);
        } else {
          _showError('Payment received but activation failed. Contact support.');
          _onResultCallback?.call(false);
        }
      } catch (e) {
        debugPrint('[RazorpayService] model_portfolio verify error: $e');
        // Store failed verification for retry on next launch
        _storeFailedVerification(
          orderId: response.orderId ?? '',
          paymentId: response.paymentId ?? '',
          signature: response.signature ?? '',
        );
        _showError('Payment received but verification failed. Please contact support if not activated within 24 hours.');
        _onResultCallback?.call(false);
      }
      _currentCheckoutType = null;
      _pendingMetadata = {};
      return;
    }

    // Existing flow for membership/course/workshop
    CacheService.instance.invalidate('api/user');
    CacheService.instance.invalidateByPrefix('api/admin/stock/recommend/get');
    CacheService.instance
        .invalidateByPrefix('api/user/get_subscription_transactions');
    CacheService.instance
        .invalidateByPrefix('api/user/get_course_transactions');
    CacheService.instance.invalidateByPrefix('api/workshop/register');
    _navigateToSuccess();
    _onResultCallback?.call(true);
  }

  void _handleError(PaymentFailureResponse response) {
    _isProcessing = false;
    AppAnalytics.paymentFailed(
        product: _aProduct,
        planId: _aPlanId,
        amount: _aAmount,
        cancelled: response.code == 2);
    if (response.code == 2) {
      _showError('Payment cancelled.');
    } else {
      _showError('Payment failed. Please try again.');
    }
    _onResultCallback?.call(false);
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    _onResultCallback?.call(false);
  }

  // --------------- HELPERS ---------------

  void _showError(String message) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.black87,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Store failed verification details for retry on next app launch.
  void _storeFailedVerification({
    required String orderId,
    required String paymentId,
    required String signature,
  }) {
    try {
      secureStorage.write(
        key: 'failed_verification',
        value: jsonEncode({
          'orderId': orderId,
          'paymentId': paymentId,
          'signature': signature,
          'timestamp': DateTime.now().toIso8601String(),
        }),
      );
    } catch (e) {
      debugPrint('[RazorpayService] Failed to store verification details: $e');
    }
  }

  /// Retry any previously failed payment verification. Call on app launch.
  static Future<void> retryFailedVerifications() async {
    const storage = FlutterSecureStorage();
    try {
      final raw = await storage.read(key: 'failed_verification');
      if (raw == null) return;

      final data = jsonDecode(raw) as Map<String, dynamic>;
      final response = await ApiService().verifyModelPortfolioPayment(
        razorpayOrderId: data['orderId'] ?? '',
        razorpayPaymentId: data['paymentId'] ?? '',
        razorpaySignature: data['signature'] ?? '',
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        await storage.delete(key: 'failed_verification');
        CacheService.instance.invalidateByPrefix('aq/admin/plan/portfolios');
        CacheService.instance.invalidateByPrefix('aq/model-portfolio/subscribed');
        debugPrint('[RazorpayService] Retry verification succeeded');
      } else {
        debugPrint('[RazorpayService] Retry verification failed: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('[RazorpayService] retryFailedVerifications error: $e');
    }
  }

  void _navigateToSuccess() {
    final navState = navigatorKey.currentState;
    if (navState == null) return;
    navState.pushAndRemoveUntil(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const SuccessSplashScreen(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
      (route) => false,
    );
  }

  void dispose() {
    if (!_isProcessing) {
      _razorpay.clear();
    }
  }
}
