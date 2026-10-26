// ============================================================================
// FirebaseSessionGuard — keep a stale Firebase login from speaking for a user
// ============================================================================
//
// AuthTokenHttpClient attaches the Firebase ID token of whoever is signed in
// to Firebase, and AlphaQuark's backend binds the customer to that token's
// email. A phone (OTP) login never touched Firebase, so a Google session left
// on the device by an earlier sign-in kept speaking for this user: every
// model-portfolio call asked about the app's account while the token proved
// another one, and AlphaQuark refused it (403 MF_CUSTOMER_IDENTITY_MISMATCH;
// 9 such users on 2026-10-26).
//
// Signing out of Firebase is safe here: the app's own session is the TidiStock
// access_token, and AlphaQuark accepts a request without a Firebase token.
// ============================================================================

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'AuthTokenHttpClient.dart';

/// True when a Firebase login is present that is not this app account's.
/// A Firebase user without an email (phone auth, hidden Apple email) cannot
/// prove the app's email either, so it counts as foreign.
bool isForeignFirebaseEmail(String? firebaseEmail, String? appEmail) {
  final app = (appEmail ?? '').trim().toLowerCase();
  if (app.isEmpty) return false; // nothing to compare against
  return (firebaseEmail ?? '').trim().toLowerCase() != app;
}

/// Signs out of Firebase and Google and drops the cached token. Never throws.
Future<void> signOutFirebaseSession() async {
  try {
    await GoogleSignIn().signOut();
  } catch (_) {}
  try {
    await FirebaseAuth.instance.signOut();
  } catch (_) {}
  clearCachedAuthToken();
}

/// Signs out when the Firebase login belongs to someone other than
/// [appEmail]. Returns whether it signed out. Never throws.
Future<bool> dropForeignFirebaseSession(String? appEmail) async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !isForeignFirebaseEmail(user.email, appEmail)) {
      return false;
    }
  } catch (_) {
    return false;
  }
  await signOutFirebaseSession();
  return true;
}
