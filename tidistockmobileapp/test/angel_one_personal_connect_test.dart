import 'dart:convert';

import 'package:aq_mobile_sdk/aq_mobile_sdk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';

void main() {
  testWidgets('personal SmartAPI setup stages a key before starting OAuth', (
    tester,
  ) async {
    final requests = <http.Request>[];
    Map<String, dynamic>? oauthBody;
    SdkRequestError? error;
    final client = AqSdkClient(
      baseUrl: 'https://sdk.test',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response('{"ok":true,"status":"credentials_staged"}', 200);
      }),
      mintSession: (userRef) async => SessionToken(
        token: 'test-session',
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
        userRef: userRef,
        scopes: const [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AqSdkScope(
            client: client,
            userRef: 'test-user',
            child: BrokerCredentialForm(
              broker: BrokerName.angelOne,
              encrypt: (name, raw) async => 'encrypted-$raw',
              onContinueToOauth: (body) => oauthBody = body,
              onSuccess: () => fail('A staged key is not a broker connection'),
              onError: (value) => error = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    final button = find.text('Connect Angel One').last;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(requests, isEmpty, reason: 'Do not submit an empty key');
    expect(oauthBody, isNull);
    await tester.enterText(find.byType(TextField).at(0), 'personal-key');
    await tester.enterText(find.byType(TextField).at(1), 'CLIENT1');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(error, isNull);
    expect(requests.single.method, 'PUT');
    expect(
      requests.single.url.path,
      '/sdk/v1/connections/Angel%20One/update-credentials',
    );
    expect(jsonDecode(requests.single.body), {
      'apiKey': 'encrypted-personal-key',
      'clientCode': 'CLIENT1',
    });
    expect(oauthBody, {
      'apiKey': 'encrypted-personal-key',
      'clientCode': 'CLIENT1',
    });
    final config = BrokerRegistry.getByName('Angel One')!;
    expect(config.authType, BrokerAuthType.hybrid);
    expect(
      config.redirectUrl,
      'https://ccxtprod.alphaquark.in/angelone/callback',
    );
    expect(config.fields.map((field) => field.key), ['apiKey', 'clientCode']);
  });
}
