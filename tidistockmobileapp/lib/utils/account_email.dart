/// account_email — Apple private-relay identity guard.
///
/// Ported from Alphab2bapp `src/utils/accountEmail.js` (`isUsableEmail`).
/// Apple Sign-In ALWAYS returns an email — either the real address
/// ("Share My Email") or a `@privaterelay.appleid.com` alias ("Hide My
/// Email"). Per App Store Review Guideline 4, the app MUST accept whichever
/// address Apple provides as the account identity and must NOT require the
/// user to type a different one at sign-in time (see fleet memory
/// `apple-guideline4-relay-identity.md` — "accept relay+opt-in linking" is
/// the shipped fleet-wide policy). [isUsableEmail] is therefore NOT a
/// sign-in gate — it exists so callers can DETECT a relay identity (e.g. to
/// log it, or to offer an opt-in "link your real email" flow later) without
/// ever blocking or rejecting the relay address itself.
library;

const String _appleRelaySuffix = '@privaterelay.appleid.com';

/// Returns true when [email] looks like a real, non-relay address: non-null,
/// non-empty, and NOT an Apple `@privaterelay.appleid.com` alias.
///
/// Do NOT use this to reject a sign-in — see the module doc comment above.
bool isUsableEmail(String? email) {
  final e = (email ?? '').trim().toLowerCase();
  return e.isNotEmpty && !e.endsWith(_appleRelaySuffix);
}

/// Returns true when [email] is an Apple private-relay alias.
bool isAppleRelayEmail(String? email) {
  final e = (email ?? '').trim().toLowerCase();
  return e.isNotEmpty && e.endsWith(_appleRelaySuffix);
}
