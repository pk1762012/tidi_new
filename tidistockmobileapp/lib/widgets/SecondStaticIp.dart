import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/widgets/EgressIpCallout.dart';

/// The customer's SECOND whitelisted IP (OVH Mumbai) for one broker.
///
/// Brokers accept a primary + secondary static IP; with both whitelisted the
/// customer's orders keep flowing when one network path is down (Route64 was
/// down ~2 h on 2026-10-16). `egress/me` adds, for a claimed IPv6 broker:
///   ovh_address — the second IP (absent → render nothing)
///   ovh_role    — 'secondary' (existing customer keeps their IP as primary
///                 and adds this as the backup) or 'primary' (newer customer)
///   ovh_state   — not_added | requested | confirmed | rejected
/// `address` (the Route64 IP) is unchanged. "I've added it" →
/// POST egress/ovh/added → requested; the server confirms it on the next order.
/// Backend: ccxt-india docs/EGRESS_OVH_PRIMARY_DESIGN.md. Twins: web
/// BackupStaticIp.js, Alphab2bapp EgressIpCallout.js (SecondStaticIp).
class SecondIpEntry {
  final String address;
  final String ovhAddress;
  final String ovhRole;
  final String ovhState;

  const SecondIpEntry({
    required this.address,
    required this.ovhAddress,
    required this.ovhRole,
    required this.ovhState,
  });

  bool get ovhIsPrimary => ovhRole == 'primary';
  String get primary => ovhIsPrimary ? ovhAddress : address;
  String get secondary => ovhIsPrimary ? address : ovhAddress;
  bool get canMarkAdded => ovhState == 'not_added' || ovhState == 'rejected';

  /// Null unless the entry is a claimed broker with a second IP.
  static SecondIpEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final address = (raw['address'] ?? '').toString();
    final ovh = (raw['ovh_address'] ?? '').toString();
    if (address.isEmpty || ovh.isEmpty) return null;
    if ((raw['status'] ?? 'claimed').toString() != 'claimed') return null;
    return SecondIpEntry(
      address: address,
      ovhAddress: ovh,
      ovhRole: (raw['ovh_role'] ?? 'secondary').toString(),
      ovhState: (raw['ovh_state'] ?? 'not_added').toString(),
    );
  }
}

const _brown = Color(0xFF8A6D3B);
const _brownText = Color(0xFF6B5A2B);

class SecondStaticIpPanel extends StatefulWidget {
  final String brokerKey;
  final String brokerName;
  final String email;
  final SecondIpEntry entry;
  final ValueChanged<SecondIpEntry>? onEntryChange;
  final bool showAddedButton;

  const SecondStaticIpPanel({
    super.key,
    required this.brokerKey,
    required this.brokerName,
    required this.email,
    required this.entry,
    this.onEntryChange,
    this.showAddedButton = true,
  });

  @override
  State<SecondStaticIpPanel> createState() => _SecondStaticIpPanelState();
}

class _SecondStaticIpPanelState extends State<SecondStaticIpPanel> {
  bool _saving = false;
  String? _error;

  Future<void> _markAdded() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final resp = await AqApiService.instance.egressOvhAdded(
        brokerKey: widget.brokerKey,
        email: widget.email,
      );
      if (!mounted) return;
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        String detail = '';
        try {
          final body = jsonDecode(resp.body);
          if (body is Map && body['error'] != null) detail = body['error'].toString();
        } catch (_) {}
        setState(() => _error = detail.isNotEmpty ? detail : 'Could not save. Please try again.');
        return;
      }
      final body = jsonDecode(resp.body);
      final fresh = SecondIpEntry.fromJson(body is Map ? body['entry'] : null);
      if (fresh != null) widget.onEntryChange?.call(fresh);
    } catch (e) {
      debugPrint('[SecondStaticIp] mark added failed: $e');
      if (mounted) setState(() => _error = 'Could not save. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? get _stateNote {
    final b = widget.brokerName;
    switch (widget.entry.ovhState) {
      case 'requested':
        return 'Waiting for confirmation. We check it automatically on your next $b order.';
      case 'confirmed':
        return 'Active. Your orders can use either IP.';
      case 'rejected':
        return '$b rejected this IP on your last order. Check it is entered '
            "exactly as shown, then tap \"I've added it\" again.";
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final note = _stateNote;
    return Column(
      key: Key('second-static-ip-${widget.brokerKey}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          e.ovhIsPrimary
              ? '${widget.brokerName} lets you whitelist two IPs. Add both so '
                  'your orders keep going through if one network has a problem.'
              : 'Add a backup IP in the Secondary slot of your '
                  '${widget.brokerName} whitelist. If our main network has a '
                  'problem, your orders go through the backup instead. Your '
                  'current IP stays as it is.',
          style: const TextStyle(fontSize: 12, color: _brownText, height: 1.35),
        ),
        const SizedBox(height: 10),
        _IpRow(
          label: e.ovhIsPrimary ? 'Primary static IP' : 'Primary static IP (already set)',
          address: e.primary,
        ),
        const SizedBox(height: 8),
        _IpRow(
          label: e.ovhIsPrimary ? 'Secondary static IP' : 'Secondary static IP (add this)',
          address: e.secondary,
        ),
        if (note != null) ...[
          const SizedBox(height: 8),
          Text(
            note,
            key: Key('second-static-ip-state-${widget.brokerKey}'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: e.ovhState == 'rejected' ? Colors.red : _brownText,
            ),
          ),
        ],
        if (widget.showAddedButton && e.canMarkAdded) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saving ? null : _markAdded,
              style: ElevatedButton.styleFrom(
                backgroundColor: _brown,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: _saving
                  ? const SizedBox(
                      height: 14,
                      width: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text("I've added it",
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(_error!, style: const TextStyle(fontSize: 12, color: Colors.red)),
        ],
      ],
    );
  }
}

class _IpRow extends StatelessWidget {
  final String label;
  final String address;

  const _IpRow({required this.label, required this.address});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _brown)),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE0D07A)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  address,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: address));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('IP copied'), duration: Duration(seconds: 1)),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// Manage Brokers: "Add a backup IP" card for one connected broker. Renders
/// nothing unless `egress/me` returns a second IP for that broker.
class BackupStaticIpCard extends StatefulWidget {
  final String brokerName;
  final String email;

  const BackupStaticIpCard({super.key, required this.brokerName, required this.email});

  @override
  State<BackupStaticIpCard> createState() => _BackupStaticIpCardState();
}

class _BackupStaticIpCardState extends State<BackupStaticIpCard> {
  SecondIpEntry? _entry;
  late final String _brokerKey = EgressIpCallout.brokerKeyFor(widget.brokerName);

  @override
  void initState() {
    super.initState();
    if (EgressIpCallout.requiresWhitelist(_brokerKey)) _load();
  }

  Future<void> _load() async {
    try {
      final resp = await AqApiService.instance.egressMe(email: widget.email);
      if (!mounted || resp.statusCode < 200 || resp.statusCode >= 300) return;
      final body = jsonDecode(resp.body);
      final brokers = (body is Map && body['brokers'] is Map) ? body['brokers'] as Map : const {};
      final entry = SecondIpEntry.fromJson(brokers[_brokerKey]);
      if (mounted) setState(() => _entry = entry);
    } catch (e) {
      // Optional prompt: show nothing rather than an error.
      debugPrint('[BackupStaticIpCard] egress/me failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    if (entry == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        border: Border.all(color: const Color(0xFFFFD54F)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shield_outlined, size: 18, color: _brown),
              const SizedBox(width: 6),
              Text(
                entry.ovhState == 'confirmed' ? 'Backup IP' : 'Add a backup IP',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _brown),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SecondStaticIpPanel(
            brokerKey: _brokerKey,
            brokerName: widget.brokerName,
            email: widget.email,
            entry: entry,
            onEntryChange: (e) => setState(() => _entry = e),
          ),
        ],
      ),
    );
  }
}
