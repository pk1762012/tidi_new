import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/widgets/sheet_notice.dart';

/// Errors raised while a bottom sheet stays open must be visible ABOVE the
/// sheet. A page SnackBar is painted underneath it (AlphaPro had the same
/// class with toasts behind native modals, 2026-10-01).
void main() {
  testWidgets('showSheetNotice paints above an open bottom sheet', (
    tester,
  ) async {
    late BuildContext sheetContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (pageContext) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: pageContext,
                builder: (ctx) {
                  sheetContext = ctx;
                  return const SizedBox(
                    height: 400,
                    child: Center(child: Text('sheet body')),
                  );
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    showSheetNotice(sheetContext, 'Migration failed. Please try again.');
    await tester.pump();

    final notice = find.byKey(const Key('sheet-notice'));
    expect(notice, findsOneWidget);
    // Hit-testing at the notice's centre reaches the notice, not the sheet.
    expect(find.text('sheet body'), findsOneWidget);
    await tester.tap(notice);
    await tester.pump();
    expect(notice, findsNothing);
  });

  testWidgets('a notice disappears on its own', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    showSheetNotice(ctx, 'x', duration: const Duration(seconds: 2));
    await tester.pump();
    expect(find.byKey(const Key('sheet-notice')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('sheet-notice')), findsNothing);
  });

  test('sheet-open error paths use the notice, not a page SnackBar', () {
    String read(String f) =>
        File('lib/components/home/portfolio/$f').readAsStringSync();
    for (final entry in {
      'ReviewBrokerRecordsSheet.dart': [
        'Migration failed (',
        'Migration failed. Please try again.',
      ],
      'BrokerSelectionPage.dart': [
        'could not be confirmed yet',
        'Unable to continue without broker',
      ],
      'InvestInPlanSheet.dart': [
        'Could not submit your details',
        'Unable to start payment',
      ],
    }.entries) {
      final src = read(entry.key);
      for (final message in entry.value) {
        final at = src.indexOf(message);
        expect(at, greaterThan(-1), reason: '${entry.key}: $message');
        final before = src.substring(at - 200 < 0 ? 0 : at - 200, at);
        expect(before.contains('showSheetNotice('), isTrue,
            reason: '${entry.key}: "$message" must use showSheetNotice');
      }
    }
  });

  test('post-authorization review explains that nothing was placed', () {
    final review = File(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    ).readAsStringSync();
    final status = File(
      'lib/components/home/portfolio/ExecutionStatusPage.dart',
    ).readAsStringSync();
    expect(review, contains("Key('sell-auth-retry-note')"));
    expect(review, contains('nothing new has been placed'));
    expect(review, contains("Key('sell-auth-recalculating')"));
    expect(status, contains('afterSellAuthorization: true'));
  });
}
