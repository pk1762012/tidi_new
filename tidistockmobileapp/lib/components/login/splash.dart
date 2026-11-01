import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../screens/homeScreen.dart';
import '../../screens/welcomeScreen.dart';
import '../../service/ApiService.dart';
import '../../service/AqApiService.dart';
import '../../service/CacheService.dart';
import '../../service/FirebaseSessionGuard.dart';
import '../../service/UpdateCheckService.dart';
import '../../service/UserIdentityService.dart';
import '../../widgets/force_update_screen.dart';
import '../../widgets/update_prompt_sheet.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  final FlutterSecureStorage storage = const FlutterSecureStorage();

  /// Set once the splash has left (normal navigation, safety timeout, or the
  /// blocking update screen), so a late path cannot navigate a second time.
  bool _left = false;

  @override
  void initState() {
    super.initState();
    preloadNextScreen();
  }

  void preloadNextScreen() async {
    // Global safety net: never stay on splash longer than 18 seconds
    Future.delayed(const Duration(seconds: 18), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        debugPrint('[Splash] Safety timeout — forcing navigation');
        _navigateTo(WelcomeScreen());
      }
    });

    String? accessToken;
    try {
      accessToken = await storage.read(key: 'access_token')
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[Splash] Secure storage read timed out: $e');
    }

    // Fire update check concurrently with splash delay (runs in parallel)
    final updateCheck = UpdateCheckService.checkForUpdate();

    if (accessToken == null || accessToken.isEmpty) {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;

      if (await _blockedByUpdate(updateCheck)) return;

      _navigateTo(WelcomeScreen());
      return;
    }

    // Run splash delay and API call concurrently
    final splashDelay = Future.delayed(const Duration(seconds: 2));
    final result = await fetchUserData();

    // Wait for minimum splash duration (no-op if already elapsed)
    await splashDelay;
    if (!mounted) return;

    if (await _blockedByUpdate(updateCheck)) return;

    if (result == _FetchResult.unauthorized) {
      _navigateTo(WelcomeScreen());
    } else {
      _navigateTo(HomeScreen(
        currentIndex: 0,
        userData: result is Map<String, dynamic> ? result : null,
      ));
    }
  }

  /// Shows the update prompt if one is due. Returns true when the build is
  /// below the backend floor: the splash is then replaced by a screen with
  /// no way forward except the store, and the caller must stop. A check that
  /// fails or times out never blocks (no evidence the build is too old).
  Future<bool> _blockedByUpdate(Future<UpdateCheckResult> updateCheck) async {
    UpdateCheckResult result;
    try {
      result = await updateCheck.timeout(const Duration(seconds: 6));
    } catch (_) {
      debugPrint('[Splash] Update check timed out');
      return !mounted;
    }
    if (!mounted || _left) return true;
    if (!result.updateAvailable) return false;
    if (result.isMandatory) {
      _navigateTo(ForceUpdateScreen(storeUrl: result.storeUrl!));
      return true;
    }
    await UpdatePromptSheet.showIfNeeded(context, result);
    return !mounted;
  }

  void _navigateTo(Widget screen) {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => screen,
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 800),
      ),
    );
  }

  Future<dynamic> fetchUserData() async {
    try {
      ApiService apiService = ApiService();
      final response = await apiService.getUserDetails()
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = json.decode(response.body)['data'];

        await storage.write(key: 'user_id', value: data['id']);
        await storage.write(key: 'phone_number', value: data['username']);
        await storage.write(key: 'profile_picture', value: data['profilePicture']);
        await storage.write(key: 'first_name', value: data['firstName']);
        await storage.write(key: 'last_name', value: data['lastName']?.toString());
        await storage.write(key: 'is_subscribed', value: data['isSubscribed'].toString());
        await storage.write(key: 'is_paid', value: data['isPaid'].toString());
        await storage.write(key: 'subscription_end_date', value: data['subscriptionEndDate']?.toString());
        await storage.write(key: 'pan', value: data['pan']?.toString());
        await storage.write(key: 'is_stock_analysis_trial_active', value: data['isStockAnalysisTrialActive'].toString());

        // Store user email for model portfolio API calls.
        // Only use data already in the response — no network calls here.
        // AQ registration happens in the background after HomeScreen loads.
        final email = data['email'] ?? data['Email'] ?? data['userEmail'] ?? data['emailAddress'];
        if (email != null && email.toString().isNotEmpty) {
          await storage.write(key: 'user_email', value: email.toString());
          AqApiService.instance.userEmail = email.toString();
          debugPrint('[Splash] Stored user_email: ${email.toString()}');
          // Installs logged in by phone before 3.0.64 may still carry another
          // account's Google session; drop it so it stops speaking for them.
          await dropForeignFirebaseSession(email.toString());
        } else {
          // No email from TIDI API — generate synthetic locally (instant)
          final phone = data['username'] ?? await storage.read(key: 'phone_number');
          if (phone != null && phone.toString().isNotEmpty) {
            final syntheticEmail = UserIdentityService.generateSyntheticEmail(phone.toString());
            await storage.write(key: 'user_email', value: syntheticEmail);
            AqApiService.instance.userEmail = syntheticEmail;
            debugPrint('[Splash] Generated synthetic email: $syntheticEmail');
            await dropForeignFirebaseSession(syntheticEmail);
          } else {
            debugPrint('[Splash] WARNING: user_email not available and no phone for fallback');
          }
        }

        final List configs = data['config'] ?? [];

        for (final item in configs) {
          await storage.write(
            key: item['name'],
            value: item['value'].toString(),
          );
        }

        return data;
      } else if (response.statusCode == 401) {
        // Sign out Firebase/Google to prevent stale session loop
        // (e.g. deleted account whose token is invalid)
        try { await GoogleSignIn().signOut(); } catch (_) {}
        try { await FirebaseAuth.instance.signOut(); } catch (_) {}
        ApiService.invalidateTokenCache();
        await CacheService.instance.clearAll();
        final FlutterSecureStorage secureStorage = FlutterSecureStorage();
        await secureStorage.deleteAll();
        return _FetchResult.unauthorized;
      }
    } catch (e) {
      debugPrint('SplashScreen fetchUserData error: $e');
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: Image.asset(
              'assets/images/tidi_one_1024.png',
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }

}

enum _FetchResult { unauthorized }
