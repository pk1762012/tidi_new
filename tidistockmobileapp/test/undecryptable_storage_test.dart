// Tidi's top Crashlytics issue: Android secure storage written under another
// Keystore key throws BAD_DECRYPT on every read (resolveUserEmail, every 10 s).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';

void main() {
  test('recognises the Android Keystore decrypt failures', () {
    final e = PlatformException(
      code: 'Exception encountered',
      message: 'read',
      details: 'javax.crypto.BadPaddingException: error:1e000065:Cipher functions:OPENSSL_internal:BAD_DECRYPT',
    );
    expect(AqApiService.isUndecryptableStorageError(e), isTrue);
    expect(AqApiService.isUndecryptableStorageError(Exception('AEADBadTagException')), isTrue);
  });

  test('leaves unrelated errors alone', () {
    expect(AqApiService.isUndecryptableStorageError(Exception('SocketException')), isFalse);
  });
}
