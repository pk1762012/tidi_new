import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/utils/broker_persistence_check.dart';
import 'package:tidistockmobileapp/service/BrokerSessionService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'ReviewBrokerRecordsSheet.dart';

/// Handles OAuth / publisher-login broker connections via WebView.
///
/// Broker-specific flows:
///   - Zerodha:       CCXT POST /zerodha/login-url → Kite login → exchange token
///   - Angel One:     SmartAPI publisher-login URL → callback with auth_token
///   - Axis:          CCXT POST /axis/login-url → SSO redirect → ssoId → axis/callback
///   - Groww:         CCXT GET /groww/login/oauth → OAuth redirect → callback with access_token
///   - Others:        aq_backend POST /api/{broker}/update-key → OAuth → callback
class BrokerAuthPage extends StatefulWidget {
  final String email;
  final String brokerName;

  const BrokerAuthPage({
    super.key,
    required this.email,
    required this.brokerName,
  });

  @override
  State<BrokerAuthPage> createState() => _BrokerAuthPageState();
}

class _BrokerAuthPageState extends State<BrokerAuthPage> {
  String _status = 'loading'; // loading, webview, success, error
  String? _errorMessage;
  late WebViewController _webViewController;
  bool _callbackHandled = false;

  String get _brokerLower => widget.brokerName.toLowerCase();
  bool get _isZerodha => _brokerLower == 'zerodha';
  bool get _isAngelOne => _brokerLower == 'angel one' || _brokerLower == 'angelone';
  bool get _isGroww => _brokerLower == 'groww';
  bool get _isAxis => _brokerLower == 'axis securities' || _brokerLower == 'axis';
  bool get _isAliceBlue => _brokerLower == 'aliceblue';
  bool get _isDhan => _brokerLower == 'dhan';

  @override
  void initState() {
    super.initState();
    _initiateBrokerAuth();
  }

  Future<void> _initiateBrokerAuth() async {
    try {
      String? loginUrl;

      if (_isZerodha) {
        loginUrl = await _getZerodhaLoginUrl();
      } else if (_isAngelOne) {
        loginUrl = await _getAngelOneLoginUrl();
      } else if (_isAxis) {
        loginUrl = await _getAxisLoginUrl();
      } else if (_isAliceBlue) {
        loginUrl = await _getAliceBlueLoginUrl();
      } else if (_isGroww) {
        loginUrl = await _getGrowwLoginUrl();
      } else if (_isDhan) {
        loginUrl = _getDhanLoginUrl();
      } else {
        loginUrl = await _getGenericLoginUrl();
      }

      debugPrint('[BrokerAuth] loginUrl for ${widget.brokerName}: ${loginUrl?.substring(0, (loginUrl?.length ?? 0).clamp(0, 100))}...');

      if (loginUrl != null && loginUrl.startsWith('http')) {
        setState(() => _status = 'webview');
        _setupWebView(loginUrl);
      } else {
        setState(() {
          _status = 'error';
          _errorMessage = 'Invalid login URL received from server.';
        });
      }
    } catch (e) {
      debugPrint('[BrokerAuth] ERROR: $e');
      setState(() {
        _status = 'error';
        _errorMessage = e.toString().contains('SocketException') ||
                e.toString().contains('TimeoutException')
            ? 'Network error. Please check your connection.'
            : 'Connection failed. Please try again.';
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Broker-specific login URL generators
  // ---------------------------------------------------------------------------

  /// Zerodha: CCXT POST /zerodha/login-url with company API key.
  Future<String?> _getZerodhaLoginUrl() async {
    final response = await AqApiService.instance.getZerodhaLoginUrl();
    debugPrint('[BrokerAuth:Zerodha] login-url status=${response.statusCode}');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return data is String && data.startsWith('http') ? data : null;
      }

      // Direct URL fields
      final loginUrl = data['loginUrl'] ?? data['login_url'];
      if (loginUrl is String) return loginUrl;

      // Nested response — may be a Map with loginUrl key, or a plain URL string
      final resp = data['response'];
      if (resp is String) return resp;
      if (resp is Map) return resp['loginUrl'] ?? resp['login_url'];

      return null;
    }
    debugPrint('[BrokerAuth:Zerodha] FAILED: ${response.statusCode} ${response.body}');
    return null;
  }

  /// Angel One: SmartAPI publisher login — dual approach matching web's
  /// brokerAuth.js getAngelOneLoginUrl():
  /// 1. Try nonce registration with centralized callback server
  /// 2. If nonce registration succeeds, use nonce as state (simpler)
  /// 3. If fails, fall back to full base64-encoded state JSON
  Future<String> _getAngelOneLoginUrl() async {
    final apiKey = dotenv.env['ANGEL_ONE_API_KEY'] ?? 'MSthREMz';
    final nonce = _generateNonce();

    // Try nonce-based approach first (matching web useNonceFallback=true)
    final registeredNonce = await AqApiService.instance.registerBrokerCallback(
      broker: 'angelone',
      nonce: nonce,
    );

    if (registeredNonce != null) {
      // Nonce registered — use it as state (simpler, backend can lookup)
      return 'https://smartapi.angelbroking.com/publisher-login?api_key=$apiKey&state=$registeredNonce';
    }

    // Fallback: full base64 state (matching web getAngelOneLoginUrlSync)
    final state = _generateOAuthState('angelone');
    return 'https://smartapi.angelbroking.com/publisher-login?api_key=$apiKey&state=${Uri.encodeComponent(state)}';
  }

  /// Generate a random nonce matching web's generateNonce().
  String _generateNonce() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final hash = widget.email.hashCode.toRadixString(36);
    return '${now.toRadixString(36)}$hash${now % 10000}';
  }

  /// Generate base64-encoded OAuth state matching web's generateState().
  /// Contains origin info for callback routing.
  String _generateOAuthState(String broker, {String returnPath = '/stock-recommendation'}) {
    final stateData = {
      'origin': 'https://${AqApiService.instance.advisorSubdomain}.alphaquark.in',
      'broker': broker,
      'returnPath': returnPath,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'nonce': _generateNonce(),
    };
    return base64Encode(utf8.encode(jsonEncode(stateData)));
  }

  /// Axis Securities: SSO login via CCXT POST /axis/login-url.
  /// Matches prod AxisConnection.js: gets redirect URL from server.
  Future<String?> _getAxisLoginUrl() async {
    final redirectUrl = AqApiService.instance.brokerRedirectUrl;
    final response = await AqApiService.instance.axisGetLoginUrl(redirectUrl: redirectUrl);
    debugPrint('[BrokerAuth:Axis] login-url status=${response.statusCode}');
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['data']?['redirectURL'] ?? data['data']?['loginUrl'] ?? data['loginUrl'];
    }
    debugPrint('[BrokerAuth:Axis] FAILED: ${response.statusCode} ${response.body}');
    return null;
  }

  /// AliceBlue: OAuth redirect — registers nonce first (matching web).
  /// AliceBlue doesn't pass state back, so nonce registration is essential.
  Future<String> _getAliceBlueLoginUrl() async {
    final nonce = _generateNonce();

    // Register nonce with centralized callback (matching web registerCallback)
    await AqApiService.instance.registerBrokerCallback(
      broker: 'AliceBlue',
      nonce: nonce,
    );

    return 'https://ant.aliceblueonline.com/?appcode=7WMf5NotZe';
  }

  /// Groww: CCXT GET /groww/login/oauth → returns redirect URL.
  Future<String?> _getGrowwLoginUrl() async {
    final response = await AqApiService.instance.getGrowwOAuthUrl();
    debugPrint('[BrokerAuth:Groww] OAuth status=${response.statusCode}');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data is! Map) {
        return data is String && data.startsWith('http') ? data : null;
      }

      final loginUrl = data['loginUrl'] ?? data['login_url'] ??
          data['redirectUrl'] ?? data['redirect_url'];
      if (loginUrl is String) return loginUrl;

      final resp = data['response'];
      if (resp is String) return resp;
      if (resp is Map) return resp['loginUrl'] ?? resp['login_url'];

      return null;
    }
    // Groww CCXT may return a 302 redirect — check Location header
    final location = response.headers['location'];
    if (location != null && location.startsWith('http')) return location;

    debugPrint('[BrokerAuth:Groww] FAILED: ${response.statusCode} ${response.body}');
    return null;
  }

  /// Dhan: Partner OAuth via CCXT GET /dhan/login.
  /// Matching web's getDhanLoginUrl() in brokerAuth.js.
  /// The CCXT endpoint generates a partner consent, redirects user to Dhan's
  /// login page, and on success redirects back with dhan_client_id + dhan_access_token.
  String _getDhanLoginUrl() {
    final ccxtUrl = AqApiService.instance.ccxtUrl;
    final origin = 'https://${AqApiService.instance.advisorSubdomain}.alphaquark.in';
    final returnPath = '/stock-recommendation';
    return '${ccxtUrl}dhan/login?origin=${Uri.encodeComponent(origin)}&returnPath=${Uri.encodeComponent(returnPath)}';
  }

  /// Generic: aq_backend POST /api/{broker}/update-key.
  Future<String?> _getGenericLoginUrl() async {
    final uid = await AqApiService.instance.getUserObjectId(widget.email) ?? widget.email;
    final response = await AqApiService.instance.getBrokerLoginUrl(
      broker: widget.brokerName,
      uid: uid,
      apiKey: '',
      secretKey: '',
      redirectUrl: 'https://tidiwealth.app/broker-callback',
    );

    debugPrint('[BrokerAuth] getBrokerLoginUrl status=${response.statusCode}');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['response']?['loginUrl'] ??
          data['response']?['login_url'] ??
          data['loginUrl'] ??
          (data['response'] is String ? data['response'] : null);
    }
    debugPrint('[BrokerAuth] FAILED: ${response.statusCode} ${response.body}');
    return null;
  }

  // ---------------------------------------------------------------------------
  // WebView setup & callback detection
  // ---------------------------------------------------------------------------

  void _setupWebView(String url) {
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            debugPrint('[BrokerAuth:WebView] nav → ${request.url.substring(0, request.url.length.clamp(0, 120))}');
            if (_isCallbackUrl(request.url)) {
              _handleAuthCallback(request.url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (url) {
            if (_isCallbackUrl(url)) {
              _handleAuthCallback(url);
              return;
            }
            // Detect JSON error responses rendered as plain text by the broker
            // (e.g. Zerodha returns {"status":"error","message":"Invalid or expired..."})
            _checkForJsonErrorPage();
          },
          onWebResourceError: (error) {
            if (error.url != null && _isCallbackUrl(error.url!)) {
              _handleAuthCallback(error.url!);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(url));
  }

  /// Check if the loaded page is a raw JSON error response from the broker.
  /// Some brokers (Zerodha, etc.) return JSON instead of an HTML login page
  /// when the session is expired or invalid.
  void _checkForJsonErrorPage() async {
    try {
      final bodyText = await _webViewController.runJavaScriptReturningResult(
        'document.body ? document.body.innerText : ""',
      );
      final text = bodyText is String
          ? bodyText.replaceAll(RegExp(r'^"|"$'), '') // strip wrapping quotes
          : bodyText.toString();
      if (text.isEmpty) return;

      // Check if the page content looks like a JSON error
      final trimmed = text.trim();
      if (trimmed.startsWith('{') && trimmed.contains('"status"') && trimmed.contains('"error"')) {
        try {
          final data = jsonDecode(trimmed);
          if (data is Map && data['status'] == 'error') {
            final msg = data['message'] ?? 'Authentication failed.';
            debugPrint('[BrokerAuth] Detected JSON error page: $msg');
            if (mounted) {
              setState(() {
                _status = 'error';
                _errorMessage = msg.toString();
              });
            }
          }
        } catch (_) {
          // Not valid JSON, ignore
        }
      }
    } catch (e) {
      // JS execution failed, ignore
      debugPrint('[BrokerAuth] _checkForJsonErrorPage JS error: $e');
    }
  }

  bool _isCallbackUrl(String url) {
    return url.contains('broker-callback') ||
        url.contains('request_token') ||
        url.contains('auth_token') ||
        url.contains('auth_code') ||
        url.contains('access_token') ||
        url.contains('status=success') ||
        url.contains('user_broker=AliceBlue') ||
        url.contains('dhan_client_id') ||
        url.contains('stock-recommendation') ||
        url.contains('zerodha/callback') ||
        url.contains('motilal-oswal/callback') ||
        url.contains('icici/auth-callback') ||
        url.contains('api/deploy/broker/callback');
  }

  // ---------------------------------------------------------------------------
  // Callback handling
  // ---------------------------------------------------------------------------

  Future<void> _handleAuthCallback(String callbackUrl) async {
    if (_callbackHandled) return;
    _callbackHandled = true;

    setState(() => _status = 'loading');

    try {
      final uri = Uri.parse(callbackUrl);

      // Axis Securities returns ssoId from SSO redirect
      if (_isAxis) {
        final ssoId = uri.queryParameters['ssoId'] ?? uri.queryParameters['spSsoId'];
        if (ssoId != null) {
          await _handleAxisCallback(ssoId);
          return;
        }
      }

      // Angel One returns auth_token directly
      if (_isAngelOne) {
        final authToken = uri.queryParameters['auth_token'] ??
            uri.queryParameters['jwtToken'] ??
            uri.queryParameters['token'];
        if (authToken != null) {
          await _handleAngelOneCallback(authToken);
          return;
        }
      }

      // Zerodha returns request_token
      final requestToken = uri.queryParameters['request_token'] ??
          uri.queryParameters['auth_code'] ??
          uri.queryParameters['code'];

      if (_isZerodha && requestToken != null) {
        await _handleZerodhaCallback(requestToken);
        return;
      }

      // AliceBlue returns user_broker=AliceBlue&status=0&access_token=...&client_id=...
      // Matching prod connectBroker.js lines 259-335
      if (_isAliceBlue) {
        final status = uri.queryParameters['status'];
        final accessToken = uri.queryParameters['access_token'];
        final clientId = uri.queryParameters['client_id'];

        if (status == '0' && accessToken != null && clientId != null) {
          await _handleAliceBlueCallback(accessToken, clientId);
          return;
        }
        // status == '1' means connection failed
        final errorMsg = uri.queryParameters['error'] ?? 'AliceBlue authentication failed.';
        setState(() {
          _status = 'error';
          _errorMessage = errorMsg;
        });
        return;
      }

      // Groww returns access_token (RGX uses queryParams.access_token)
      if (_isGroww) {
        final accessToken = uri.queryParameters['access_token'] ??
            uri.queryParameters['jwtToken'] ??
            requestToken;
        final status = uri.queryParameters['status'];
        if (accessToken != null && (status == null || status == '0')) {
          await _handleGrowwCallback(accessToken);
          return;
        }
        if (status != null && status != '0') {
          setState(() {
            _status = 'error';
            _errorMessage = 'Groww authentication was denied or failed.';
          });
          return;
        }
      }

      // Dhan Partner OAuth returns dhan_client_id + dhan_access_token
      // Matching prod connectBroker.js lines 265-338
      if (_isDhan) {
        final dhanClientId = uri.queryParameters['dhan_client_id'];
        final dhanAccessToken = uri.queryParameters['dhan_access_token'];
        if (dhanClientId != null && dhanAccessToken != null) {
          await _handleDhanCallback(dhanClientId, dhanAccessToken);
          return;
        }
        final error = uri.queryParameters['error'];
        if (error != null) {
          setState(() {
            _status = 'error';
            _errorMessage = Uri.decodeComponent(error);
          });
          return;
        }
      }

      // Generic: request_token or auth_code
      if (requestToken != null) {
        await _handleGenericCallback(requestToken);
        return;
      }

      // Check for auth_token in URL (Angel One fallback)
      final authToken = uri.queryParameters['auth_token'];
      if (authToken != null) {
        await _handleAngelOneCallback(authToken);
        return;
      }

      // Check for status=success
      if (uri.queryParameters['status'] == 'success') {
        await _onConnectionSuccess();
        return;
      }

      setState(() {
        _status = 'error';
        _errorMessage = 'Authentication failed. No token received.';
      });
    } catch (e) {
      debugPrint('[BrokerAuth] callback error: $e');
      setState(() {
        _status = 'error';
        _errorMessage = 'Failed to complete broker authentication.';
      });
    }
  }

  /// Zerodha: exchange request_token → gen-access-token → save to DB.
  Future<void> _handleZerodhaCallback(String requestToken) async {
    debugPrint('[BrokerAuth:Zerodha] exchanging request_token...');

    // Company-level Zerodha API key (needed for Kite basket orders)
    final zerodhaApiKey = dotenv.env['ZERODHA_API_KEY'] ??
        dotenv.env['REACT_APP_ZERODHA_API_KEY'] ?? '';

    final tokenResp = await AqApiService.instance.exchangeZerodhaToken(
      requestToken: requestToken,
    );

    debugPrint('[BrokerAuth:Zerodha] gen-access-token status=${tokenResp.statusCode}');

    if (tokenResp.statusCode == 200) {
      final tokenData = jsonDecode(tokenResp.body);
      final accessToken = tokenData['access_token'] ??
          tokenData['jwtToken'] ??
          tokenData['response']?['access_token'];

      // Save via ObjectId-based connect
      final uid = await AqApiService.instance.getUserObjectId(widget.email);
      if (uid != null) {
        await AqApiService.instance.connectCredentialBroker(
          uid: uid,
          userBroker: 'Zerodha',
          credentials: {
            'jwtToken': accessToken ?? requestToken,
            'apiKey': zerodhaApiKey,
          },
        );
      }

      // Also save via email-based connect as fallback
      await AqApiService.instance.connectBrokerByEmail(
        email: widget.email,
        broker: 'Zerodha',
        brokerData: {
          'jwtToken': accessToken ?? requestToken,
          'request_token': requestToken,
          'apiKey': zerodhaApiKey,
          'status': 'connected',
        },
      );

      await _onConnectionSuccess();
    } else {
      // Token exchange failed — still save the request_token
      debugPrint('[BrokerAuth:Zerodha] token exchange failed, saving request_token');
      await AqApiService.instance.connectBrokerByEmail(
        email: widget.email,
        broker: 'Zerodha',
        brokerData: {
          'request_token': requestToken,
          'apiKey': zerodhaApiKey,
          'status': 'connected',
        },
      );
      await _onConnectionSuccess();
    }
  }

  /// Angel One: save auth_token via PUT /api/user/connect-broker.
  /// Matches RGX AngleoneBookingModal.js: fetches userDetails for ddpi_status.
  Future<void> _handleAngelOneCallback(String authToken) async {
    debugPrint('[BrokerAuth:AngelOne] saving auth_token...');
    final apiKey = dotenv.env['ANGEL_ONE_API_KEY'] ?? 'MSthREMz';

    // Fetch user details for dynamic ddpi_status (matching RGX)
    final userDetails = await AqApiService.instance.getUserDetails(widget.email);
    final ddpiStatus = userDetails?['ddpi_status'] ?? 'empty';

    // Save via ObjectId-based connect (primary method)
    final uid = userDetails?['_id'] as String?;
    if (uid != null) {
      final saveResp = await AqApiService.instance.connectCredentialBroker(
        uid: uid,
        userBroker: 'Angel One',
        credentials: {
          'jwtToken': authToken,
          'apiKey': apiKey,
          'ddpi_status': ddpiStatus,
        },
      );
      debugPrint('[BrokerAuth:AngelOne] connect-broker status=${saveResp.statusCode}');
    }

    // Also save via email-based connect as fallback
    await AqApiService.instance.connectBrokerByEmail(
      email: widget.email,
      broker: 'Angel One',
      brokerData: {
        'jwtToken': authToken,
        'apiKey': apiKey,
        'ddpi_status': ddpiStatus,
        'status': 'connected',
      },
    );

    await _onConnectionSuccess();
  }

  /// Axis Securities: exchange ssoId via CCXT POST /axis/callback → save tokens.
  /// Matches prod connectBroker.js Axis SSO callback flow.
  Future<void> _handleAxisCallback(String ssoId) async {
    debugPrint('[BrokerAuth:Axis] exchanging ssoId...');

    final callbackResp = await AqApiService.instance.axisCallback(ssoId: ssoId);
    debugPrint('[BrokerAuth:Axis] axis/callback status=${callbackResp.statusCode}');

    if (callbackResp.statusCode == 200) {
      final data = jsonDecode(callbackResp.body);
      final respData = data['data'] ?? data;

      final authToken = respData['authToken'] is Map
          ? respData['authToken']['token']
          : respData['authToken']?.toString();
      final refreshToken = respData['refreshToken'] is Map
          ? respData['refreshToken']['token']
          : (respData['refreshToken']?.toString() ?? '');
      final subAccountId = respData['accounts']?[0]?['subAccountId'] ??
          respData['metadata']?['accounts']?[0]?['subAccountId'] ??
          '';

      if (authToken == null || authToken.isEmpty || subAccountId.isEmpty) {
        setState(() {
          _status = 'error';
          _errorMessage = 'Missing credentials from Axis SSO response.';
        });
        return;
      }

      // Save via ObjectId-based connect
      final uid = await AqApiService.instance.getUserObjectId(widget.email);
      if (uid != null) {
        await AqApiService.instance.connectCredentialBroker(
          uid: uid,
          userBroker: 'Axis Securities',
          credentials: {
            'jwtToken': authToken,
            'clientCode': subAccountId,
            'secretKey': refreshToken,
          },
        );
      }

      // Also save via email-based connect as fallback
      await AqApiService.instance.connectBrokerByEmail(
        email: widget.email,
        broker: 'Axis Securities',
        brokerData: {
          'jwtToken': authToken,
          'clientCode': subAccountId,
          'secretKey': refreshToken,
          'status': 'connected',
        },
      );

      await _onConnectionSuccess();
    } else {
      debugPrint('[BrokerAuth:Axis] callback failed: ${callbackResp.body}');
      setState(() {
        _status = 'error';
        _errorMessage = 'Axis Securities authentication failed. Please try again.';
      });
    }
  }

  /// Groww: save access token via connect-broker.
  Future<void> _handleGrowwCallback(String authCode) async {
    debugPrint('[BrokerAuth:Groww] saving auth_code...');

    final uid = await AqApiService.instance.getUserObjectId(widget.email);
    if (uid != null) {
      await AqApiService.instance.connectCredentialBroker(
        uid: uid,
        userBroker: 'Groww',
        credentials: {
          'jwtToken': authCode,
        },
      );
    }

    await AqApiService.instance.connectBrokerByEmail(
      email: widget.email,
      broker: 'Groww',
      brokerData: {
        'jwtToken': authCode,
        'status': 'connected',
      },
    );

    await _onConnectionSuccess();
  }

  /// AliceBlue: save OAuth access_token + client_id.
  /// Matching prod connectBroker.js: PUT api/user/connect-broker with jwtToken + clientCode.
  Future<void> _handleAliceBlueCallback(String accessToken, String clientId) async {
    debugPrint('[BrokerAuth:AliceBlue] saving access_token + client_id...');

    final uid = await AqApiService.instance.getUserObjectId(widget.email);
    if (uid != null) {
      await AqApiService.instance.connectCredentialBroker(
        uid: uid,
        userBroker: 'AliceBlue',
        credentials: {
          'jwtToken': accessToken,
          'clientCode': clientId,
        },
      );
    }

    await AqApiService.instance.connectBrokerByEmail(
      email: widget.email,
      broker: 'AliceBlue',
      brokerData: {
        'jwtToken': accessToken,
        'clientCode': clientId,
        'status': 'connected',
      },
    );

    await _onConnectionSuccess();
  }

  /// Dhan: save partner OAuth credentials (dhan_client_id + dhan_access_token).
  /// Matching prod connectBroker.js Dhan OAuth callback (lines 265-338):
  /// PUT /api/user/connect-broker with clientCode + jwtToken.
  Future<void> _handleDhanCallback(String clientId, String accessToken) async {
    debugPrint('[BrokerAuth:Dhan] saving dhan_client_id + dhan_access_token...');

    final uid = await AqApiService.instance.getUserObjectId(widget.email);
    if (uid != null) {
      await AqApiService.instance.connectCredentialBroker(
        uid: uid,
        userBroker: 'Dhan',
        credentials: {
          'clientCode': clientId,
          'jwtToken': accessToken,
        },
      );
    }

    await AqApiService.instance.connectBrokerByEmail(
      email: widget.email,
      broker: 'Dhan',
      brokerData: {
        'clientCode': clientId,
        'jwtToken': accessToken,
        'status': 'connected',
      },
    );

    await _onConnectionSuccess();
  }

  /// Generic: send request_token to aq_backend.
  Future<void> _handleGenericCallback(String requestToken) async {
    final response = await AqApiService.instance.connectBroker(
      email: widget.email,
      broker: widget.brokerName,
      brokerData: {
        'request_token': requestToken,
        'status': 'connected',
      },
    );

    if (response.statusCode == 200) {
      await _onConnectionSuccess();
    } else {
      setState(() {
        _status = 'error';
        _errorMessage = 'Failed to save broker connection. Please try again.';
      });
    }
  }

  Future<void> _onConnectionSuccess() async {
    // Verify AlphaQuark actually SAVED the session before announcing
    // success. A broker callback landing (e.g. Kite re-auth from still-
    // valid cookies) proves the broker login — not the persistence.
    // Fail CLOSED only on a record that was read and contradicts; an
    // unreadable record proceeds (see lib/utils/broker_persistence_check.dart,
    // port of Alphab2bapp 2026-09-17 1d5a943 / feafe73).
    final check = await verifyLegacyPersistedBrokerConnection(
      email: widget.email,
      broker: widget.brokerName,
    );
    if (!mounted) return;
    if (check.contradicted) {
      setState(() {
        _status = 'error';
        _errorMessage =
            'Connection could not be verified. ${widget.brokerName} login '
            'completed, but the saved broker connection could not be '
            'confirmed. Please retry now or reconnect later.';
      });
      return;
    }

    CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
    AqApiService.instance.invalidateUserCache();
    // Clear "no broker" preference since user just connected one
    AqApiService.instance.setNoBrokerPreference(false);
    await BrokerSessionService.instance.saveSessionTime(widget.brokerName);

    // Switch model portfolios to the newly connected broker.
    // This must always happen so the user's portfolios are associated
    // with the new broker — matching prod flow.
    await AqApiService.instance.changeBrokerModelPortfolio(
      email: widget.email,
      broker: widget.brokerName,
    );

    setState(() => _status = 'success');
    await Future.delayed(const Duration(seconds: 1));
    if (!mounted) return;

    // Show broker records migration sheet (matching prod ReviewBrokerRecordsModal)
    await ReviewBrokerRecordsSheet.show(
      context,
      userEmail: widget.email,
      newBroker: widget.brokerName,
    );

    if (mounted) Navigator.pop(context, true);
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "Connect ${widget.brokerName}",
      child: _buildContent(),
    );
  }

  Widget _buildBrokerLogo({double size = 48}) {
    final config = BrokerRegistry.getByName(widget.brokerName);
    if (config == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.asset(
        config.logoAsset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildContent() {
    switch (_status) {
      case 'loading':
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text("Connecting to broker...",
                  style: TextStyle(fontSize: 16, color: Colors.grey)),
            ],
          ),
        );

      case 'webview':
        return WebViewWidget(controller: _webViewController);

      case 'success':
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildBrokerLogo(),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check_circle, size: 60, color: Colors.green.shade400),
              ),
              const SizedBox(height: 20),
              const Text("Broker Connected!",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text("${widget.brokerName} has been connected successfully.",
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                  textAlign: TextAlign.center),
            ],
          ),
        );

      case 'error':
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildBrokerLogo(),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.error_outline, size: 60, color: Colors.red.shade400),
                ),
                const SizedBox(height: 20),
                const Text("Connection Failed",
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(_errorMessage ?? "Something went wrong.",
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                    textAlign: TextAlign.center),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    _callbackHandled = false;
                    setState(() => _status = 'loading');
                    _initiateBrokerAuth();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text("Retry", style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );

      default:
        return const SizedBox.shrink();
    }
  }
}
