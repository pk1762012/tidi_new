// MITC (Most Important Terms and Conditions) before payment — WhatsApp OTP.
//
// SEBI-registered Research Analysts must have the client accept the MITC
// before taking fees. TIDI collects that acceptance by WhatsApp OTP through
// the AlphaQuark consent service (aq_backend_github Routes/Mitc/MitcRouter.js,
// /api/mitc/consent/guest/{start,status}): we start a request and open the
// returned sign page inside the app; the client reads the MITC there and
// confirms with the OTP the page sends to their WhatsApp. We poll the status
// and continue to Razorpay as soon as it is signed. The service also sends
// the same link on WhatsApp, as a backup.
//
// Usage: `if (!await ensureMitcSigned(context)) return;` right before a
// research-service checkout (Pro membership, model portfolio). Not for
// courses or workshops.
//
// The last signed request is remembered per identity email, so a returning
// buyer goes straight to payment (tidi has mitc_resign_every_payment=false).
import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

import '../../service/ApiService.dart';
import '../../service/AqApiService.dart';
import '../../service/CacheService.dart';
import 'package:tidistockmobileapp/service/AppAnalytics.dart';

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
///
/// The same sheet collects the PAN when the app has none: one "before
/// payment" step instead of a separate PAN/email dialog. The email is the
/// sign-in identity and is never asked for.
Future<bool> ensureMitcSigned(BuildContext context) async {
  final pan = (await _storage.read(key: 'pan'))?.trim() ?? '';
  final needPan = pan.isEmpty;
  final signed0 = await signedMitcRequestId() != null;
  if (signed0 && !needPan) return true;
  if (!context.mounted) return false;
  final email = AqApiService.instance.userEmail.trim().toLowerCase();
  if (email.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Please sign in again to continue with payment.')));
    return false;
  }
  final signed = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MitcConsentSheet(email: email, needPan: needPan, alreadySigned: signed0),
  );
  return signed == true;
}

/// MITC for a checkout that has already collected the name, WhatsApp
/// number and PAN (Pro checkout, model portfolio invest flow): no second
/// form. Starts the consent request and opens the in-app signing screen.
/// Returns true when signed (or already signed).
Future<bool> signMitcDirect(
  BuildContext context, {
  required String name,
  required String phone,
  String pan = '',
}) async {
  if (await signedMitcRequestId() != null) return true;
  final email = AqApiService.instance.userEmail.trim().toLowerCase();
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  final ten = digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
  if (email.isEmpty || name.trim().isEmpty || !RegExp(r'^[6-9]\d{9}$').hasMatch(ten)) {
    // Missing or non-Indian details: the full sheet asks for them.
    if (!context.mounted) return false;
    return ensureMitcSigned(context);
  }
  // A dialog, not a snackbar: callers are bottom sheets, which hide snackbars.
  void fail(String m) {
    debugPrint('[MITC] start failed: $m');
    AppAnalytics.mitcFailed(reason: m);
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Could not open the MITC'),
        content: Text(m),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  try {
    final res = await AqApiService.instance
        .startMitcConsent(email: email, name: name.trim(), phone: ten);
    debugPrint('[MITC] start status=${res.statusCode}');
    Map body;
    try {
      body = json.decode(res.body) as Map;
    } catch (_) {
      body = {'error': 'The MITC service did not respond (${res.statusCode}). Please try again.'};
    }
    if (res.statusCode != 201 || body['request_id'] == null) {
      fail(body['error']?.toString() ?? 'Could not start the MITC. Please try again.');
      return false;
    }
    final id = body['request_id'].toString();
    final url = Uri.tryParse(body['sign_url']?.toString() ?? '');
    await _storage.write(key: _kEmailKey, value: email);
    await _storage.write(key: _kRequestIdKey, value: id);
    if (url == null || url.scheme != 'https' || !context.mounted) return false;
    AppAnalytics.mitcOpened();
    final signed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _MitcSignPage(
        url: url.replace(queryParameters: {...url.queryParameters, 'embed': '1'}),
        email: email,
        requestId: id,
        phone: ten,
        pan: pan.trim().toUpperCase(),
      ),
    ));
    final ok = signed == true || await _isSigned(email, id);
    if (ok) AppAnalytics.mitcSigned();
    return ok;
  } catch (e) {
    debugPrint('[MITC] start error: $e');
    fail('Network error. Please check your connection and try again.');
    return false;
  }
}

class _MitcConsentSheet extends StatefulWidget {
  const _MitcConsentSheet(
      {required this.email, this.needPan = false, this.alreadySigned = false});
  final String email;
  final bool needPan;
  final bool alreadySigned;

  @override
  State<_MitcConsentSheet> createState() => _MitcConsentSheetState();
}

class _MitcConsentSheetState extends State<_MitcConsentSheet>
    with WidgetsBindingObserver {
  final _nameController = TextEditingController();
  final _panController = TextEditingController();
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
    _panController.dispose();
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

  /// Saves the PAN to the TIDI profile (no email: login already has it).
  Future<bool> _savePan() async {
    if (!widget.needPan) return true;
    final pan = _panController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(pan)) {
      setState(() => _error = 'Enter a valid PAN, e.g. ABCDE1234F.');
      return false;
    }
    try {
      final res = await ApiService().savePanDetails(pan, null);
      if (res.statusCode != 200) {
        setState(() => _error = 'Could not save your PAN. Please try again.');
        return false;
      }
      CacheService.instance.invalidate('api/user');
      await _storage.write(key: 'pan', value: pan);
      return true;
    } catch (_) {
      setState(() => _error = 'Network error. Please check your connection and try again.');
      return false;
    }
  }

  Future<void> _start() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (!widget.alreadySigned &&
        (name.isEmpty || !RegExp(r'^[6-9]\d{9}$').hasMatch(phone))) {
      setState(() => _error = 'Enter your full name and a 10-digit Indian mobile number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    if (!await _savePan()) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (widget.alreadySigned) {
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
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
    final id = _requestId;
    if (url == null || url.isEmpty || id == null) return;
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.scheme != 'https') return;
    // embed=1 is the consent page's framed mode (advisor checkouts use it):
    // no "AlphaQuark Hosting" banner, and it stays put after signing.
    final uri = parsed.replace(
        queryParameters: {...parsed.queryParameters, 'embed': '1'});
    final signed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _MitcSignPage(
        url: uri,
        email: widget.email,
        requestId: id,
        phone: _phoneController.text.replaceAll(RegExp(r'\D'), ''),
        pan: _panController.text.trim().toUpperCase(),
      ),
    ));
    if (!mounted) return;
    if (signed == true) {
      Navigator.of(context).pop(true);
    } else {
      await _checkSigned(silent: true);
    }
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

  static const _blue = Color(0xFF2563EB);
  static const _indigo = Color(0xFF4338CA);
  static const _green = Color(0xFF2E7D32);

  InputDecoration _field(String label, {String? prefix}) => InputDecoration(
        labelText: label,
        prefixText: prefix,
        counterText: '',
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _blue, width: 1.5),
        ),
      );

  Widget _primary(String label, VoidCallback? onPressed) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.grey.shade300,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: _busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(label,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      );

  @override
  Widget build(BuildContext context) {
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
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [_blue, _indigo]),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.verified_user_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(widget.alreadySigned ? 'Before payment' : 'Before payment: MITC',
                    style: TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            widget.alreadySigned
                ? 'SEBI rules need your PAN on record for research services. '
                    'You only need to add it once.'
                : 'As a SEBI-registered Research Analyst (INH000020068), TIDI Wealth '
                    'shares its Most Important Terms and Conditions (MITC) before '
                    'payment. Read it here and confirm with a one-time code sent to '
                    'your mobile. You only need to do this once.',
            style: TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 16),
          if (!sent) ...[
            if (!widget.alreadySigned) ...[
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: _field('Full name'),
              ),
              const SizedBox(height: 12),
            ],
            if (widget.needPan) ...[
              TextField(
                controller: _panController,
                textCapitalization: TextCapitalization.characters,
                maxLength: 10,
                decoration: _field('PAN'),
              ),
              const SizedBox(height: 12),
            ],
            if (!widget.alreadySigned)
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                decoration: _field('Mobile number (for the code)', prefix: '+91 '),
              ),
            const SizedBox(height: 16),
            _primary(widget.alreadySigned ? 'Continue to payment' : 'Read & accept MITC',
                _busy ? null : _start),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Not confirmed yet. Open the MITC, read it and enter the code '
                'sent to +91 ${_phoneController.text}.',
                style: const TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF1E3A8A)),
              ),
            ),
            const SizedBox(height: 16),
            _primary('Open the MITC', _busy ? null : _openLink),
            const SizedBox(height: 4),
            Row(
              children: [
                TextButton(
                  onPressed: _busy ? null : () => _checkSigned(),
                  child: const Text('I have confirmed'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _requestId = null;
                            _signUrl = null;
                            _error = null;
                          }),
                  child: const Text('Change number'),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5)),
          ],
        ],
      ),
    );
  }
}

/// Native MITC signing: the agreement scrolls on top, and the tick box,
/// WhatsApp number, OTP and buttons stay fixed at the bottom. Uses the
/// consent service's native-signing endpoints (/sign/<token>/data,
/// /send-otp, /verify). Falls back to the hosted page (embed mode) when the
/// agreement is a PDF or the data call fails.
class _MitcSignPage extends StatefulWidget {
  const _MitcSignPage({
    required this.url,
    required this.email,
    required this.requestId,
    this.phone = '',
    this.pan = '',
  });
  final Uri url;
  final String email;
  final String requestId;
  final String phone;
  final String pan;

  @override
  State<_MitcSignPage> createState() => _MitcSignPageState();
}

class _MitcSignPageState extends State<_MitcSignPage> {
  static const _blue = Color(0xFF2563EB);
  static const _green = Color(0xFF2E7D32);

  WebViewController? _doc;
  bool _native = true;
  bool _loading = true;
  String _consentText = '';
  bool _agree = false;
  bool _otpSent = false;
  bool _busy = false;
  String? _msg;
  bool _msgIsError = false;
  late final TextEditingController _phone = TextEditingController(text: widget.phone);
  final _otp = TextEditingController();

  String get _base => '${widget.url.scheme}://${widget.url.host}';
  String get _token => widget.url.pathSegments.last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  WebViewController _web() => WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) {
        if (mounted) setState(() => _loading = false);
      },
      onNavigationRequest: (req) => req.url.startsWith('https://') || req.url.startsWith('about:')
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
    ));

  Future<void> _load() async {
    try {
      final res = await http
          .get(Uri.parse('$_base/sign/$_token/data'))
          .timeout(const Duration(seconds: 15));
      final d = json.decode(res.body) as Map;
      if (d['state'] == 'signed') {
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      final html = (d['agreement_html'] ?? '').toString();
      if (d['state'] == 'sign' && html.isNotEmpty && (d['pdf_pages'] ?? 0) == 0) {
        _consentText = (d['consent_text'] ?? '').toString();
        _doc = _web()..loadHtmlString(html, baseUrl: _base);
        if (mounted) setState(() {});
        return;
      }
      if (d['state'] == 'expired' || d['state'] == 'invalid') {
        if (mounted) {
          setState(() {
            _loading = false;
            _msg = 'This link has expired. Go back and tap "Read & accept MITC" again.';
            _msgIsError = true;
          });
        }
        return;
      }
    } catch (_) {}
    // Fallback: the hosted page in embed mode.
    _native = false;
    _doc = _web()..loadRequest(widget.url);
    if (mounted) setState(() {});
  }

  void _say(String m, {bool error = false}) => setState(() {
        _msg = m;
        _msgIsError = error;
      });

  Future<Map> _post(String path, Map body) async {
    final res = await http
        .post(Uri.parse('$_base/sign/$_token/$path'),
            headers: {'Content-Type': 'application/json'}, body: json.encode(body))
        // WhatsApp, then SMS fallback, can take a while.
        .timeout(const Duration(seconds: 45));
    Map d;
    try {
      d = json.decode(res.body) as Map;
    } catch (_) {
      d = {'message': 'Could not reach the signing service (${res.statusCode}). Try again.'};
    }
    return {...d, '_ok': res.statusCode >= 200 && res.statusCode < 300};
  }

  Future<void> _sendOtp() async {
    if (!_agree) return _say('Please tick the agreement box first.', error: true);
    final phone = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (!RegExp(r'^\d{10}$').hasMatch(phone)) {
      return _say('Enter your 10-digit mobile number.', error: true);
    }
    setState(() => _busy = true);
    try {
      final d = await _post('send-otp', {'country_code': '+91', 'phone': phone});
      if (d['_ok'] == true) {
        _otpSent = true;
        _say((d['message'] ?? 'OTP sent to your mobile.').toString());
      } else {
        _say((d['message'] ?? 'Could not send the OTP.').toString(), error: true);
      }
    } catch (_) {
      _say('Network error. Please try again.', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _verify() async {
    if (!_agree) return _say('Please tick the agreement box.', error: true);
    final otp = _otp.text.trim();
    if (otp.length != 6) return _say('Enter the 6-digit OTP.', error: true);
    setState(() => _busy = true);
    try {
      final d = await _post('verify', {
        'agree': true,
        'otp': otp,
        if (RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(widget.pan)) 'pan': widget.pan,
      });
      if (d['_ok'] == true && d['status'] != 'error') {
        // Confirm with the AlphaQuark gate before continuing to payment.
        final ok = await _isSigned(widget.email, widget.requestId);
        if (!mounted) return;
        if (ok) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('MITC accepted. Continuing to payment.'),
          ));
          Navigator.of(context).pop(true);
          return;
        }
        _say('Signed. Confirming… tap Continue in a moment.');
      } else {
        _say((d['message'] ?? 'Verification failed.').toString(), error: true);
      }
    } catch (_) {
      _say('Network error. Please try again.', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  InputDecoration _field(String hint, {String? prefix}) => InputDecoration(
        hintText: hint,
        prefixText: prefix,
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      );

  Widget _panel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, -3)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => setState(() => _agree = !_agree),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _agree,
                    visualDensity: VisualDensity.compact,
                    activeColor: _blue,
                    onChanged: (v) => setState(() => _agree = v ?? false),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _consentText.isEmpty
                            ? 'I have read, understood and accept the MITC.'
                            : _consentText,
                        style: const TextStyle(fontSize: 12, height: 1.35, color: Color(0xFF334155)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    enabled: !_busy,
                    decoration: _field('Mobile number', prefix: '+91 '),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 46),
                  child: OutlinedButton(
                    onPressed: _busy ? null : _sendOtp,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _blue,
                      side: const BorderSide(color: _blue),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(_otpSent ? 'Resend' : 'Send OTP',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
            if (_otpSent) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _otp,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                decoration: _field('6-digit OTP'),
              ),
            ],
            if (_msg != null) ...[
              const SizedBox(height: 6),
              Text(_msg!,
                  style: TextStyle(
                      fontSize: 12,
                      color: _msgIsError ? const Color(0xFFDC2626) : const Color(0xFF15803D))),
            ],
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ElevatedButton(
                onPressed: _busy || !_otpSent ? null : _verify,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade300,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('I agree & sign',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('MITC · TIDI Wealth',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF2563EB), Color(0xFF4338CA)]),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                if (_doc != null) WebViewWidget(controller: _doc!),
                if (_loading) const LinearProgressIndicator(minHeight: 2),
                if (_doc == null && _msg != null && !_loading)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_msg!, textAlign: TextAlign.center),
                    ),
                  ),
              ],
            ),
          ),
          if (_native && _doc != null) _panel(),
        ],
      ),
    );
  }
}
