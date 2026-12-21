// MITC (Most Important Terms and Conditions) before payment — WhatsApp OTP.
//
// SEBI-registered Research Analysts must have the client accept the MITC
// before taking fees. TIDI collects that acceptance by WhatsApp OTP through
// the AlphaQuark consent service (aq_backend_github Routes/Mitc/MitcRouter.js,
// /api/mitc/consent/guest/{start,status}): we start a request, the service
// sends the signing link on WhatsApp, the client opens it, reads the MITC and
// confirms with the OTP; we then confirm the signature before opening
// Razorpay.
//
// Usage: `if (!await ensureMitcSigned(context)) return;` right before a
// research-service checkout (Pro membership, model portfolio). Not for
// courses or workshops.
//
// The last signed request is remembered per identity email, so a returning
// buyer goes straight to payment (tidi has mitc_resign_every_payment=false).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../service/AqApiService.dart';

const _kRequestIdKey = 'mitc_tidi_request_id';
const _kEmailKey = 'mitc_tidi_email';
const _storage = FlutterSecureStorage();

/// The request id of the signed MITC for the current user, or null.
Future<String?> signedMitcRequestId() async {
  final email = AqApiService.instance.userEmail.trim().toLowerCase();
  if (email.isEmpty) return null;
  final savedEmail = await _storage.read(key: _kEmailKey);
  final requestId = await _storage.read(key: _kRequestIdKey);
  if (savedEmail != email || requestId == null || requestId.isEmpty) return null;
  return await _isSigned(email, requestId) ? requestId : null;
}

Future<bool> _isSigned(String email, String requestId) async {
  try {
    final res = await AqApiService.instance
        .getMitcConsentStatus(email: email, requestId: requestId);
    if (res.statusCode != 200) return false;
    return (json.decode(res.body) as Map)['completed'] == true;
  } catch (_) {
    return false;
  }
}

/// Returns true when the MITC is signed (already, or in the sheet just shown).
Future<bool> ensureMitcSigned(BuildContext context) async {
  if (await signedMitcRequestId() != null) return true;
  if (!context.mounted) return false;
  final email = AqApiService.instance.userEmail.trim().toLowerCase();
  if (email.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Please sign in again to continue with payment.')));
    return false;
  }
  final signed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MitcConsentSheet(email: email),
  );
  return signed == true;
}

class _MitcConsentSheet extends StatefulWidget {
  const _MitcConsentSheet({required this.email});
  final String email;

  @override
  State<_MitcConsentSheet> createState() => _MitcConsentSheetState();
}

class _MitcConsentSheetState extends State<_MitcConsentSheet>
    with WidgetsBindingObserver {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  String? _requestId;
  String? _signUrl;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefill();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  // Coming back from WhatsApp / the browser: check quietly.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _requestId != null && !_busy) {
      _checkSigned(silent: true);
    }
  }

  Future<void> _prefill() async {
    final first = await _storage.read(key: 'first_name') ?? '';
    final last = await _storage.read(key: 'last_name') ?? '';
    final phone = await _storage.read(key: 'phone_number') ?? '';
    if (!mounted) return;
    _nameController.text = '$first $last'.trim();
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    _phoneController.text =
        digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  Future<void> _start() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (name.isEmpty || !RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
      setState(() => _error = 'Enter your full name and a 10-digit Indian mobile number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await AqApiService.instance
          .startMitcConsent(email: widget.email, name: name, phone: phone);
      final body = json.decode(res.body) as Map;
      if (res.statusCode == 201 && body['request_id'] != null) {
        _requestId = body['request_id'].toString();
        _signUrl = body['sign_url']?.toString();
        await _storage.write(key: _kEmailKey, value: widget.email);
        await _storage.write(key: _kRequestIdKey, value: _requestId);
        await _openLink();
      } else {
        _error = body['error']?.toString() ??
            'Could not send the MITC link. Please try again.';
      }
    } catch (_) {
      _error = 'Network error. Please check your connection and try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openLink() async {
    final url = _signUrl;
    if (url == null || url.isEmpty) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _checkSigned({bool silent = false}) async {
    final id = _requestId;
    if (id == null) return;
    setState(() {
      _busy = true;
      if (!silent) _error = null;
    });
    final ok = await _isSigned(widget.email, id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      if (!silent) {
        _error = 'Not signed yet. Open the link, read the MITC and confirm with the OTP.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sent = _requestId != null;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Accept the MITC to continue',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            'As a SEBI-registered Research Analyst (INH000020068), TIDI Wealth '
            'must share its Most Important Terms and Conditions (MITC) with you '
            'before payment. We will send a link on WhatsApp: open it, read the '
            'MITC and confirm with the OTP. You only need to do this once.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          if (!sent) ...[
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Full name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: const InputDecoration(
                  labelText: 'WhatsApp number',
                  prefixText: '+91 ',
                  counterText: '',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _start,
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Send MITC link on WhatsApp'),
            ),
          ] else ...[
            Text(
              'Link sent to WhatsApp +91 ${_phoneController.text}. After you '
              'confirm with the OTP, come back and tap "I have signed".',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _checkSigned(),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('I have signed — continue to payment'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : _openLink,
              child: const Text('Open the MITC link again'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _requestId = null;
                        _signUrl = null;
                        _error = null;
                      }),
              child: const Text('Change number / resend'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
