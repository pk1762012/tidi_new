import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../service/ApiService.dart';
import '../../../service/AqApiService.dart';
import '../../../service/CacheService.dart';
import '../../../service/UserIdentityService.dart';
import '../../mitc/MitcConsentSheet.dart';
import 'SubscriptionPlanScreen.dart' show SubscriptionTier;

/// TIDI Pro checkout, laid out like the model portfolio invest flow
/// (InvestInPlanSheet): Personal info → Contact → KYC → Plan & pay. Returns
/// the chosen tier's `type` once the details are saved and the MITC is
/// signed; the caller then opens Razorpay. Null when closed.
Future<String?> showProCheckout(
  BuildContext context, {
  required List<SubscriptionTier> tiers,
  required String selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProCheckoutSheet(tiers: tiers, selected: selected),
  );
}

class _ProCheckoutSheet extends StatefulWidget {
  const _ProCheckoutSheet({required this.tiers, required this.selected});
  final List<SubscriptionTier> tiers;
  final String selected;

  @override
  State<_ProCheckoutSheet> createState() => _ProCheckoutSheetState();
}

class _ProCheckoutSheetState extends State<_ProCheckoutSheet> {
  static const _storage = FlutterSecureStorage();
  static const _blue = [Color(0xFF2563EB), Color(0xFF4F46E5)];

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pan = TextEditingController();
  String _email = '';
  bool _panOnFile = false;
  int _step = 0;
  final Set<int> _done = {};
  late String _tier = widget.selected;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _pan.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final first = await _storage.read(key: 'first_name') ?? '';
    final last = await _storage.read(key: 'last_name') ?? '';
    final phone = await _storage.read(key: 'phone_number') ?? '';
    final pan = (await _storage.read(key: 'pan'))?.trim() ?? '';
    final email = AqApiService.instance.userEmail.trim().isNotEmpty
        ? AqApiService.instance.userEmail.trim()
        : (await AqApiService.resolveUserEmail() ?? '');
    if (!mounted) return;
    setState(() {
      final n = '$first $last'.trim();
      _name.text = n.toLowerCase() == 'user' ? '' : n;
      final d = phone.replaceAll(RegExp(r'\D'), '');
      _phone.text = d.length > 10 ? d.substring(d.length - 10) : d;
      _pan.text = pan == 'null' ? '' : pan;
      _panOnFile = _validPan(_pan.text);
      _email = email;
    });
  }

  bool _validPan(String v) => RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(v.trim().toUpperCase());
  bool _validPhone(String v) => RegExp(r'^[6-9]\d{9}$').hasMatch(v.replaceAll(RegExp(r'\D'), ''));

  bool _valid(int step) {
    switch (step) {
      case 0:
        return _name.text.trim().length >= 2;
      case 1:
        return _validPhone(_phone.text);
      case 2:
        return _validPan(_pan.text);
      default:
        return true;
    }
  }

  void _next(int step) {
    if (!_valid(step)) return;
    setState(() {
      _done.add(step);
      _step = step + 1;
      _error = null;
    });
  }

  SubscriptionTier get _chosen =>
      widget.tiers.firstWhere((t) => t.type == _tier, orElse: () => widget.tiers.first);

  String _fmt(num v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

  Future<void> _pay() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Save the name and PAN on the TIDI profile (email is the sign-in one).
    final name = _name.text.trim();
    final parts = name.split(RegExp(r'\s+'));
    await _storage.write(key: 'first_name', value: parts.first);
    if (parts.length > 1) await _storage.write(key: 'last_name', value: parts.sublist(1).join(' '));
    await _storage.write(key: 'phone_number', value: _phone.text.replaceAll(RegExp(r'\D'), ''));
    final pan = _pan.text.trim().toUpperCase();
    if (!_panOnFile) {
      try {
        final res = await ApiService().savePanDetails(pan, null);
        if (res.statusCode != 200) {
          setState(() {
            _busy = false;
            _error = 'Could not save your PAN. Please try again.';
          });
          return;
        }
        CacheService.instance.invalidate('api/user');
        await _storage.write(key: 'pan', value: pan);
        _panOnFile = true;
      } catch (_) {
        setState(() {
          _busy = false;
          _error = 'Network error. Please check your connection and try again.';
        });
        return;
      }
    }
    if (!mounted) return;
    final signed = await signMitcDirect(context, name: name, phone: _phone.text, pan: pan);
    if (!mounted) return;
    if (signed) {
      Navigator.of(context).pop(_tier);
    } else {
      setState(() {
        _busy = false;
        _error = 'Please accept the MITC to continue to payment.';
      });
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: const BoxDecoration(
        color: Color(0xFFF3F4F6),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _header(),
          _progress(),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                  16, 14, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
              children: [
                _card(0, 'Personal Info', 'Basic details', Icons.person_rounded, _step1()),
                const SizedBox(height: 12),
                _card(1, 'Contact', 'WhatsApp for the MITC code', Icons.phone_rounded, _step2()),
                const SizedBox(height: 12),
                _card(2, 'KYC', 'PAN, as SEBI requires', Icons.verified_user_rounded, _step3()),
                const SizedBox(height: 12),
                _card(3, 'Plan Selection', 'Choose & pay', Icons.payment_rounded, _step4()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() => Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2563EB), Color(0xFF4338CA)],
          ),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text('Get TIDI Pro',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white, size: 24),
            ),
          ],
        ),
      );

  Widget _progress() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        color: Colors.white,
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.shield_rounded, size: 18, color: Colors.blue.shade700),
                const SizedBox(width: 8),
                Text('Progress',
                    style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Text('${_done.length}/4 Complete',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _done.length / 4,
                minHeight: 6,
                backgroundColor: Colors.grey.shade200,
                color: const Color(0xFF2563EB),
              ),
            ),
          ],
        ),
      );

  Widget _badge(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
      );

  Widget _card(int step, String title, String subtitle, IconData icon, Widget body) {
    final done = _done.contains(step) && step != _step;
    final current = step == _step;
    final colors = done
        ? const [Color(0xFF22C55E), Color(0xFF10B981)]
        : current
            ? const [Color(0xFF3B82F6), Color(0xFF6366F1)]
            : const [Color(0xFF9CA3AF), Color(0xFF6B7280)];
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            // Done steps can be reopened; later steps open in order.
            onTap: done ? () => setState(() => _step = step) : null,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: colors),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(done ? Icons.check_rounded : current ? icon : Icons.access_time_rounded,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                      ],
                    ),
                  ),
                  if (done) _badge('Done', const Color(0xFFDCFCE7), const Color(0xFF166534)),
                  if (current)
                    _badge('In Progress', const Color(0xFFDBEAFE), const Color(0xFF1E40AF)),
                  const SizedBox(width: 8),
                  Icon(current ? Icons.expand_less : Icons.expand_more, color: Colors.grey.shade400),
                ],
              ),
            ),
          ),
          if (current) body,
        ],
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
      );

  Widget _field(TextEditingController c, String hint, IconData icon,
      {TextInputType? type, int? max, bool caps = false, bool readOnly = false, String? prefix}) {
    return TextField(
      controller: c,
      readOnly: readOnly,
      keyboardType: type,
      onChanged: (_) => setState(() {}),
      inputFormatters: [
        if (caps)
          TextInputFormatter.withFunction(
              (o, n) => n.copyWith(text: n.text.toUpperCase())),
        if (max != null) LengthLimitingTextInputFormatter(max),
      ],
      decoration: InputDecoration(
        hintText: hint,
        prefixText: prefix,
        hintStyle: TextStyle(color: Colors.grey.shade400),
        prefixIcon: Icon(icon, color: Colors.grey.shade400, size: 20),
        filled: readOnly,
        fillColor: readOnly ? Colors.grey.shade100 : null,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF3B82F6), width: 2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }

  Widget _button(String label, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: double.infinity,
          height: 50,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: onTap != null ? _blue : [Colors.grey.shade300, Colors.grey.shade300]),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Center(
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(label,
                    style: TextStyle(
                        color: onTap != null ? Colors.white : Colors.grey.shade500,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
          ),
        ),
      );

  Widget _body(List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _step1() {
    final synthetic = _email.isEmpty || UserIdentityService.isSyntheticEmail(_email);
    return _body([
      _label('Full Name'),
      _field(_name, 'Enter your full name', Icons.person_outline),
      const SizedBox(height: 16),
      _label('Account'),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Row(
          children: [
            Icon(synthetic ? Icons.phone_android_rounded : Icons.email_outlined,
                color: Colors.grey.shade500, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                synthetic ? 'Signed in with your phone number' : _email,
                style: const TextStyle(fontSize: 14, color: Color(0xFF374151)),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _button('Continue to Contact', _valid(0) ? () => _next(0) : null),
    ]);
  }

  Widget _step2() => _body([
        _label('WhatsApp Number'),
        _field(_phone, '10-digit mobile number', Icons.phone_outlined,
            type: TextInputType.phone, max: 10, prefix: '+91 '),
        const SizedBox(height: 6),
        Text('The MITC confirmation code is sent here on WhatsApp.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        const SizedBox(height: 20),
        _button('Continue to KYC', _valid(1) ? () => _next(1) : null),
      ]);

  Widget _step3() => _body([
        _label('PAN'),
        _field(_pan, 'ABCDE1234F', Icons.badge_outlined,
            max: 10, caps: true, readOnly: _panOnFile),
        const SizedBox(height: 6),
        Text(
            _panOnFile
                ? 'PAN already on your profile.'
                : 'SEBI requires the PAN of research clients. Saved once to your profile.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        const SizedBox(height: 20),
        _button('Continue to Plan Selection', _valid(2) ? () => _next(2) : null),
      ]);

  Widget _step4() => _body([
        for (final t in widget.tiers)
          GestureDetector(
            onTap: () => setState(() => _tier = t.type),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _tier == t.type ? const Color(0xFFEFF6FF) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: _tier == t.type ? const Color(0xFF2563EB) : Colors.grey.shade300,
                    width: _tier == t.type ? 2 : 1),
              ),
              child: Row(
                children: [
                  Icon(
                      _tier == t.type
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: _tier == t.type ? const Color(0xFF2563EB) : Colors.grey.shade400,
                      size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(t.label,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  if (t.mrp > t.price)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text('₹${_fmt(t.mrp)}',
                          style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade500,
                              decoration: TextDecoration.lineThrough)),
                    ),
                  Text('₹${_fmt(t.price)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFF1E40AF)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Next you read and accept the MITC (SEBI requires it before payment), '
                  'then pay securely.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF1E40AF)),
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5)),
        ],
        const SizedBox(height: 16),
        _button('Accept MITC & pay ₹${_fmt(_chosen.price)}', _busy ? null : _pay),
      ]);
}
