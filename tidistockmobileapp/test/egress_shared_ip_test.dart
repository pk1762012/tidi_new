import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tidistockmobileapp/widgets/EgressIpCallout.dart';

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: '''
AQ_BACKEND_URL=https://sdk.test/
AQ_CCXT_URL=https://broker.test/
AQ_ADVISOR_SUBDOMAIN=tidi
AQ_API_KEY=test-key
AQ_API_SECRET=test-secret
'''));
  for (final claimFirst in [false, true]) {
    testWidgets('shared Angel One IP keeps whitelist gate (claim=$claimFirst)', (tester) async {
      final acknowledgements = <bool>[];
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST') {
          expect(jsonDecode(request.body), {'broker': 'angelone', 'email': 'qa@example.test'});
          return http.Response('{"broker_status":"shared_ip","address":"72.61.251.253"}', 200);
        }
        return http.Response(jsonEncode({'brokers': {'angelone': {
          'status': claimFirst ? 'unclaimed' : 'shared_ip',
          'address': claimFirst ? null : '72.61.251.253',
        }}}), 200);
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: EgressIpCallout(
          broker: 'Angel One', email: 'qa@example.test',
          onAcknowledgeChange: acknowledgements.add,
        ))));
        await tester.pumpAndSettle();
        expect(acknowledgements.last, false);
        if (claimFirst) {
          await tester.tap(find.text('Claim dedicated IP'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Static IP required'), findsOneWidget);
        expect(find.text('72.61.251.253'), findsOneWidget);
        expect(find.textContaining('No dedicated-IP subscription'), findsOneWidget);
        expect(acknowledgements.last, false);
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(acknowledgements.last, true);
        expect(requests.any((r) => r.url.path.contains('egress-ipv4')), false);
      }, () => client);
    });
  }
}
