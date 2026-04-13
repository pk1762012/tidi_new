import 'package:flutter/widgets.dart';

/// Placeholder for Digio KYC e-signature integration.
///
/// Web app uses Digio for KYC before model portfolio subscription.
/// Currently disabled for mobile — set [enabled] to true when ready.
///
/// When enabled:
/// - [checkKycStatus] checks if user has completed KYC
/// - [initiateKyc] opens the Digio e-signature flow
class DigioService {
  DigioService._();
  static final DigioService instance = DigioService._();

  /// Feature flag — set to true to enable Digio KYC gate before subscriptions.
  static const bool enabled = false;

  /// Check if user has completed KYC via Digio.
  /// Returns true if KYC is complete or if Digio is disabled.
  Future<bool> checkKycStatus(String email) async {
    if (!enabled) return true;
    // TODO: Implement Digio KYC status check
    // GET /api/digio/status/{email} or check userDetails.digio_verification
    return true;
  }

  /// Initiate Digio KYC e-signature flow.
  /// Returns true if KYC was completed successfully.
  Future<bool> initiateKyc(BuildContext context, String email) async {
    if (!enabled) return true;
    // TODO: Implement Digio KYC flow
    // 1. POST /misc/digio/upload/pdf to generate document
    // 2. Open Digio SDK/WebView for e-signature
    // 3. Wait for callback, verify status
    return true;
  }
}
