import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/AqSdkService.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await AqSdkService.instance.reset();
  });

  test('forwards the Kite Publisher configuration to the guarded SDK', () {
    dotenv.testLoad(
      fileInput: '''
AQ_BACKEND_URL=https://server.example.test
AQ_SDK_MINT_URL=https://mint.example.test/session
ZERODHA_API_KEY=test-kite-publisher-key
AQ_PUBLISHER_REDIRECT_BASE_URL=https://advisor.example.test
''',
    );

    final client = AqSdkService.instance.client;

    expect(client, isNotNull);
    expect(client!.zerodhaApiKey, 'test-kite-publisher-key');
    expect(client.publisherRedirectBaseUrl, 'https://advisor.example.test');
    expect(client.publisherQuoteLookup, isNotNull);
  });

  test('supports the legacy Zerodha key name and production redirect', () {
    dotenv.testLoad(
      fileInput: '''
AQ_BACKEND_URL=https://server.example.test
AQ_SDK_MINT_URL=https://mint.example.test/session
REACT_APP_ZERODHA_API_KEY=legacy-kite-publisher-key
''',
    );

    final client = AqSdkService.instance.client;

    expect(client, isNotNull);
    expect(client!.zerodhaApiKey, 'legacy-kite-publisher-key');
    expect(client.publisherRedirectBaseUrl, 'https://prod.alphaquark.in');
  });
}
