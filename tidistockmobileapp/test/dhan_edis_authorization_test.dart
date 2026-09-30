import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/dhan_edis_authorization.dart';

void main() {
  final sells = <Map<String, dynamic>>[
    {
      'symbol': 'BRIDGESE',
      'exchange': 'BSE',
      'transactionType': 'SELL',
      'quantity': 10,
    },
    {
      'symbol': 'ESSARSHPNG-EQ',
      'exchange': 'NSE',
      'transactionType': 'SELL',
      'quantity': 1,
    },
    {
      'symbol': 'SWASTIVI',
      'exchange': 'BSE',
      'transactionType': 'SELL',
      'quantity': 22,
    },
  ];

  test('requires every Dhan sell quantity to be broker-approved', () {
    final response = {
      'data': [
        {'symbol': 'BRIDGESE', 'exchange': 'BSE', 'edis': true, 'aprvdQty': 10},
        {
          'symbol': 'ESSARSHPNG',
          'exchange': 'NSE',
          'edis': true,
          'aprvdQty': 1,
        },
        {'symbol': 'SWASTIVI', 'exchange': 'BSE', 'edis': true, 'aprvdQty': 22},
      ],
    };

    expect(dhanEdisCoversSellOrders(response, sells), isTrue);
  });

  test('non-empty Dhan response is not enough when one holding is short', () {
    final response = {
      'data': [
        {'symbol': 'BRIDGESE', 'exchange': 'BSE', 'edis': true, 'aprvdQty': 10},
        {
          'symbol': 'ESSARSHPNG',
          'exchange': 'NSE',
          'edis': true,
          'aprvdQty': 1,
        },
        {'symbol': 'SWASTIVI', 'exchange': 'BSE', 'edis': true, 'aprvdQty': 21},
      ],
    };

    expect(dhanEdisCoversSellOrders(response, sells), isFalse);
  });

  test('missing or false Dhan holding fails closed', () {
    final response = {
      'data': [
        {'symbol': 'BRIDGESE', 'exchange': 'BSE', 'edis': true, 'aprvdQty': 10},
        {
          'symbol': 'ESSARSHPNG',
          'exchange': 'NSE',
          'edis': false,
          'aprvdQty': 1,
        },
      ],
    };

    expect(dhanEdisCoversSellOrders(response, sells), isFalse);
  });

  test('aggregates duplicate sell legs before comparing approval', () {
    final duplicate = [
      {
        'symbol': 'ABC-EQ',
        'exchange': 'NSE',
        'transactionType': 'SELL',
        'quantity': 2,
      },
      {
        'symbol': 'ABC',
        'exchange': 'NSE',
        'transactionType': 'SELL',
        'quantity': 3,
      },
    ];

    expect(
      dhanEdisCoversSellOrders({
        'data': [
          {'symbol': 'ABC', 'exchange': 'NSE', 'edis': true, 'aprvdQty': 4},
        ],
      }, duplicate),
      isFalse,
    );
  });

  test('Dhan callback and final dispatch both require broker confirmation', () {
    final authPage = File(
      'lib/components/home/portfolio/DdpiAuthPage.dart',
    ).readAsStringSync();
    final reviewPage = File(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    ).readAsStringSync();

    expect(
      authPage,
      contains('final confirmed = await _waitForDhanAuthorization()'),
    );
    expect(authPage, contains('await _persistEdisStatus()'));
    expect(
      reviewPage.indexOf('await _waitForDhanEdisAuthorization('),
      lessThan(reviewPage.indexOf('await _executeSdkRebalance(')),
    );
  });
}
