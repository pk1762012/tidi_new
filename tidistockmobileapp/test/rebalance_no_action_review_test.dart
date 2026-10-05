import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:tidistockmobileapp/components/home/portfolio/RebalanceReviewPage.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory cacheDir;
  setUpAll(() async {
    cacheDir = await Directory.systemTemp.createTemp('tidi-review-test-');
    PathProviderPlatform.instance = _TestPaths(cacheDir.path);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => ['wifi']);
    messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
        (_) async => null);
    await CacheService.instance.init();
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'test-user-token',
      'user_email': 'qa@example.test',
    });
    dotenv.testLoad(fileInput: '''
AQ_BACKEND_URL=https://sdk.test/
AQ_CCXT_URL=https://broker.test/
AQ_ADVISOR_SUBDOMAIN=tidi
AQ_ADVISOR_NAME=tidi
AQ_API_KEY=test-key
AQ_API_SECRET=test-secret
''');
  });
  tearDownAll(CacheService.instance.dispose);

  for (final canonicalNone in [true, false]) {
    testWidgets(
      canonicalNone
          ? 'Fyers NONE remains visible without writing an execution or popping Home'
          : 'unverified empty calculation remains a retryable failure',
      (tester) async {
        CacheService.instance.invalidateByPrefix('aq/');
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/rebalance/calculate')) {
            return http.Response(jsonEncode({
              'status': 0,
              'buy': [],
              'sell': [],
              if (canonicalNone)
                'rebalanceContract': {
                  'schemaVersion': 1,
                  'customerAction': {'code': 'NONE', 'blocking': false},
                  'presentation': {'title': 'Your portfolio needs no trades today.'},
                },
            }), 200);
          }
          if (request.url.path.endsWith('/fyers/funds')) {
            return http.Response('{"status":0,"availablecash":5000}', 200);
          }
          return http.Response('{"status":0,"data":[]}', 200);
        });
        await http.runWithClient(() async {
          final key = GlobalKey<NavigatorState>();
          await tester.pumpWidget(MaterialApp(
            navigatorKey: key,
            home: const Scaffold(body: Text('Home sentinel')),
          ));
          key.currentState!.push(MaterialPageRoute<void>(builder: (_) =>
              RebalanceReviewPage(
                portfolio: ModelPortfolio.fromJson({
                  '_id': 'model-test', 'name': 'test', 'advisor': 'tidi',
                }),
                email: 'qa@example.test',
                rebalanceFlag: 0,
                brokerConnection: BrokerConnection(
                  broker: 'Fyers', status: 'connected',
                  apiKey: 'test-app-200', jwtToken: 'test-token',
                ),
              )));
          await tester.pumpAndSettle();
          expect(find.byType(RebalanceReviewPage), findsOneWidget);
          expect(find.text('Home sentinel'), findsNothing);
          expect(requests.where((r) => r.url.path.endsWith('/rebalance/calculate')), hasLength(1));
          expect(requests.where((r) => r.url.path.contains('process-trade') ||
              r.url.path.contains('subscriber-execution')), isEmpty);
          if (canonicalNone) {
            expect(find.text('Your portfolio needs no trades today.'), findsOneWidget);
            expect(find.text('No Action Required'), findsOneWidget);
          } else {
            expect(find.text('Retry Calculation'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        }, () => client);
      },
    );
  }
}
