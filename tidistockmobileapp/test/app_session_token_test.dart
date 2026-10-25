// Server-issued app session tokens (AppSessionTokenService + the swap in
// AuthTokenHttpClient). Contract: aq_backend_github docs/APP_SESSION_TOKENS.md
// §2.9. No real keys: the static token is signed with a fake key/secret.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:tidistockmobileapp/service/AppSessionTokenService.dart';
import 'package:tidistockmobileapp/service/AqCryptoService.dart';
import 'package:tidistockmobileapp/service/AuthTokenHttpClient.dart';
import 'package:tidistockmobileapp/service/publicPreloginRoutes.dart';

const _node = 'https://node.example.com/';
const _ccxt = 'https://ccxt.example.com/';

Map<String, String> _env({bool public = true, bool enabled = true}) => {
      'AQ_BACKEND_URL': _node,
      'AQ_CCXT_URL': _ccxt,
      'AQ_ADVISOR_SUBDOMAIN': 'tidi',
      'AQ_API_KEY': 'fake-public-key',
      'AQ_KEYS_PUBLIC': public ? 'true' : 'false',
      if (!enabled) 'AQ_APP_SESSION_TOKENS': 'false',
    };

String _static() =>
    AqCryptoService.instance.encryptApiKey('fake-public-key', 'fake-secret');

class _Harness {
  _Harness({
    this.session = 'sess-1',
    int status = 200,
    Map<String, String>? env,
  })  : _status = status,
        _envMap = env ?? _env() {
    svc = AppSessionTokenService(
      readSession: () async => session,
      post: (url, headers) async {
        calls.add(headers);
        lastUrl = url;
        if (_status != 200) return http.Response('{}', _status);
        n += 1;
        return http.Response(
          jsonEncode({'success': true, 'token': 'issued-$n', 'expiresIn': 900, 'kid': 'k'}),
          200,
        );
      },
      now: () => clock,
      env: () => _envMap,
    );
  }

  String? session;
  final int _status;
  final Map<String, String> _envMap;
  late final AppSessionTokenService svc;
  final List<Map<String, String>> calls = [];
  Uri? lastUrl;
  int n = 0;
  DateTime clock = DateTime(2026, 10, 25, 12);
}

void main() {
  group('AppSessionTokenService', () {
    test('signed-in request on a protected route gets the issued token', () async {
      final h = _Harness();
      final t = await h.svc.upgradeTokenFor(
        'GET', Uri.parse('${_node}api/user/x@y.com'), _static());
      expect(t, 'issued-1');
      expect(h.lastUrl.toString(), '${_node}api/app-session/exchange');
      expect(h.calls.single['Authorization'], 'Bearer sess-1');
      expect(h.calls.single['X-Advisor-Subdomain'], 'tidi');
    });

    test('reuses the token until it nears expiry, then refreshes', () async {
      final h = _Harness();
      final url = Uri.parse('${_ccxt}rebalance/x');
      expect(await h.svc.upgradeTokenFor('POST', url, _static()), 'issued-1');
      h.clock = h.clock.add(const Duration(minutes: 5));
      expect(await h.svc.upgradeTokenFor('POST', url, _static()), 'issued-1');
      expect(h.calls.length, 1);
      h.clock = h.clock.add(const Duration(minutes: 9)); // 1 min left
      expect(await h.svc.upgradeTokenFor('POST', url, _static()), 'issued-2');
    });

    test('a different session (sign-out + sign-in) never reuses the old token', () async {
      final h = _Harness();
      final url = Uri.parse('${_node}api/user/x');
      expect(await h.svc.upgradeTokenFor('GET', url, _static()), 'issued-1');
      h.session = 'sess-2';
      h.clock = h.clock.add(AppSessionTokenService.sessionCacheTtl);
      expect(await h.svc.upgradeTokenFor('GET', url, _static()), 'issued-2');
      expect(h.calls.last['Authorization'], 'Bearer sess-2');
    });

    test('signed out: nothing changes and no exchange is attempted', () async {
      final h = _Harness(session: null);
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/user/x'), _static()), isNull);
      expect(h.calls, isEmpty);
    });

    test('only the app\'s own static token on our own bases is upgraded', () async {
      final h = _Harness();
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('https://other.example.com/x'), _static()), isNull);
      final foreign = AqCryptoService.instance.encryptApiKey('someone-else', 's');
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/x'), foreign), isNull);
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/x'), null), isNull);
      expect(h.calls, isEmpty);
    });

    test('no token + protected route + public pair => APP_SESSION_REQUIRED', () async {
      final h = _Harness(status: 401);
      expect(
        () => h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/user/x'), _static()),
        throwsA(isA<AppSessionRequiredException>()
            .having((e) => e.code, 'code', kAppSessionRequiredCode)),
      );
    });

    test('no token but a public route => sent unchanged', () async {
      final h = _Harness(status: 401);
      expect(
        await h.svc.upgradeTokenFor(
          'GET', Uri.parse('${_node}api/admin/plan/tidi/model%20portfolio/guest'), _static()),
        isNull,
      );
    });

    test('server has the feature off (404/503) => sent unchanged, backs off', () async {
      final h = _Harness(status: 404);
      final url = Uri.parse('${_node}api/user/x');
      expect(await h.svc.upgradeTokenFor('GET', url, _static()), isNull);
      expect(h.svc.serverDisabled, isTrue);
      final before = h.calls.length;
      expect(await h.svc.upgradeTokenFor('GET', url, _static()), isNull);
      expect(h.calls.length, before); // no hammering during the backoff
    });

    test('a build still carrying a non-public pair is never blocked', () async {
      final h = _Harness(status: 401, env: _env(public: false));
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/user/x'), _static()), isNull);
    });

    test('kill switch AQ_APP_SESSION_TOKENS=false disables the swap', () async {
      final h = _Harness(env: _env(enabled: false));
      expect(await h.svc.upgradeTokenFor('GET', Uri.parse('${_node}api/user/x'), _static()), isNull);
      expect(h.calls, isEmpty);
    });
  });

  group('AuthTokenHttpClient swap', () {
    test('replaces aq-encrypted-key on a signed-in Node request', () async {
      final h = _Harness();
      String? sent;
      final inner = MockClient((req) async {
        sent = req.headers['aq-encrypted-key'];
        return http.Response('{}', 200);
      });
      final client = AuthTokenHttpClient(inner, appSession: h.svc);
      final req = http.Request('GET', Uri.parse('${_node}api/user/x'))
        ..headers['aq-encrypted-key'] = _static();
      await client.send(req);
      expect(sent, 'issued-1');
    });

    test('APP_SESSION_REQUIRED surfaces to the caller and nothing is sent', () async {
      final h = _Harness(status: 401);
      var sentCount = 0;
      final inner = MockClient((_) async {
        sentCount++;
        return http.Response('{}', 200);
      });
      final client = AuthTokenHttpClient(inner, appSession: h.svc);
      final req = http.Request('POST', Uri.parse('${_ccxt}rebalance/calculate'))
        ..headers['aq-encrypted-key'] = _static();
      await expectLater(client.send(req), throwsA(isA<AppSessionRequiredException>()));
      expect(sentCount, 0);
    });
  });

  group('public route list (parity with the server)', () {
    bool pub(String m, String url) =>
        isPublicPreloginRoute(m, url, nodeBase: _node, ccxtBase: _ccxt);

    test('patterns', () {
      expect(pub('GET', '${_node}api/admin/plan/tidi/model%20portfolio/guest'), isTrue);
      expect(pub('GET', '${_node}api/get-landing-page/abc'), isTrue);
      expect(pub('GET', '${_node}api/get-landing-page'), isTrue);
      expect(pub('POST', '${_node}api/admin/frontend-config'), isFalse);
      expect(pub('GET', '${_node}api/admin/plan/detail/1/advisor'), isFalse);
      expect(pub('GET', '${_node}api/user/x@y.com'), isFalse);
      expect(pub('GET', '${_ccxt}misc/expiry/'), isTrue);
      expect(pub('POST', '${_ccxt}rebalance/calculate'), isFalse);
      expect(pub('GET', 'https://elsewhere.example.com/api/admin/frontend-config'), isFalse);
    });
  });
}
