/// Second whitelisted IP (OVH Mumbai) — connect callout + Manage Brokers.
/// Port of web BackupStaticIp.test.js / Alphab2bapp secondStaticIp.render.test.js.
/// Backend: ccxt-india docs/EGRESS_OVH_PRIMARY_DESIGN.md.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/widgets/SecondStaticIp.dart';

const r64 = '2a11:6c7:1103:7001::aaaa';
const ovh = '2402:1f00:8300:5c0:e0::1234';

Map<String, dynamic> raw([Map<String, dynamic> extra = const {}]) => {
      'status': 'claimed',
      'family': 'ipv6',
      'address': r64,
      'ovh_address': ovh,
      'ovh_role': 'secondary',
      'ovh_state': 'not_added',
      ...extra,
    };

Future<void> pumpPanel(WidgetTester tester, SecondIpEntry entry) {
  return tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SecondStaticIpPanel(
          brokerKey: 'upstox',
          brokerName: 'Upstox',
          email: 'a@b.c',
          entry: entry,
        ),
      ),
    ),
  ));
}

List<String> shownIps(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? '')
    .where((s) => RegExp(r'^[0-9a-f:]+$').hasMatch(s))
    .toList();

void main() {
  group('SecondIpEntry.fromJson', () {
    test('null without a second IP, unclaimed, or a non-map', () {
      expect(SecondIpEntry.fromJson({'status': 'claimed', 'address': r64}), isNull);
      expect(SecondIpEntry.fromJson(raw({'status': 'unclaimed'})), isNull);
      expect(SecondIpEntry.fromJson(null), isNull);
    });

    test('existing customer keeps their IP as primary', () {
      final e = SecondIpEntry.fromJson(raw())!;
      expect([e.primary, e.secondary], [r64, ovh]);
      expect(e.canMarkAdded, isTrue);
    });

    test('newer customer has OVH as primary', () {
      final e = SecondIpEntry.fromJson(raw({'ovh_role': 'primary'}))!;
      expect([e.primary, e.secondary], [ovh, r64]);
    });

    test('only not_added and rejected can be marked added', () {
      for (final s in ['requested', 'confirmed']) {
        expect(SecondIpEntry.fromJson(raw({'ovh_state': s}))!.canMarkAdded, isFalse);
      }
      expect(SecondIpEntry.fromJson(raw({'ovh_state': 'rejected'}))!.canMarkAdded, isTrue);
    });
  });

  group('SecondStaticIpPanel', () {
    testWidgets('existing customer: both IPs in order with the add button', (t) async {
      await pumpPanel(t, SecondIpEntry.fromJson(raw())!);
      expect(shownIps(t), [r64, ovh]);
      expect(find.text('Primary static IP (already set)'), findsOneWidget);
      expect(find.text('Secondary static IP (add this)'), findsOneWidget);
      expect(find.text("I've added it"), findsOneWidget);
    });

    testWidgets('newer customer: OVH first', (t) async {
      await pumpPanel(t, SecondIpEntry.fromJson(raw({'ovh_role': 'primary'}))!);
      expect(shownIps(t), [ovh, r64]);
    });

    testWidgets('requested waits, confirmed is active, no button', (t) async {
      await pumpPanel(t, SecondIpEntry.fromJson(raw({'ovh_state': 'requested'}))!);
      expect(find.textContaining('Waiting for confirmation'), findsOneWidget);
      expect(find.text("I've added it"), findsNothing);
      await pumpPanel(t, SecondIpEntry.fromJson(raw({'ovh_state': 'confirmed'}))!);
      expect(find.textContaining('Active.'), findsOneWidget);
      expect(find.text("I've added it"), findsNothing);
    });

    testWidgets('rejected shows the fix-it note and the button again', (t) async {
      await pumpPanel(t, SecondIpEntry.fromJson(raw({'ovh_state': 'rejected'}))!);
      expect(find.textContaining('rejected this IP'), findsOneWidget);
      expect(find.text("I've added it"), findsOneWidget);
    });
  });

  group('wiring', () {
    final callout = File('lib/widgets/EgressIpCallout.dart').readAsStringSync();
    final manage = File('lib/components/home/portfolio/ManageBrokersPage.dart').readAsStringSync();
    final api = File('lib/service/AqApiService.dart').readAsStringSync();

    test('callout shows both IPs and records the second as added on tick', () {
      expect(callout, contains('_second = SecondIpEntry.fromJson(entry);'));
      expect(callout, contains('SecondStaticIpPanel('));
      expect(callout, contains('_markSecondAddedIfNeeded();'));
      expect(callout, contains("whitelisted both IPs"));
    });

    test('Manage Brokers renders the backup card under each connected broker', () {
      expect(manage, contains('BackupStaticIpCard(brokerName: broker.broker, email: widget.email)'));
    });

    test('API posts to egress/ovh/added', () {
      expect(api, contains("'\${ccxtUrl}egress/ovh/added'"));
    });
  });
}
