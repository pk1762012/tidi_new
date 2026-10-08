import 'package:flutter/services.dart';

class ScreenProtectionService {
  ScreenProtectionService._();
  static final ScreenProtectionService instance = ScreenProtectionService._();

  /// Compile-time release switch for Android FLAG_SECURE.
  ///
  /// Protection stays enabled unless a build explicitly passes:
  /// `--dart-define=SCREEN_PROTECTION_ENABLED=false`.
  static const bool protectionEnabled = bool.fromEnvironment(
    'SCREEN_PROTECTION_ENABLED',
    defaultValue: true,
  );

  static const _channel = MethodChannel(
    'com.tidi.tidistockmobileapp/screen_protection',
  );

  int _refCount = 0;

  Future<void> enableProtection() async {
    if (!protectionEnabled) {
      _refCount = 0;
      await _channel.invokeMethod('disableProtection');
      return;
    }

    _refCount++;
    if (_refCount == 1) {
      await _channel.invokeMethod('enableProtection');
    }
  }

  Future<void> disableProtection() async {
    if (!protectionEnabled) {
      _refCount = 0;
      await _channel.invokeMethod('disableProtection');
      return;
    }

    if (_refCount <= 0) {
      _refCount = 0;
      return;
    }
    _refCount--;
    if (_refCount == 0) {
      await _channel.invokeMethod('disableProtection');
    }
  }
}
