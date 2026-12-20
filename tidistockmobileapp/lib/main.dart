import 'dart:async';
import 'dart:io';

import 'package:tidistockmobileapp/components/login/splash.dart';
import 'package:tidistockmobileapp/service/AdvisorConfigService.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/AqSdkService.dart';
import 'package:tidistockmobileapp/service/AuthTokenHttpClient.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/HomeWidgetService.dart';
import 'package:tidistockmobileapp/service/ScreenProtectionService.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import 'package:tidistockmobileapp/widgets/FCMHandler.dart';
import 'package:tidistockmobileapp/firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:aq_mobile_sdk/aq_mobile_sdk.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class _CrashLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kReleaseMode) {
      FirebaseCrashlytics.instance.log('app_lifecycle=${state.name}');
    }
  }
}

final _crashLifecycleObserver = _CrashLifecycleObserver();

/// A lost connection, DNS failure or TLS drop is not a crash: the app keeps
/// running. Recording these as fatal made Crashlytics show "SocketException"
/// crash spikes in 3.0.60/3.0.61 that were really users on weak networks.
/// They are still recorded, as non-fatal, so a backend outage stays visible.
bool _isNetworkError(Object error) =>
    error is SocketException ||
    error is HandshakeException ||
    error is HttpException ||
    error is http.ClientException ||
    error is NetworkImageLoadException;

Future<void> main() async {
  // Everything below runs inside a Zone whose default `package:http` client
  // attaches `Authorization: Bearer <firebase-id-token>` to our own AQ
  // backend calls (observe-mode auth telemetry). The wrapper is completely
  // fail-open — see service/AuthTokenHttpClient.dart. Both
  // `ensureInitialized()` and `runApp()` must be inside the same zone.
  await runWithAuthTokenClient(() async {
    WidgetsFlutterBinding.ensureInitialized();
    ScreenProtectionService.instance.disableProtection();
    await dotenv.load(fileName: kReleaseMode ? ".env.production" : ".env.test");
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Uncaught framework and Dart errors reach Crashlytics; release builds
    // only, so a debug run keeps the red screen. Until 2026-09-22 a crash
    // ("the app suddenly exited while typing the Zerodha OTP") left no trace
    // anywhere — Play Console vitals were the only signal.
    if (kReleaseMode) {
      FlutterError.onError = (details) {
        if (_isNetworkError(details.exception)) {
          FirebaseCrashlytics.instance.recordFlutterError(details);
        } else {
          FirebaseCrashlytics.instance.recordFlutterFatalError(details);
        }
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance
            .recordError(error, stack, fatal: !_isNetworkError(error));
        return true;
      };
      WidgetsBinding.instance.addObserver(_crashLifecycleObserver);
    }

    FirebaseMessaging messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    FCMHandler.initialize(navigatorKey);
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      // FCM tokens rotate independently of login. Keep the canonical Tidi
      // device record current without blocking startup or authentication.
      unawaited(ApiService().updateDeviceDetails(refreshedFcmToken: token));
    });

    await CacheService.instance.init();
    await AppConfigService.instance.init();
    HomeWidgetService.instance.attachDeepLinkListener();

    // Fail-open remote feature-flag + app-version-gate fetch (Task: mobile
    // rebalance-plan-freeze + backend-driven update gate). Bounded so a slow
    // network never delays first paint — SplashScreen's own update check and
    // any rebalance flow simply see the safe defaults (flags OFF, version
    // gate falls back to AppConfig.forceUpdate) if this doesn't land in time.
    unawaited(
      AdvisorConfigService.instance.ensureLoaded().timeout(
        const Duration(seconds: 4),
        onTimeout: () =>
            debugPrint('[main] AdvisorConfigService.ensureLoaded timed out'),
      ),
    );
    unawaited(AppConfigService.instance.fetchAppConfig());

    runApp(const MyApp());
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'TIDI Wealth',
      theme: lightMode,
      // Clamp system font scaling. Buttons and cards in this app are laid out
      // against a minimum height; at very large accessibility scales a label
      // could still outgrow its card and render half-cut (2026-09-18: "Update
      // Investment Amount"). 1.3 keeps large-text settings genuinely usable
      // while bounding what any single screen has to absorb. The buttons
      // themselves now GROW rather than clip, so this is the second line of
      // defence, not the fix.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: 1.0,
        maxScaleFactor: 1.3,
        child: _AqSdkHost(child: child ?? const SizedBox.shrink()),
      ),
      home: const SplashScreen(),
    );
  }
}

/// Places the SDK scope above the Navigator so every pushed broker route and
/// the global execution overlay share one user-bound SDK session.
class _AqSdkHost extends StatefulWidget {
  final Widget child;

  const _AqSdkHost({required this.child});

  @override
  State<_AqSdkHost> createState() => _AqSdkHostState();
}

class _AqSdkHostState extends State<_AqSdkHost> {
  String? _userRef;
  StreamSubscription<User?>? _authSubscription;
  Timer? _identityTimer;

  @override
  void initState() {
    super.initState();
    _resolveIdentity();
    if (Firebase.apps.isNotEmpty) {
      _authSubscription = FirebaseAuth.instance.userChanges().listen(
        (_) => _resolveIdentity(),
      );
    }
    // Phone-login profiles can write the canonical AQ email shortly after
    // Firebase auth completes. Re-resolve briefly and retain a low-cost
    // heartbeat for account switches.
    _identityTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _resolveIdentity(),
    );
  }

  Future<void> _resolveIdentity() async {
    String? resolved;
    try {
      resolved = await AqApiService.resolveUserEmail();
    } catch (e) {
      // Runs every 10 s: a storage failure must not become an uncaught
      // (Crashlytics-fatal) error on every tick.
      debugPrint('[AqSdkHost] identity resolve failed: $e');
      return;
    }
    if (!mounted || resolved == _userRef) return;
    setState(() => _userRef = resolved);
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _identityTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = AqSdkService.instance.client;
    if (client == null) return widget.child;

    return AqSdkScope(
      client: client,
      userRef: _userRef,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          // The SDK owns Kite Publisher, sell/funds decisions, and progress.
          // Legacy status UI displays the returned rows, so suppress only the
          // duplicate SDK result modal.
          const ExecuteAdviceOverlay(presentResult: false),
        ],
      ),
    );
  }
}
