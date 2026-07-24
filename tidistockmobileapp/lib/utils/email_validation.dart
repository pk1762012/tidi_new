/// email_validation — shared email normalisation, validation, and domain-typo
/// nudge ("Did you mean foo@gmail.com?"), ported from prod-alphaquark-github
/// / Alphab2bapp `src/utils/emailValidation.js` (kept in sync intentionally —
/// same regex, same messages, same typo map).
///
/// Closes the same two prevention gaps documented in that file:
///   - internal-whitespace ghost rows: [validateEmail] rejects any input
///     containing whitespace anywhere; [normalizeEmail] strips it defensively.
///   - typo-at-signup: [suggestDomain] detects common gateway/SMTP typos
///     (gmail.co, gmial.com, yhoo.com, hotnail.com, etc.) and returns a
///     corrected suggestion the UI can render as a non-blocking nudge.
library;

/// Same shape regex as the web/RN port — kept identical so behaviour is
/// consistent everywhere email is captured across the AlphaQuark fleet.
final RegExp emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

/// Normalize an email for storage / comparison:
///   - lower-case
///   - strip ALL whitespace (email addresses cannot legally contain spaces)
///
/// Returns "" for empty input.
String normalizeEmail(String? raw) {
  if (raw == null) return '';
  return raw.toLowerCase().replaceAll(RegExp(r'\s+'), '');
}

/// Result of [validateEmail].
class EmailValidationResult {
  final bool ok;
  final String? error;
  final String normalized;

  const EmailValidationResult({
    required this.ok,
    this.error,
    required this.normalized,
  });
}

/// validateEmail(raw) → EmailValidationResult
///   ok=true means the input looks like a real email AND has no internal
///   whitespace. `normalized` is the lower-cased + trimmed form, safe to
///   send to the backend.
///
///   ok=false carries an `error` string suitable for inline form display.
///   Distinguishes between "empty", "has internal whitespace", "wrong shape".
EmailValidationResult validateEmail(String? raw) {
  if (raw == null || raw.isEmpty) {
    return const EmailValidationResult(
      ok: false,
      error: 'Email is required',
      normalized: '',
    );
  }
  // Detect whitespace separately so we can give a precise error — useful
  // when someone pastes "foo@gmail. com" and would otherwise just see a
  // generic "invalid format" message and not know why.
  if (RegExp(r'\s').hasMatch(raw)) {
    return EmailValidationResult(
      ok: false,
      error: 'Email cannot contain spaces',
      normalized: normalizeEmail(raw),
    );
  }
  final trimmed = raw.trim();
  if (!emailRegex.hasMatch(trimmed)) {
    return EmailValidationResult(
      ok: false,
      error: 'Enter a valid email address',
      normalized: trimmed.toLowerCase(),
    );
  }
  return EmailValidationResult(ok: true, normalized: trimmed.toLowerCase());
}

// Common domain typos seen in production clientlistdatas ghost rows.
// Format: typo → correct. Kept in sync with emailValidation.js — add entries
// to BOTH files as new patterns surface.
const Map<String, String> _domainTypos = {
  // gmail
  'gmail.co': 'gmail.com',
  'gmail.con': 'gmail.com',
  'gmail.cm': 'gmail.com',
  'gmail.om': 'gmail.com',
  'gmial.com': 'gmail.com',
  'gnail.com': 'gmail.com',
  'gmaill.com': 'gmail.com',
  'gamil.com': 'gmail.com',
  'gmal.com': 'gmail.com',
  'gmail.in': 'gmail.com',
  // yahoo
  'yhoo.com': 'yahoo.com',
  'yaho.com': 'yahoo.com',
  'yahoo.co': 'yahoo.com',
  'yahoo.con': 'yahoo.com',
  'yahooo.com': 'yahoo.com',
  // hotmail / outlook
  'hotnail.com': 'hotmail.com',
  'hotmial.com': 'hotmail.com',
  'hotmai.com': 'hotmail.com',
  'hotmail.co': 'hotmail.com',
  'hotmail.con': 'hotmail.com',
  'outlok.com': 'outlook.com',
  'outloook.com': 'outlook.com',
  'outlook.co': 'outlook.com',
  // rediffmail / rocketmail / icloud
  'redifmail.com': 'rediffmail.com',
  'redifff.com': 'rediffmail.com',
  'rocketmail.co': 'rocketmail.com',
  'icloud.co': 'icloud.com',
  'icoud.com': 'icloud.com',
  // common India TLDs
  'yahoo.co.n': 'yahoo.co.in',
  'gmail.co.in': 'gmail.com',
};

/// suggestDomain(raw) → corrected email suggestion, or null.
///   If the email's domain (substring after "@") matches a known-typo entry,
///   returns the corrected full email. Otherwise null. Case-insensitive on
///   the domain match; preserves the local-part (lower-cased) so the
///   suggestion is paste-ready.
///
///   Returns null for inputs with no "@" or with multiple "@".
String? suggestDomain(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (!trimmed.contains('@')) return null;
  final parts = trimmed.split('@');
  if (parts.length != 2) return null;
  final local = parts[0].toLowerCase();
  final domain = parts[1].toLowerCase();
  if (local.isEmpty || domain.isEmpty) return null;
  final correct = _domainTypos[domain];
  if (correct != null && correct != domain) {
    return '$local@$correct';
  }
  return null;
}
