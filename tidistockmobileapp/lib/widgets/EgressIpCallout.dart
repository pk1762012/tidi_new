import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/widgets/SecondStaticIp.dart';

/// Dedicated-IP whitelist gate for brokers whose API rejects requests from
/// non-whitelisted IPs (Angel One, Groww, Upstox, Motilal, etc.).
///
/// Behaviour:
/// - Fetches `egress/me` for the current user.
/// - If the broker is not present in the response (i.e. doesn't require
///   whitelisting), renders nothing and immediately acknowledges `true`
///   so the caller's Connect button stays enabled.
/// - If the broker is present but `unclaimed`, shows a "Claim dedicated IP"
///   action that calls `egress/claim` and then re-fetches status.
/// - Once an address is assigned, shows the IP with copy + a mandatory
///   "I have whitelisted this IP in my broker portal" checkbox. Only when
///   ticked does [onAcknowledgeChange] fire with `true`.
class EgressIpCallout extends StatefulWidget {
  final String broker;
  final String email;
  final ValueChanged<bool> onAcknowledgeChange;

  const EgressIpCallout({
    super.key,
    required this.broker,
    required this.email,
    required this.onAcknowledgeChange,
  });

  /// Server broker_key for a display name (shared with BackupStaticIpCard).
  static String brokerKeyFor(String brokerName) =>
      _EgressIpCalloutState.keyFor(brokerName);

  /// True for brokers that need per-customer IP whitelisting.
  static bool requiresWhitelist(String brokerKey) =>
      _EgressIpCalloutState._whitelistBrokers.contains(brokerKey);

  @override
  State<EgressIpCallout> createState() => _EgressIpCalloutState();
}

class _EgressIpCalloutState extends State<EgressIpCallout> {
  bool _loading = true;
  bool _claiming = false;
  bool _acknowledged = false;
  String? _error;
  String? _status;
  String? _address;
  bool _applicable = false;
  // Second whitelisted IP (OVH), when the server offers one.
  SecondIpEntry? _second;

  // Brokers that genuinely require per-customer dedicated-IP whitelisting.
  // Adapted from Alphab2bapp's `WHITELIST_BROKERS` set
  // (`src/components/BrokerConnectionModal/EgressIpCallout.js:65`).
  //
  // Brokers OUTSIDE this set short-circuit immediately — no /egress/me
  // network call, no IP callout rendered, gate auto-acks `true`. This is
  // the difference between "broker uses an explicit IP allowlist on its
  // dev-portal" (these brokers) and "broker is partner-OAuth / public
  // OAuth / shared-mode that accepts requests from any IP" (Zerodha,
  // Axis, Dhan, AliceBlue — all auto-skip).
  //
  // Tidi moved to customer-owned SmartAPI apps on 2026-09-29. Angel One
  // therefore requires the same static-IP setup as the other personal apps.
  //
  // 2026-05-01 user-reported (separate): Connect Zerodha showed the
  // "Dedicated IP required" yellow callout despite Zerodha not requiring
  // whitelisting. Pre-this-fix tidi_new always hit /egress/me and
  // rendered the gate for any broker the server returned in the
  // response, regardless of whether that broker actually needs IP
  // gating. Alphab2bapp avoids this by hard-coding the set client-side.
  // Now tidi matches.
  static const Set<String> _whitelistBrokers = <String>{
    'angelone',
    'upstox',
    'fyers',
    'motilaloswal',
    'iifl',
    'kotak',
    'hdfcsec',
    'icicidirect',
    'groww',
  };

  // Display name → server broker_key. The server's egress registry
  // uses short keys (hdfcsec, axis) that don't match the normalized
  // display name (hdfcsecurities, axissecurities). For HDFC this
  // breaks the claim flow outright — POST egress/claim returns
  // 400 "unknown broker: hdfcsecurities" and the UI shows
  // "Failed to assign IP (400)". The web frontend hardcodes the
  // server key per broker component; mobile passes the display name
  // so we map it here.
  static const Map<String, String> _brokerKeyOverrides = {
    'hdfcsecurities': 'hdfcsec',
    'axissecurities': 'axis',
  };

  static String keyFor(String brokerName) {
    final normalized = brokerName.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return _brokerKeyOverrides[normalized] ?? normalized;
  }

  String get _brokerKey => keyFor(widget.broker);

  @override
  void initState() {
    super.initState();
    // Short-circuit: brokers that don't need per-customer IP whitelisting
    // skip the /egress/me round-trip entirely (mirror of Alphab2bapp's
    // `if (!brokerKey || !WHITELIST_BROKERS.has(brokerKey))` early-return
    // at the top of its EgressIpCallout effect). Avoids both the network
    // hit AND the SDK-side `insufficient_scope` 403 some advisors hit
    // when /egress/me is gated behind a scope they don't have.
    if (!_whitelistBrokers.contains(_brokerKey)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _skipGate('broker not in whitelist set (client-side)');
      });
      return;
    }
    _fetchStatus();
  }

  Future<void> _fetchStatus() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await AqApiService.instance.egressMe(email: widget.email);
      if (!mounted) return;
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        _skipGate('egress/me ${resp.statusCode}');
        return;
      }
      final body = jsonDecode(resp.body);
      final brokers = (body is Map && body['brokers'] is Map)
          ? Map<String, dynamic>.from(body['brokers'] as Map)
          : const <String, dynamic>{};
      final match = _findBroker(brokers);
      if (match == null) {
        _skipGate('broker not in whitelist set');
        return;
      }
      final entry = Map<String, dynamic>.from(match as Map);
      setState(() {
        _applicable = true;
        _status = (entry['status'] ?? '').toString();
        _address = (entry['address'] ?? '').toString().isEmpty
            ? null
            : entry['address'].toString();
        _second = SecondIpEntry.fromJson(entry);
        _loading = false;
      });
      _emitAck();
    } catch (e) {
      if (!mounted) return;
      debugPrint('[EgressIpCallout] status fetch failed: $e');
      _skipGate('exception');
    }
  }

  dynamic _findBroker(Map<String, dynamic> brokers) {
    if (brokers.containsKey(_brokerKey)) return brokers[_brokerKey];
    for (final entry in brokers.entries) {
      final k = entry.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (k == _brokerKey) return entry.value;
    }
    return null;
  }

  void _skipGate(String reason) {
    if (!mounted) return;
    debugPrint('[EgressIpCallout] skipping gate for ${widget.broker}: $reason');
    setState(() {
      _applicable = false;
      _loading = false;
      _error = null;
    });
    widget.onAcknowledgeChange(true);
  }

  Future<void> _claim() async {
    setState(() {
      _claiming = true;
      _error = null;
    });
    try {
      debugPrint(
        '[EgressIpCallout] _claim broker=$_brokerKey email=${widget.email}',
      );
      final resp = await AqApiService.instance.egressClaim(
        brokerKey: _brokerKey,
        email: widget.email,
      );
      if (!mounted) return;
      debugPrint('[EgressIpCallout] claim HTTP ${resp.statusCode}');
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        // Surface the server's actual error string so we can debug
        // problems like "unknown broker", "could not assign IPv6",
        // pool-empty, etc. Falls back to status code only if body
        // isn't JSON.
        String detail = '';
        try {
          final body = jsonDecode(resp.body);
          if (body is Map) {
            final msg = body['error'] ?? body['message'] ?? body['msg'];
            if (msg != null) detail = msg.toString();
          }
        } catch (_) {
          if (resp.body.isNotEmpty && resp.body.length < 200) {
            detail = resp.body;
          }
        }
        setState(() {
          _error = detail.isNotEmpty
              ? 'Failed to assign IP (${resp.statusCode}): $detail'
              : 'Failed to assign IP (${resp.statusCode}). Try again.';
          _claiming = false;
        });
        return;
      }
      // Parse the claim response directly so we don't depend on a
      // follow-up egress/me round-trip. Some failure modes (network
      // blip on the second call, /me returning stale state, etc.)
      // would otherwise leave the UI showing the claim button even
      // though the server already assigned an IP.
      try {
        final body = jsonDecode(resp.body);
        if (body is Map) {
          final addr = (body['address'] ?? '').toString();
          if (addr.isNotEmpty) {
            setState(() {
              _applicable = true;
              _status = (body['broker_status'] ?? 'claimed').toString();
              _address = addr;
              _loading = false;
            });
            _emitAck();
            return;
          }
        }
      } catch (_) {
        /* fall through to /me refresh */
      }
      await _fetchStatus();
    } catch (e) {
      if (!mounted) return;
      debugPrint('[EgressIpCallout] _claim exception: $e');
      setState(() {
        _error = 'Failed to assign IP: $e';
      });
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  /// Ticking the box with a second IP shown records it as added; the server
  /// verifies it on the next order. Optional — never blocks the connect.
  Future<void> _markSecondAddedIfNeeded() async {
    final second = _second;
    if (!_acknowledged || second == null || !second.canMarkAdded) return;
    try {
      final resp = await AqApiService.instance.egressOvhAdded(
        brokerKey: _brokerKey,
        email: widget.email,
      );
      if (!mounted || resp.statusCode < 200 || resp.statusCode >= 300) return;
      final body = jsonDecode(resp.body);
      final fresh = SecondIpEntry.fromJson(body is Map ? body['entry'] : null);
      if (fresh != null && mounted) setState(() => _second = fresh);
    } catch (e) {
      debugPrint('[EgressIpCallout] mark second IP added failed: $e');
    }
  }

  void _emitAck() {
    final ready =
        !_applicable ||
        (_applicable && (_address?.isNotEmpty ?? false) && _acknowledged);
    widget.onAcknowledgeChange(ready);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (!_applicable) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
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
              const Icon(Icons.shield_outlined, size: 18, color: Color(0xFF8A6D3B)),
              const SizedBox(width: 6),
              Text(
                _status == 'shared_ip' ? 'Static IP required' : 'Dedicated IP required',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF8A6D3B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _status == 'shared_ip'
                ? 'Whitelist this shared static IP in your broker developer '
                  'portal before continuing. No dedicated-IP subscription is '
                  'required for this app.'
                : 'This broker rejects API calls from non-whitelisted IPs. '
            'Claim your dedicated static IP and whitelist it in the broker '
            'developer portal before continuing.',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF6B5A2B),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          if (_address == null)
            _buildClaimButton()
          else if (_second != null)
            SecondStaticIpPanel(
              brokerKey: _brokerKey,
              brokerName: widget.broker,
              email: widget.email,
              entry: _second!,
              onEntryChange: (e) => setState(() => _second = e),
              showAddedButton: false,
            )
          else
            _buildIpRow(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: Colors.red),
            ),
          ],
          if (_address != null) ...[
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: _acknowledged,
              onChanged: (v) {
                setState(() => _acknowledged = v ?? false);
                _emitAck();
                _markSecondAddedIfNeeded();
              },
              title: Text(
                _second != null
                    ? "I have whitelisted both IPs in my broker's developer portal."
                    : "I have whitelisted this IP in my broker's developer portal.",
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClaimButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _claiming ? null : _claim,
        icon: _claiming
            ? const SizedBox(
                height: 14,
                width: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.download, size: 16),
        label: Text(
          _claiming ? 'Assigning…' : 'Claim dedicated IP',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          overflow: TextOverflow.ellipsis,
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF8A6D3B),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }

  Widget _buildIpRow() {
    final provisioning = (_status == 'ipv4_provisioning');
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFFE0D07A)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lan_outlined,
                  size: 16,
                  color: Color(0xFF8A6D3B),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _address!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                if (provisioning)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: SizedBox(
                      height: 12,
                      width: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Copy',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _address!));
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('IP copied'),
                duration: Duration(seconds: 1),
              ),
            );
          },
        ),
      ],
    );
  }
}
