import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../models/broker_connection.dart';
import '../service/BrokerCryptoService.dart';

/// Builds broker-specific payload fields for the rebalance/calculate API.
///
/// Mirrors the web app's `buildBrokerPayloadFields()` in
/// `src/utils/rebalanceHelpers.js` (lines 57-123).
///
/// Each broker expects different field names for credentials. This function
/// returns a flat map that should be merged into the API request body.
Map<String, dynamic> buildBrokerPayloadFields({
  required String broker,
  required BrokerConnection credentials,
  String? angelOneApiKey,
}) {
  final decrypt = BrokerCryptoService.instance.decryptCredential;
  final brokerLower = broker.toLowerCase().trim();

  if (brokerLower.contains('iifl')) {
    return {
      if (credentials.clientCode != null) 'clientCode': credentials.clientCode,
    };
  }

  if (brokerLower.contains('icici')) {
    return {
      if (credentials.apiKey != null) 'apiKey': decrypt(credentials.apiKey!),
      if (credentials.secretKey != null)
        'secretKey': decrypt(credentials.secretKey!),
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('upstox')) {
    return {
      if (credentials.apiKey != null) 'apiKey': decrypt(credentials.apiKey!),
      if (credentials.secretKey != null)
        'apiSecret': decrypt(credentials.secretKey!),
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('angel')) {
    final envKey =
        angelOneApiKey ?? dotenv.env['ANGEL_ONE_API_KEY'] ?? 'MSthREMz';
    return {
      'apiKey': envKey,
      if (credentials.jwtToken != null) 'jwtToken': credentials.jwtToken,
    };
  }

  if (brokerLower == 'zerodha') {
    return {
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('dhan')) {
    return {
      if (credentials.clientCode != null) 'clientId': credentials.clientCode,
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('groww')) {
    return {
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('hdfc')) {
    return {
      if (credentials.apiKey != null) 'apiKey': decrypt(credentials.apiKey!),
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('kotak')) {
    return {
      if (credentials.apiKey != null)
        'consumerKey': decrypt(credentials.apiKey!),
      if (credentials.secretKey != null)
        'consumerSecret': decrypt(credentials.secretKey!),
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
      if (credentials.viewToken != null) 'viewToken': credentials.viewToken,
      if (credentials.sid != null) 'sid': credentials.sid,
      if (credentials.serverId != null) 'serverId': credentials.serverId,
    };
  }

  if (brokerLower.contains('alice')) {
    return {
      if (credentials.clientCode != null) 'clientId': credentials.clientCode,
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
      // AliceBlue apiKey is NOT decrypted (matches web rebalanceHelpers.js:107)
      if (credentials.apiKey != null) 'apiKey': credentials.apiKey,
    };
  }

  if (brokerLower.contains('fyers')) {
    return {
      if (credentials.clientCode != null) 'clientId': credentials.clientCode,
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
    };
  }

  if (brokerLower.contains('motilal')) {
    return {
      if (credentials.clientCode != null) 'clientCode': credentials.clientCode,
      if (credentials.jwtToken != null) 'accessToken': credentials.jwtToken,
      if (credentials.apiKey != null) 'apiKey': decrypt(credentials.apiKey!),
    };
  }

  // DummyBroker or unknown — no credentials needed
  return {};
}
