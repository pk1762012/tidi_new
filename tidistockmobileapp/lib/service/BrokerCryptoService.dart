import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encrypt_lib;

/// Replicates the CryptoJS.AES.encrypt(value, "ApiKeySecret") behavior
/// used in the RGX web app's checkValidApiAnSecret() function.
///
/// CryptoJS with a string passphrase uses OpenSSL's EVP_BytesToKey for
/// key derivation (MD5-based) and AES-256-CBC encryption.
/// Output format: Base64("Salted__" + 8-byte-salt + ciphertext)
class BrokerCryptoService {
  BrokerCryptoService._();
  static final BrokerCryptoService instance = BrokerCryptoService._();

  static const String _passphrase = 'ApiKeySecret';

  /// Encrypt a credential value using CryptoJS-compatible AES-256-CBC.
  /// Returns Base64 string identical to CryptoJS.AES.encrypt(value, "ApiKeySecret").toString()
  String encryptCredential(String plaintext) {
    final random = Random.secure();
    final salt = Uint8List(8);
    for (int i = 0; i < 8; i++) {
      salt[i] = random.nextInt(256);
    }

    final keyIv = _evpBytesToKey(
      utf8.encode(_passphrase),
      salt,
      32, // key length for AES-256
      16, // IV length for CBC
    );

    final key = encrypt_lib.Key(Uint8List.fromList(keyIv[0]));
    final iv = encrypt_lib.IV(Uint8List.fromList(keyIv[1]));
    final encrypter = encrypt_lib.Encrypter(
      encrypt_lib.AES(key, mode: encrypt_lib.AESMode.cbc),
    );

    final encrypted = encrypter.encryptBytes(utf8.encode(plaintext), iv: iv);

    // OpenSSL format: "Salted__" + salt + ciphertext
    final output = Uint8List(8 + 8 + encrypted.bytes.length);
    output.setAll(0, utf8.encode('Salted__'));
    output.setAll(8, salt);
    output.setAll(16, encrypted.bytes);

    return base64.encode(output);
  }

  /// Decrypt a credential value encrypted with CryptoJS.AES.encrypt(value, "ApiKeySecret").
  /// Mirrors the RGX checkValidApiAnSecret() decryption function in DdpiModal.js.
  String decryptCredential(String ciphertext) {
    final bytes = base64.decode(ciphertext);
    // OpenSSL format: "Salted__" (8 bytes) + salt (8 bytes) + ciphertext
    if (bytes.length < 16 ||
        String.fromCharCodes(bytes.sublist(0, 8)) != 'Salted__') {
      // Not encrypted (already plaintext) — return as-is
      return ciphertext;
    }
    final salt = bytes.sublist(8, 16);
    final encrypted = bytes.sublist(16);

    final keyIv = _evpBytesToKey(utf8.encode(_passphrase), salt, 32, 16);
    final key = encrypt_lib.Key(Uint8List.fromList(keyIv[0]));
    final iv = encrypt_lib.IV(Uint8List.fromList(keyIv[1]));
    final encrypter = encrypt_lib.Encrypter(
      encrypt_lib.AES(key, mode: encrypt_lib.AESMode.cbc),
    );

    return encrypter.decrypt(
      encrypt_lib.Encrypted(Uint8List.fromList(encrypted)),
      iv: iv,
    );
  }

  /// Read and decrypt stored broker credentials from a userDetails object
  /// (the shape returned by getUserDetails / getUser API). Finds the
  /// broker's entry in `connected_brokers[]` and returns plaintext
  /// fields ready to feed into a reconnect form / smart-reauth flow.
  ///
  /// Per-broker shape (mirror of Alphab2bapp `src/utils/brokerCredentials.js`):
  ///   - Kotak: `{apiKey, mpin, ucc, mobileNumber}` — apiKey + mpin
  ///     decrypted from connected_brokers entry; ucc + mobileNumber
  ///     plaintext. totp is one-time per 30s rotation, NEVER stored.
  ///   - Groww: `{apiKey, totpToken}` — both decrypted. totp_seed in
  ///     DB maps to totpToken in the modal/UI.
  ///   - Fyers: `{apiKey, secretKey, clientCode}` with FIELD-NAMING
  ///     INVERSION applied — DB-side `secretKey` (the OAuth secret)
  ///     maps to modal-side `apiKey`; DB-side `clientCode` (the
  ///     clientId) maps to modal-side `secretKey`. Mirror of
  ///     Alphab2bapp `f5c168d` Fyers branch in getStoredBrokerCreds.
  ///   - Default (Zerodha, Upstox, ICICI, HDFC, Motilal, Angel One,
  ///     Axis, Dhan, AliceBlue): `{apiKey, secretKey, clientCode}`
  ///     decrypted from the obvious slots.
  ///
  /// Returns null if userDetails is empty, the broker isn't in the
  /// list, or the apiKey entry is missing (can't proceed without it).
  StoredBrokerCreds? getStoredBrokerCreds(
    Map<String, dynamic>? userDetails,
    String brokerName,
  ) {
    if (userDetails == null || brokerName.isEmpty) return null;
    final list = userDetails['connected_brokers'];
    if (list is! List) return null;

    Map<String, dynamic>? entry;
    for (final item in list) {
      if (item is Map && item['broker'] == brokerName) {
        entry = Map<String, dynamic>.from(item);
        break;
      }
    }
    if (entry == null) return null;

    if (brokerName == 'Fyers') {
      // Field-naming inversion. Mobile legacy FyersConnect stores
      // DB-side `secretKey` for the OAuth secret (which the modal
      // labels as "API Key") and DB-side `clientCode` for the
      // clientId (which the modal labels as "Secret Key"). Without
      // this swap, smart-reauth's apiKey-non-empty guard rejects
      // every Fyers re-auth and falls through to the empty form.
      final inverted = StoredBrokerCreds(
        apiKey: _safeDecrypt(entry['secretKey']),
        secretKey: (entry['clientCode'] as String?) ?? '',
        clientCode: (entry['clientCode'] as String?) ?? '',
      );
      if (inverted.apiKey.isEmpty) return null;
      return inverted;
    }

    if (brokerName == 'Kotak') {
      // Kotak NEO has 5 form fields but mpin + totp are DELIBERATELY
      // never stored (security: mpin is a personal PIN; totp rotates
      // every 30s). Backend persists apiKey (encrypted) + clientCode
      // (=ucc) in connected_brokers[]. mobileNumber comes from the
      // user doc's top-level `phone_number` (read by the consumer
      // separately — see Phase3SdkConnectScreen._buildKotakSchemaOverride).
      //
      // Pre-fill scope: apiKey + ucc only from this method. User
      // still types mpin + totp every reconnect — best achievable for
      // a PIN-protected broker. Cuts re-entry from 5 fields to 2.
      // Mirror of Alphab2bapp `dc38554` Kotak prefill correctness fix
      // (corrected the earlier `f5c168d` over-fetch which decrypted
      // a non-existent mpin slot).
      final apiKey = _safeDecrypt(entry['apiKey']);
      if (apiKey.isEmpty) return null;
      return StoredBrokerCreds(
        apiKey: apiKey,
        ucc:
            (entry['ucc'] as String?) ?? (entry['clientCode'] as String?) ?? '',
        mobileNumber: (entry['mobileNumber'] as String?) ?? '',
      );
    }

    if (brokerName == 'Groww') {
      final apiKey = _safeDecrypt(entry['apiKey']);
      if (apiKey.isEmpty) return null;
      return StoredBrokerCreds(
        apiKey: apiKey,
        totpToken: _safeDecrypt(entry['totp_seed'] ?? entry['totpToken']),
      );
    }

    final apiKey = _safeDecrypt(entry['apiKey']);
    if (apiKey.isEmpty) return null;

    return StoredBrokerCreds(
      apiKey: apiKey,
      secretKey: _safeDecrypt(entry['secretKey']),
      clientCode: (entry['clientCode'] as String?) ?? '',
    );
  }

  String _safeDecrypt(dynamic value) {
    if (value is! String || value.isEmpty) return '';
    try {
      return decryptCredential(value);
    } catch (_) {
      return '';
    }
  }

  /// EVP_BytesToKey: derives key and IV from passphrase + salt using MD5.
  /// This matches the OpenSSL / CryptoJS key derivation algorithm.
  List<List<int>> _evpBytesToKey(
    List<int> password,
    List<int> salt,
    int keyLen,
    int ivLen,
  ) {
    final totalLen = keyLen + ivLen;
    final derivedBytes = <int>[];
    List<int> block = [];

    while (derivedBytes.length < totalLen) {
      final data = <int>[];
      if (block.isNotEmpty) {
        data.addAll(block);
      }
      data.addAll(password);
      data.addAll(salt);

      block = md5.convert(data).bytes;
      derivedBytes.addAll(block);
    }

    return [
      derivedBytes.sublist(0, keyLen),
      derivedBytes.sublist(keyLen, keyLen + ivLen),
    ];
  }
}

/// Plaintext broker credentials read out of `connected_brokers[]` and
/// decrypted via [BrokerCryptoService.getStoredBrokerCreds]. Handed to
/// the per-broker credential page via a [BrokerReauthConfig] so it can
/// skip the form and jump straight to the WebView step.
///
/// Per-broker shape (see [BrokerCryptoService.getStoredBrokerCreds]
/// docstring for the mapping):
///   - Default: apiKey + secretKey + clientCode
///   - Kotak:   apiKey + mpin + ucc + mobileNumber (no secretKey,
///              no clientCode — Kotak's TOTP form is its own shape)
///   - Groww:   apiKey + totpToken (just two fields)
///   - Fyers:   apiKey + secretKey + clientCode with the legacy
///              field-naming inversion already applied (DB secretKey
///              → modal apiKey; DB clientCode → modal secretKey)
class StoredBrokerCreds {
  /// Always set when the entry was decryptable; used as the smart-
  /// reauth gate (any consumer that finds apiKey empty falls back to
  /// the full form).
  final String apiKey;

  /// Default-shape brokers + Fyers (post-inversion). Empty string for
  /// Kotak / Groww which don't carry a secretKey.
  final String secretKey;

  /// Default-shape brokers + Fyers (== Fyers DB clientCode). Empty
  /// string for Kotak / Groww.
  final String clientCode;

  /// Kotak-only — decrypted MPIN.
  final String mpin;

  /// Kotak-only — plaintext UCC / Client ID.
  final String ucc;

  /// Kotak-only — plaintext stored mobile number (with or without
  /// `+91` prefix; the Kotak form normaliser handles either).
  final String mobileNumber;

  /// Groww-only — decrypted Base32 TOTP seed (stored DB-side as
  /// `totp_seed`; legacy modal labelled "TOTP Token").
  final String totpToken;

  const StoredBrokerCreds({
    required this.apiKey,
    this.secretKey = '',
    this.clientCode = '',
    this.mpin = '',
    this.ucc = '',
    this.mobileNumber = '',
    this.totpToken = '',
  });
}
