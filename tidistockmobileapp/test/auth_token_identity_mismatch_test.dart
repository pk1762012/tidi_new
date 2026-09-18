// 2026-09-18: a 403 MF_CUSTOMER_IDENTITY_MISMATCH (the Firebase token proving a
// different customer than the URL asked for) had no recovery path in this app,
// and this app produced 813 of 818 such rejections fleet-wide. See
// prod-alphaquark-github/docs/server_issues/2026-09-18-customer-identity-403.md
//
// These cover the wrapper's contract without Firebase: in a unit test
// FirebaseAuth.instance is unavailable, so the force-refresh returns null and
// the request is not replayed — which is exactly the "cannot recover" branch
// that must still hand the caller a readable response and announce once.
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:tidistockmobileapp/service/AuthTokenHttpClient.dart';

const String _base = 'https://backend.example.com/';

Future<http.Response> _send(
  http.Client inner,
  String url, {
  String method = 'GET',
}) async {
  final client = AuthTokenHttpClient(inner);
  final request = http.Request(method, Uri.parse(url));
  final streamed = await client.send(request);
  return http.Response.fromStream(streamed);
}

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'AQ_BACKEND_URL=$_base\nAQ_CCXT_URL=https://ccxt.example.com/');
    resetIdentityMismatchAnnouncement();
  });

  test('a 200 passes through with its body intact', () async {
    final inner = MockClient((_) async => http.Response('{"ok":true}', 200));
    final res = await _send(inner, '${_base}api/x');
    expect(res.statusCode, 200);
    expect(res.body, '{"ok":true}');
  });

  test('an identity-mismatch 403 still returns a readable body', () async {
    // The stream is drained to inspect it; the caller must not get a consumed
    // response back.
    final body = jsonEncode({'code': kCustomerIdentityMismatchCode});
    final inner = MockClient((_) async => http.Response(body, 403));
    final res = await _send(inner, '${_base}api/model-portfolio/x');
    expect(res.statusCode, 403);
    expect(res.body, contains(kCustomerIdentityMismatchCode));
  });

  test('it announces once when the mismatch cannot be recovered', () async {
    final body = jsonEncode({'code': kCustomerIdentityMismatchCode});
    final inner = MockClient((_) async => http.Response(body, 403));

    var announcements = 0;
    final sub = onCustomerIdentityMismatch.listen((_) => announcements++);

    await _send(inner, '${_base}api/a');
    await _send(inner, '${_base}api/b');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(announcements, 1, reason: 'at most once per app run');
  });

  test('an unrelated 403 is never treated as an identity mismatch', () async {
    final inner = MockClient((_) async => http.Response('{"code":"SOMETHING_ELSE"}', 403));

    var announcements = 0;
    final sub = onCustomerIdentityMismatch.listen((_) => announcements++);

    final res = await _send(inner, '${_base}api/x');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(res.statusCode, 403);
    expect(res.body, contains('SOMETHING_ELSE'));
    expect(announcements, 0);
  });

  test('a 403 from ccxt is passed straight through, never replayed', () async {
    final body = jsonEncode({'code': kCustomerIdentityMismatchCode});
    var calls = 0;
    final inner = MockClient((_) async {
      calls++;
      return http.Response(body, 403);
    });

    var announcements = 0;
    final sub = onCustomerIdentityMismatch.listen((_) => announcements++);

    final res = await _send(inner, 'https://ccxt.example.com/order');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(res.statusCode, 403);
    expect(calls, 1, reason: 'ccxt must never be replayed');
    expect(announcements, 0);
  });
}
