import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:url_launcher/url_launcher.dart';

/// Plan item 4 (2026-10-01): right after a broker connects, ask once
/// "Selling needs DDPI or a daily TPIN. Do you have DDPI?" Never blocks.
/// The answer is stored on connected_brokers[broker].ddpi_self_declared as a
/// display hint only. Zerodha (DDPI read from Kite) and DummyBroker skipped.
const _skip = {'Zerodha', 'DummyBroker'};

bool needsDdpiQuestion(Map<String, dynamic>? user, String broker) {
  if (_skip.contains(broker) || user == null) return false;
  final brokers = user['connected_brokers'];
  if (brokers is! List) return false;
  for (final b in brokers) {
    if (b is Map && b['broker'] == broker) {
      final answered = (b['ddpi_self_declared'] ?? '').toString().isNotEmpty;
      final status = (b['status'] ?? 'connected').toString().toLowerCase();
      return !answered && status == 'connected';
    }
  }
  return false;
}

Future<void> maybeAskDdpiDeclaration(
  BuildContext context, {
  required String email,
  required String broker,
}) async {
  if (_skip.contains(broker)) return;
  Map<String, dynamic>? user;
  try {
    user = await AqApiService.instance.getUserDetails(email);
  } catch (_) {
    return;
  }
  if (!needsDdpiQuestion(user, broker) || !context.mounted) return;
  final uid = user?['_id']?.toString();
  if (uid == null || uid.isEmpty) return;

  String? ddpiUrl;
  try {
    final res = await AqApiService.instance.getSellAuthGuide(broker);
    if (res.statusCode == 200) {
      final m = RegExp(r'"ddpiUrl"\s*:\s*"([^"]+)"').firstMatch(res.body);
      ddpiUrl = m?.group(1);
    }
  } catch (_) {}
  if (!context.mounted) return;

  final answer = await showAppSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        key: const Key('ddpi-declaration-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Selling from $broker',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              'To sell shares, CDSL needs either DDPI (a one-time authorization '
              'with your broker) or a TPIN approval each day you sell. Do you '
              'already have DDPI with $broker?',
              style: TextStyle(fontSize: 13, height: 1.4, color: Colors.grey.shade700),
            ),
            if (ddpiUrl != null) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => launchUrl(Uri.parse(ddpiUrl!),
                    mode: LaunchMode.externalApplication),
                child: const Text('How to activate DDPI',
                    style: TextStyle(
                        fontSize: 13,
                        color: Colors.blue,
                        decoration: TextDecoration.underline)),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                for (final e in const [
                  ['yes', 'Yes'],
                  ['no', 'No'],
                  ['unsure', 'Not sure'],
                ]) ...[
                  Expanded(
                    child: OutlinedButton(
                      key: Key('ddpi-declaration-${e[0]}'),
                      onPressed: () => Navigator.pop(ctx, e[0]),
                      child: Text(e[1]),
                    ),
                  ),
                  if (e[0] != 'unsure') const SizedBox(width: 8),
                ],
              ],
            ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Ask me later'),
              ),
            ),
            Center(
              child: Text('This only helps us show the right steps. It never blocks an order.',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
            ),
          ],
        ),
      ),
    ),
  );
  if (answer == null) return;
  try {
    await AqApiService.instance
        .saveDdpiDeclaration(uid: uid, broker: broker, answer: answer);
  } catch (_) {
    // Display hint only.
  }
}
