import 'dart:async';

import 'package:tidistockmobileapp/components/login/splash.dart';
import 'package:tidistockmobileapp/service/AdvisorConfigService.dart';
import 'package:tidistockmobileapp/service/AuthTokenHttpClient.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/service/ScreenProtectionService.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import 'package:tidistockmobileapp/widgets/FCMHandler.dart';
import 'package:tidistockmobileapp/firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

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

    FirebaseMessaging messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    FCMHandler.initialize(navigatorKey);

    await CacheService.instance.init();

    // Fail-open remote feature-flag + app-version-gate fetch (Task: mobile
    // rebalance-plan-freeze + backend-driven update gate). Bounded so a slow
    // network never delays first paint — SplashScreen's own update check and
    // any rebalance flow simply see the safe defaults (flags OFF, version
    // gate falls back to AppConfig.forceUpdate) if this doesn't land in time.
    unawaited(
      AdvisorConfigService.instance.ensureLoaded().timeout(
        const Duration(seconds: 4),
        onTimeout: () => debugPrint('[main] AdvisorConfigService.ensureLoaded timed out'),
      ),
    );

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
      home: const SplashScreen(),
    );
  }
}
