/// Canonicalise an Indian mobile number to its 10 significant digits.
///
/// Mirror of `aq_backend_github/utilities/normalizeIndianMobile.js` and the
/// web's `src/utils/normalizeIndianMobile.js` — keep the three in step.
///
/// **Must be idempotent:** its own output, in any shape a form can render or
/// a field can store, has to reduce to the same ten digits. The Kotak
/// reconnect path built `'+91${value}'` blindly while the connect route
/// stored the "+91…" form back into `phone_number`, so the next attempt sent
/// `+91+91XXXXXXXXXX` — fourteen digits, rejected by the backend, with the
/// field read-only so the customer could not correct it (2026-09-21, four
/// accounts locked out of Kotak).
///
/// The previous local helper handled a SINGLE country-code prefix
/// (`^91\d{10}$`) and passed anything longer through unchanged, so it could
/// not reduce the doubled form. Stripping now loops, and only while more
/// than ten digits remain, so a genuine ten-digit number beginning `91` is
/// never truncated.
String? normalizeIndianMobile(Object? input) {
  var digits = (input?.toString() ?? '').replaceAll(RegExp(r'\D'), '');
  while (digits.length > 10 &&
      (digits.startsWith('91') || digits.startsWith('0'))) {
    digits = digits.startsWith('91') ? digits.substring(2) : digits.substring(1);
  }
  return RegExp(r'^\d{10}$').hasMatch(digits) ? digits : null;
}

/// `+91XXXXXXXXXX`, or null when [input] is not a valid Indian mobile.
String? toE164IndianMobile(Object? input) {
  final digits = normalizeIndianMobile(input);
  return digits == null ? null : '+91$digits';
}
