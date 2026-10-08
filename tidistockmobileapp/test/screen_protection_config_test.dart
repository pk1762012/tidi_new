import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/ScreenProtectionService.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    'com.tidi.tidistockmobileapp/screen_protection',
  );

  test(
    'compile-time switch selects the expected native window action',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });

      await ScreenProtectionService.instance.enableProtection();

      expect(
        calls.single.method,
        ScreenProtectionService.protectionEnabled
            ? 'enableProtection'
            : 'disableProtection',
      );

      if (ScreenProtectionService.protectionEnabled) {
        await ScreenProtectionService.instance.disableProtection();
        expect(calls.last.method, 'disableProtection');
      }

      messenger.setMockMethodCallHandler(channel, null);
    },
  );
}
