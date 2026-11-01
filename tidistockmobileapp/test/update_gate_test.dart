import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/service/UpdateCheckService.dart';
import 'package:tidistockmobileapp/widgets/force_update_screen.dart';

void main() {
  group('UpdateCheckService.decide', () {
    test('below the floor is mandatory even when latest is stale', () {
      final d = UpdateCheckService.decide(
          current: '3.0.10', latest: '2.9.9', min: '3.0.63', forceUpdate: false);
      expect(d.updateAvailable, isTrue);
      expect(d.isMandatory, isTrue);
    });

    test('at the floor with a newer latest is optional', () {
      final d = UpdateCheckService.decide(
          current: '3.0.63', latest: '3.0.64', min: '3.0.63', forceUpdate: false);
      expect(d.updateAvailable, isTrue);
      expect(d.isMandatory, isFalse);
    });

    test('up to date is no update', () {
      final d = UpdateCheckService.decide(
          current: '3.0.64', latest: '3.0.64', min: '3.0.63');
      expect(d.updateAvailable, isFalse);
      expect(d.isMandatory, isFalse);
    });

    test('no floor follows forceUpdate', () {
      expect(
          UpdateCheckService.decide(current: '3.0.1', latest: '3.0.2').isMandatory,
          isTrue);
      expect(
          UpdateCheckService.decide(
                  current: '3.0.1', latest: '3.0.2', forceUpdate: false)
              .isMandatory,
          isFalse);
    });
  });

  testWidgets('force update screen cannot be popped', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      home: const Scaffold(body: Text('home')),
    ));
    navKey.currentState!.push(MaterialPageRoute(
        builder: (_) => const ForceUpdateScreen(storeUrl: 'https://example.com')));
    await tester.pumpAndSettle();
    expect(find.text('Update Required'), findsOneWidget);

    await navKey.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Update Required'), findsOneWidget);
    expect(find.byKey(const Key('force_update_button')), findsOneWidget);
  });
}
