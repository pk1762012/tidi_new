/// Phase3SdkConnectScreen — feature-gated SDK-primary broker connect entry.
///
/// Replaces the legacy `BrokerCredentialPage` / `BrokerAuthPage` flow
/// when `USE_SDK_BROKER_FLOW=true` in dotenv. Mounted from
/// `BrokerSelectionPage._connect()` and `ManageBrokersPage` behind the same
/// flag, so flipping it to false reverts to the legacy entry without a code
/// change. This controls broker-connection UI only; Release A Zerodha
/// model-portfolio execution always uses the guarded SDK execution lane.
///
/// What this screen does, per broker flow kind from the SDK schema
/// (see `aq_mobile_sdk/packages/flutter/lib/src/widgets/broker_form_schema.dart`):
///
///   - flow == credentials | credentials_totp:
///       Show [BrokerCredentialForm] with the SDK schema fields
///       (apiKey/secretKey/clientId/mpin/totp/etc. per broker). On
///       submit the form calls
///       [AqSdkClient.connectBroker] (submitEndpoint=connect:
///       AliceBlue/Dhan/Groww/Angel One) or
///       [AqSdkClient.updateBrokerCredentials] (submitEndpoint=
///       update-credentials: Kotak, IIFL). Returns to the caller with
///       `Navigator.pop(true)` on success.
///
///   - flow == oauth:
///       Show [BrokerCredentialForm] FIRST to collect any apiKey/
///       secretKey/clientCode the broker dev portal requires for the
///       OAuth round-trip (Zerodha is empty-fields → form auto-skips
///       to onContinueToOauth with `{}`). The form's `onContinueToOauth`
///       callback hands off to [WebViewBrokerAuthFlow] which:
///         1. POSTs the collected apiKey/secret to /sdk/v1/connections/
///            :broker/login-url to get the OAuth URL.
///         2. Opens a WebView at that URL.
///         3. Captures the redirect-URL navigation (matches the
///            per-broker redirect URL — `brokerConfig.redirectUrl ??
///            AqApiService.brokerRedirectUrl` — the SAME URL shown in
///            the green Redirect URL box and registered by the user in
///            the broker dev portal; resolves to the App Links host
///            only when `useAppLinksOAuth` is on).
///         4. POSTs the captured query params + extraExchangeBody
///            to /sdk/v1/connections/:broker/exchange-token.
///         5. Returns BrokerExchangeResult.
///       On success → `Navigator.pop(true)`. On error → reset to the
///       form with the error toasted.
///
///   - flow == stub (DummyBroker):
///       The form auto-succeeds without persisting credentials.
///
/// SUCCESS CONTRACT — when the SDK connect succeeds, `Navigator.pop`
/// returns `true` to BrokerSelectionPage which then refreshes
/// connectedBrokers via `_fetchConnectedBrokers()` (existing pattern).
/// The legacy code path also returns `true` on success, so the upstream
/// caller is symmetric.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'package:aq_mobile_sdk/aq_mobile_sdk.dart';

import '../../../models/broker_config.dart';
import '../../../service/AqApiService.dart';
import '../../../service/AqSdkService.dart';
import '../../../service/BrokerCryptoService.dart';
import '../../../service/BrokerSessionService.dart';
import '../../../service/CacheService.dart';
import '../../../widgets/BrokerHelpSection.dart';
import '../../../widgets/EgressIpCallout.dart';
import 'ReviewBrokerRecordsSheet.dart';

class Phase3SdkConnectScreen extends StatefulWidget {
  final String email;
  final BrokerConfig brokerConfig;

  const Phase3SdkConnectScreen({
    super.key,
    required this.email,
    required this.brokerConfig,
  });

  @override
  State<Phase3SdkConnectScreen> createState() => _Phase3SdkConnectScreenState();
}

class _Phase3SdkConnectScreenState extends State<Phase3SdkConnectScreen> {
  /// When non-null, render WebViewBrokerAuthFlow instead of the form.
  /// Set by the form's onContinueToOauth callback (oauth flow brokers)
  /// with the collected apiKey/secretKey/clientCode etc., OR by the
  /// re-auth direct-to-OAuth autojump (see [_maybeAutoJumpToOauthReauth]).
  Map<String, dynamic>? _oauthExtraBody;

  /// One-shot guard for the re-auth autojump. Once we've handed stored
  /// creds to WebViewBrokerAuthFlow as `extraExchangeBody`, a subsequent
  /// userDetails refresh (or rebuild) must NOT re-jump and yank the user
  /// back to a fresh WebView. Mirror of RN `reauthJumpFiredRef` in
  /// `Alphab2bapp/src/components/BrokerConnectionModal/Phase3SdkBrokerModal.js`
  /// (commit 004b406).
  bool _reauthJumpFired = false;

  /// Last error message — surfaced as a SnackBar above the form. This is
  /// the HUMAN sentence; the machine code lives in [_lastErrorCode] and is
  /// rendered small underneath so support can still quote it.
  String? _lastError;

  /// `broker_login_url_missing (HTTP 400)` and friends. Kept separate so
  /// the code never becomes the whole message the customer sees.
  String? _lastErrorCode;

  /// True after the SDK reports successful connection AND the post-
  /// success housekeeping (cache invalidation, session-time tracking,
  /// model-portfolio auto-switch) has completed. Triggers the brief
  /// success splash before we open the ReviewBrokerRecordsSheet and
  /// pop back to the caller. Mirrors the legacy `_status='success'`
  /// transition in `BrokerAuthPage._onConnectionSuccess`.
  bool _showingSuccess = false;

  /// Per-broker schema override that augments the SDK's default schema
  /// with `initialValue` (reconnect pre-fill) and/or `transformValue`
  /// (paste-tolerant input normalisation). Built async in [initState]
  /// because computing initialValue requires a network read for some
  /// brokers (e.g. Kotak reads saved mobileNumber from
  /// connected_brokers). null until the async build completes;
  /// `_schemaOverridePending` controls whether the form is gated
  /// while we wait for that build.
  ///
  /// Only set for brokers where the SDK default schema would
  /// regress legacy UX. Today: Kotak. As we audit more brokers we
  /// move them through here too. See docs/SDK_BROKER_PARITY_AUDIT.md
  /// for the per-broker checklist.
  BrokerFormSchema? _schemaOverride;

  /// True when this broker needs a schema override AND the override
  /// hasn't been built yet. The form is gated (IgnorePointer) during
  /// this window so a fast user can't paste-and-submit before the
  /// pre-fill / transformValue hooks are wired in. Defaults true ONLY
  /// for brokers that need an override (set in [initState]); for
  /// every other broker it stays false and the form is interactive
  /// immediately.
  bool _schemaOverridePending = false;

  BrokerName? get _brokerName =>
      BrokerName.fromWireName(widget.brokerConfig.name);

  /// SDK BrokerName.wireName isn't always identical to legacy
  /// brokerConfig.name. We log a warning if the lookup fails so the
  /// user sees a deterministic message instead of a silent freeze.
  @override
  void initState() {
    super.initState();
    if (_brokerName == null) {
      debugPrint(
        '[Phase3SdkConnectScreen] No BrokerName mapping for legacy '
        'name "${widget.brokerConfig.name}". The SDK schema may not '
        'cover this broker.',
      );
      return;
    }
    // Build per-broker schema override. For brokers that need one
    // (Kotak today; others added as audited), gate the form until the
    // override is ready so a fast user can't submit against the SDK
    // default before pre-fill / transformValue have been wired in.
    if (_brokerNeedsSchemaOverride(_brokerName!)) {
      _schemaOverridePending = true;
      _maybeBuildSchemaOverride();
    }
    // Re-auth direct-to-OAuth jump. For OAuth-flow brokers where the
    // user already has connected_brokers[broker] populated, skip the
    // credential form and hand stored apiKey + secretKey to
    // WebViewBrokerAuthFlow. The SDK's `/login-url` route mints a fresh
    // OAuth URL from those creds, the WebView opens the broker login
    // page, and the user is usually one TOTP / one tap from done —
    // matches the legacy `reauthConfig.authUrl` UX from BrokerAuthPage.
    // Brokers in the credentials / credentials_totp set (Kotak, Groww,
    // IIFL) keep the form path because mpin / totp / freshly entered
    // creds are required every reconnect.
    _maybeAutoJumpToOauthReauth();
  }

  /// Brokers whose Phase 3 SDK schema is `flow: oauth` AND whose re-auth
  /// can short-circuit the credential form by handing stored apiKey /
  /// secretKey directly to `WebViewBrokerAuthFlow.extraExchangeBody`.
  ///
  /// Mirror of the RN `OAUTH_REAUTH_AUTOJUMP_BROKERS` set in
  /// `Alphab2bapp/src/components/BrokerConnectionModal/Phase3SdkBrokerModal.js`
  /// (commit 004b406). Angel One is intentionally excluded for now —
  /// the shared-mode schema renders empty fields and the legacy reauth
  /// path on tidi_new still owns shared-key OAuth; promoting Angel One
  /// here is a separate audit.
  static const Set<BrokerName> _kOauthReauthAutojumpBrokers = {
    BrokerName.zerodha,
    BrokerName.upstox,
    BrokerName.iciciDirect,
    BrokerName.hdfcSecurities,
    BrokerName.motilalOswal,
    BrokerName.fyers,
    BrokerName.dhan,
    BrokerName.aliceBlue,
    BrokerName.axisSecurities,
    BrokerName.angelOne,
  };

  /// Once on mount: if [broker] is OAuth + the user already has stored
  /// creds for it, set [_oauthExtraBody] so the build() switches to
  /// WebViewBrokerAuthFlow and skips the form. One-shot via
  /// [_reauthJumpFired]. Silently no-ops on any error — first-connect
  /// path then renders the form as usual.
  Future<void> _maybeAutoJumpToOauthReauth() async {
    final broker = _brokerName;
    if (broker == null) return;
    if (!_kOauthReauthAutojumpBrokers.contains(broker)) return;
    if (_reauthJumpFired) return;
    if (_oauthExtraBody != null) return;
    if (_lastError != null) return;
    try {
      final userDetails = await AqApiService.instance.getUserDetails(
        widget.email,
      );
      final stored = BrokerCryptoService.instance.getStoredBrokerCreds(
        userDetails,
        widget.brokerConfig.name,
      );
      // Empty-fields brokers (Dhan / AliceBlue / Axis) need no stored
      // creds — backend ignores extras and shared/per-broker config
      // resolves server-side. Zerodha is empty-fields too but seeds
      // apiKey from dotenv (ccxt-india gen-access-token requires it).
      // For per-broker-OAuth brokers (Upstox / ICICI / HDFC / Motilal
      // / Fyers) we MUST have stored creds — without apiKey + secretKey
      // the backend can't mint a login-url.
      // Brokers where backend resolves all creds server-side and the
      // mobile sends an empty extras object. For Angel One this is
      // mode-dependent: shared mode = empty (server resolves platform
      // shared apiKey), per-customer mode = needs stored apiKey +
      // secretKey + clientCode (the user's own SmartAPI app).
      final useSharedAngelOne = _useSharedAngelOneKeyEnv();
      final isEmptyFieldsBroker =
          broker == BrokerName.dhan ||
          broker == BrokerName.aliceBlue ||
          broker == BrokerName.axisSecurities ||
          broker == BrokerName.zerodha ||
          (broker == BrokerName.angelOne && useSharedAngelOne);
      if (!isEmptyFieldsBroker && stored == null) return;
      if (!mounted) return;
      _reauthJumpFired = true;
      setState(() {
        _oauthExtraBody = _buildOauthReauthExtras(
          broker,
          stored,
          useSharedAngelOne,
        );
        _lastError = null;
        _lastErrorCode = null;
      });
    } catch (e) {
      // First-connect users hit this every time userDetails is empty
      // or connected_brokers is missing — that's the expected path,
      // not an error. Surface only in debug for diagnostics.
      if (kDebugMode) {
        debugPrint(
          '[Phase3SdkConnectScreen] reauth-autojump probe failed '
          '(falling through to form): $e',
        );
      }
    }
  }

  /// Build the `extraExchangeBody` for an OAuth re-auth from stored
  /// creds. Forwarded by `WebViewBrokerAuthFlow` to the SDK's
  /// `/login-url` route so backend mints a fresh OAuth URL using the
  /// user's saved keys instead of asking the user to re-paste them.
  ///
  /// IMPORTANT: apiKey + secretKey MUST be re-encrypted with the
  /// `'ApiKeySecret'` AES envelope before sending. Backend SDK route
  /// `/login-url` proxies the values to legacy `/api/<broker>/update-key`
  /// which calls `checkValidApiAnSecret(data.apiKey)` to decrypt. Sending
  /// plaintext would make decrypt return garbage and ccxt's outbound
  /// call would fail. Mirror of RN `buildOauthReauthExtras`
  /// (`Alphab2bapp/src/components/BrokerConnectionModal/Phase3SdkBrokerModal.js`
  /// commit 570e45d).
  ///
  /// Per-broker shape:
  ///   - Zerodha:   {apiKey: ZERODHA_API_KEY from dotenv} — plaintext
  ///                (Zerodha's apiKey is platform-shared, env-supplied)
  ///   - Dhan / AliceBlue / Axis: {} — partner OAuth, server-side config
  ///   - Angel One: {} for shared mode (most common); per-customer mode
  ///                pre-fills via schema override and uses form path.
  ///   - Fyers: {secretKey: enc(OAuth secret), clientCode: App ID} —
  ///                DB-side field naming. Backend reads data.secretKey
  ///                (decrypted via checkValidApiAnSecret) + data.clientCode
  ///                (plaintext App ID).
  ///   - Upstox / ICICI / HDFC / Motilal: {apiKey: enc, secretKey: enc,
  ///                clientCode: pt} — encrypt both per-user OAuth creds.
  static Map<String, dynamic> _buildOauthReauthExtras(
    BrokerName broker,
    StoredBrokerCreds? stored,
    bool useSharedAngelOne,
  ) {
    final crypto = BrokerCryptoService.instance;
    String enc(String raw) => raw.isEmpty ? '' : crypto.encryptCredential(raw);

    if (broker == BrokerName.zerodha) {
      // Zerodha apiKey is sent as-is (platform-shared env value, used
      // by ccxt-india's gen-access-token; backend ccxt does not AES-
      // decrypt this field for Zerodha).
      return {'apiKey': dotenv.env['ZERODHA_API_KEY'] ?? ''};
    }
    if (broker == BrokerName.dhan ||
        broker == BrokerName.aliceBlue ||
        broker == BrokerName.axisSecurities) {
      // Partner OAuth — backend uses platform partner ID/appcode.
      return {};
    }
    if (broker == BrokerName.angelOne) {
      // Two modes:
      //   shared (default): backend resolves per-tenant `angel_one_api_key`
      //     from AllAdvisorDetails and calls ccxt /angelone/login-url/link
      //     with the shared key. Mobile sends {}.
      //   per-customer: user has their own SmartAPI app on smartapi.
      //     angelone.in. Stored apiKey + secretKey + clientCode in
      //     connected_brokers[Angel One]. Backend SDK route's per-
      //     customer dispatch (connections.js:1010+) calls
      //     /api/angel-one/update-key with these to mint the publisher-
      //     login URL via the user's own SmartAPI App.
      if (useSharedAngelOne) return {};
      if (stored == null) return {};
      final extras = <String, dynamic>{};
      if (stored.apiKey.isNotEmpty) extras['apiKey'] = enc(stored.apiKey);
      if (stored.secretKey.isNotEmpty) {
        extras['secretKey'] = enc(stored.secretKey);
      }
      if (stored.clientCode.isNotEmpty) {
        extras['clientCode'] = stored.clientCode;
      }
      return extras;
    }
    if (stored == null) return {};
    if (broker == BrokerName.fyers) {
      // Fyers field-naming inversion (mirror of FyersConnect.js:343-355
      // legacy reauth path). getStoredBrokerCreds returns:
      //   stored.apiKey       = decrypted DB.secretKey (the OAuth secret)
      //   stored.clientCode   = plaintext DB.clientCode (App ID)
      // Backend Fyers /update-key expects:
      //   data.secretKey      = encrypted OAuth secret (calls
      //                         checkValidApiAnSecret to decrypt)
      //   data.clientCode     = plaintext App ID (clientId)
      // So put encrypted OAuth secret in extras.secretKey (NOT apiKey).
      final extras = <String, dynamic>{};
      if (stored.apiKey.isNotEmpty) extras['secretKey'] = enc(stored.apiKey);
      if (stored.clientCode.isNotEmpty) {
        extras['clientCode'] = stored.clientCode;
      }
      return extras;
    }
    // Upstox / ICICI Direct / Hdfc Securities / Motilal Oswal:
    // apiKey + secretKey both encrypted, clientCode plaintext.
    final extras = <String, dynamic>{};
    if (stored.apiKey.isNotEmpty) extras['apiKey'] = enc(stored.apiKey);
    if (stored.secretKey.isNotEmpty) {
      extras['secretKey'] = enc(stored.secretKey);
    }
    if (stored.clientCode.isNotEmpty) extras['clientCode'] = stored.clientCode;
    return extras;
  }

  /// Whether [broker] has a schema override builder defined below in
  /// `_maybeBuildSchemaOverride`. Used by [initState] to decide whether
  /// to gate the form on the override resolving. Add a broker here
  /// the same time you add its builder.
  bool _brokerNeedsSchemaOverride(BrokerName broker) {
    switch (broker) {
      case BrokerName.kotak:
        return true;
      case BrokerName.angelOne:
        // Shared-mode advisors (the platform default) need the
        // Angel One form to render empty (like Zerodha) instead of
        // asking for per-customer apiKey + secretKey + clientCode.
        // Per-customer-mode advisors keep the SDK default 3-field
        // shape. Branch on the dotenv flag.
        return _useSharedAngelOneKeyEnv();
      default:
        return false;
    }
  }

  /// Build the per-broker schema override. Runs once on mount.
  Future<void> _maybeBuildSchemaOverride() async {
    final broker = _brokerName!;
    BrokerFormSchema? override;
    if (broker == BrokerName.kotak) {
      override = await _buildKotakSchemaOverride();
    } else if (broker == BrokerName.angelOne && _useSharedAngelOneKeyEnv()) {
      override = _buildAngelOneSharedSchemaOverride();
    }
    // Add other broker-specific builders here as they're audited.

    if (!mounted) return;
    setState(() {
      _schemaOverride = override;
      _schemaOverridePending = false;
    });
  }

  /// Mirror of `BrokerSelectionPage._useSharedAngelOneKey` getter.
  /// Reads `USE_SHARED_ANGEL_ONE_KEY` from dotenv (defaults true to
  /// match the platform-wide shared-key default — that's the safer
  /// direction since shared-mode is what every legacy advisor was on).
  static bool _useSharedAngelOneKeyEnv() {
    final v = (dotenv.env['USE_SHARED_ANGEL_ONE_KEY'] ?? '')
        .trim()
        .toLowerCase();
    if (v == 'false' || v == '0' || v == 'no') return false;
    return true;
  }

  /// Angel One shared-mode override: render an empty form (like
  /// Zerodha). The platform's shared apiKey is supplied server-side by
  /// `_resolveAdvisorAngelOneKey`; the user just taps Connect, the
  /// WebView opens at SmartAPI publisher-login, and the captured
  /// `auth_token` is exchanged via the `/exchange-token` shared-mode
  /// dispatch added in AQ backend commit `177ce21`.
  BrokerFormSchema _buildAngelOneSharedSchemaOverride() {
    final defaultSchema = brokerFormSchemas[BrokerName.angelOne]!;
    return BrokerFormSchema(
      broker: defaultSchema.broker,
      flow: BrokerFlowKind.oauth,
      // Reduced intro for shared mode — no per-customer SmartAPI app
      // required, the platform handles it. Avoids confusing the user
      // with prerequisites that don't apply.
      intro:
          "Sign in to your Angel One account. The advisor's SmartAPI key "
          "is used server-side; you only provide your Angel One trading "
          "credentials in the WebView.",
      prerequisites: const [],
      submitEndpoint: defaultSchema.submitEndpoint,
      submitLabel: defaultSchema.submitLabel,
      defaultRedirectUrl: defaultSchema.defaultRedirectUrl,
      fields: const [],
    );
  }

  /// Kotak: smart-prefill on reconnect. Pre-fills the 3 stable fields
  /// (apiKey + ucc + mobileNumber) so the user only types mpin + totp
  /// every reconnect. Cuts re-entry from 5 fields to 2.
  ///
  /// IMPORTANT: mpin is intentionally NEVER pre-filled, even though
  /// it's a stable per-account value. The backend deliberately does
  /// not persist mpin in `connected_brokers[]` — it's a personal PIN
  /// and Kotak's security posture says it should be re-entered on
  /// every session. (totp is the same — but for a different reason:
  /// it rotates every 30s.) Mirror of Alphab2bapp `dc38554` Kotak
  /// prefill correctness fix, which corrected an earlier `f5c168d`
  /// version that tried to pre-fill mpin from a non-existent
  /// connected_brokers slot.
  ///
  /// Sources:
  ///   apiKey      ← `connected_brokers[Kotak].apiKey` (decrypted)
  ///   ucc         ← `connected_brokers[Kotak].ucc` (or `clientCode`,
  ///                  plaintext)
  ///   mobileNumber ← `userDetails['phone_number']` (top-level user
  ///                  doc, not connected_brokers — Kotak.js:185
  ///                  reference). Falls back to
  ///                  `connected_brokers[Kotak].mobileNumber` if
  ///                  some legacy advisor stored it there.
  ///
  /// Mobile-number normalisation via `_normaliseKotakMobile` applies
  /// on every keystroke + paste so all paste shapes (+91 prefixed /
  /// 0-prefixed / spaced) reduce to canonical `+919876543210` for
  /// both validation and submit.
  ///
  /// On first connect (no stored creds) initialValue is null for
  /// every field — same as the default schema.
  Future<BrokerFormSchema> _buildKotakSchemaOverride() async {
    StoredBrokerCreds? stored;
    String mobileSource = '';
    try {
      final userDetails = await AqApiService.instance.getUserDetails(
        widget.email,
      );
      if (userDetails != null) {
        stored = BrokerCryptoService.instance.getStoredBrokerCreds(
          userDetails,
          'Kotak',
        );
        // Mobile number resolution mirrors Alphab2bapp `dc38554`:
        //   primary    → userDetails['phone_number'] (top-level user doc)
        //   fallback   → connected_brokers[Kotak].mobileNumber (legacy
        //                advisors that stored it inside the broker
        //                slot — rare; getStoredBrokerCreds surfaces it
        //                via stored.mobileNumber)
        // The fallback supports first-connect-after-signup (when the
        // connected_brokers entry doesn't exist yet) AND legacy
        // advisors who stored mobile inside the slot.
        final topLevel = userDetails['phone_number'];
        if (topLevel is String && topLevel.isNotEmpty) {
          mobileSource = topLevel;
        } else if (stored?.mobileNumber.isNotEmpty == true) {
          mobileSource = stored!.mobileNumber;
        }
      }
    } catch (e) {
      debugPrint('[Phase3SdkConnectScreen][Kotak] pre-fill failed: $e');
    }

    final normalisedMobileInitial = _normaliseKotakMobile(mobileSource);

    final defaultSchema = brokerFormSchemas[BrokerName.kotak]!;
    return BrokerFormSchema(
      broker: defaultSchema.broker,
      flow: defaultSchema.flow,
      intro: defaultSchema.intro,
      prerequisites: defaultSchema.prerequisites,
      submitEndpoint: defaultSchema.submitEndpoint,
      submitLabel: defaultSchema.submitLabel,
      defaultRedirectUrl: defaultSchema.defaultRedirectUrl,
      fields: [
        for (final f in defaultSchema.fields)
          BrokerFormField(
            name: f.name,
            label: f.label,
            helper: f.helper,
            placeholder: f.placeholder,
            inputType: f.inputType,
            secureEntry: f.secureEntry,
            required: f.required,
            redactInLogs: f.redactInLogs,
            encrypt: f.encrypt,
            options: f.options,
            pattern: f.pattern,
            patternError: f.patternError,
            // Per-field smart-prefill mapping. Empty string → null
            // (so the underlying SDK form treats it as "no initial").
            //   - mpin: intentionally NEVER pre-filled — backend doesn't
            //     store it (security: personal PIN). User must type
            //     every reconnect.
            //   - totp: intentionally NEVER pre-filled — rotates every
            //     30s.
            // The other 3 fields are auto-filled if we have stored data.
            initialValue: switch (f.name) {
              'apiKey' =>
                stored?.apiKey.isNotEmpty == true ? stored!.apiKey : null,
              'mobileNumber' =>
                normalisedMobileInitial.isEmpty
                    ? null
                    : normalisedMobileInitial,
              'ucc' => stored?.ucc.isNotEmpty == true ? stored!.ucc : null,
              _ => null,
            },
            // Mobile-number transform applies on every keystroke +
            // paste so the canonical form is what gets validated and
            // submitted regardless of how the user typed/pasted.
            transformValue: f.name == 'mobileNumber'
                ? _normaliseKotakMobile
                : null,
          ),
      ],
    );
  }

  /// `+91 9876543210` / `09876543210` / `98765 43210` / `+919876543210`
  /// / bare `9876543210` → `+919876543210`. Anything that doesn't
  /// reduce to 10 digits passes through unchanged so the strict regex
  /// pattern can reject it with the existing patternError. Idempotent
  /// (`f(f(x)) == f(x)`) per the SDK's contract for transformValue.
  static String _normaliseKotakMobile(String input) {
    final digits = input.replaceAll(RegExp(r'\D'), '');
    String tenDigits;
    if (RegExp(r'^91\d{10}$').hasMatch(digits)) {
      tenDigits = digits.substring(2);
    } else if (RegExp(r'^0\d{10}$').hasMatch(digits)) {
      tenDigits = digits.substring(1);
    } else if (RegExp(r'^\d{10}$').hasMatch(digits)) {
      tenDigits = digits;
    } else {
      // Can't normalise — return raw so the pattern can reject.
      return input;
    }
    return '+91$tenDigits';
  }

  /// Dig the human-readable reason out of an SDK error.
  ///
  /// The backend puts it in `detail` (see `_upstreamDetail` in
  /// `Routes/sdk/v1/connections.js`), but older backends only sent the
  /// machine code plus an `upstream` blob — so we also mine `upstream`
  /// here rather than depending on a paired backend deploy.
  ///
  /// Before this, the banner read exactly `broker_login_url_missing
  /// (HTTP 400)`, which names our internal symptom and not the cause. On
  /// 2026-09-18 (tidi) that hid "Check your 'client_id' and 'redirect_uri';
  /// one or both are incorrect." (Upstox UDAPI100068) and "Authentication
  /// Fail :: Invalid Checksum." (ICICI — the Breeze checksum is derived
  /// from the API secret, so the secret did not match the app key). Both
  /// are fixable by the customer in the broker's own developer portal, and
  /// neither reached them. Worse, the only actionable-looking thing on the
  /// screen was the "Dedicated IP required" panel, so a credential error
  /// read as an IP-whitelisting problem.
  static String? _reasonFrom(SdkRequestError error) {
    String? clean(dynamic v) {
      if (v is! String) return null;
      final t = v.trim();
      if (t.isEmpty || t == 'error') return null;
      return t.length > 400 ? '${t.substring(0, 400)}…' : t;
    }

    final fromDetail = clean(error.detail);
    if (fromDetail != null) return fromDetail;

    final raw = error.raw;
    if (raw is! Map) return null;

    const keys = <String>[
      'detail',
      'error_message',
      'errorMessage',
      'message',
      'msg',
      'error_description',
      'reason',
    ];
    final candidates = <dynamic>[
      raw['upstream'],
      raw,
      (raw['upstream'] is Map) ? (raw['upstream'] as Map)['data'] : null,
      (raw['upstream'] is Map &&
              (raw['upstream'] as Map)['errors'] is List &&
              ((raw['upstream'] as Map)['errors'] as List).isNotEmpty)
          ? ((raw['upstream'] as Map)['errors'] as List).first
          : null,
    ];
    for (final candidate in candidates) {
      if (candidate is String) {
        final direct = clean(candidate);
        if (direct != null) return direct;
      }
      if (candidate is Map) {
        for (final k in keys) {
          final hit = clean(candidate[k]);
          if (hit != null) return hit;
        }
      }
    }
    return null;
  }

  void _onError(SdkRequestError error) {
    final reason = _reasonFrom(error);
    setState(() {
      _lastError =
          reason ??
          "We couldn't connect ${widget.brokerConfig.name}. Check the API "
              'key, secret and Redirect URL in your '
              '${widget.brokerConfig.name} developer portal, then try again.';
      _lastErrorCode =
          '${error.code}${error.httpStatus > 0 ? " (HTTP ${error.httpStatus})" : ""}';
      // If we were in OAuth, drop back to the form so the user can retry
      // with new credentials if needed.
      _oauthExtraBody = null;
    });
    if (kDebugMode) {
      debugPrint(
        '[Phase3SdkConnectScreen] ${widget.brokerConfig.name} error: '
        '$_lastErrorCode $_lastError',
      );
    }
  }

  /// Post-persistence verification — the SDK reported success, now prove
  /// AlphaQuark actually SAVED the session before anything downstream
  /// treats this as a connected broker. Port of Alphab2bapp
  /// `Phase3SdkBrokerModal.onSuccess` → `refreshAndReconcile` →
  /// `verifyPersistedBrokerConnection` (2026-09-17, commits 1d5a943 /
  /// feafe73 / 7558458): a Kite WebView can re-authenticate from still-
  /// valid cookies, which only proves the BROKER login completed — not
  /// that the exchange-token write landed. Reads `GET /sdk/v1/user/status`
  /// (session-bound, tenant resolved server-side) with one bounded retry.
  ///
  /// Returns true when the connect may proceed:
  ///   - verified (record names this broker, connected)         → true
  ///   - unreadable (network / 404 / 5xx — no evidence either way) → true,
  ///     fail OPEN; the rebalance-entry gate re-reads canonical state
  ///     before any order path and remains the backstop.
  ///   - contradicted (record read, names another broker / not
  ///     connected)                                              → false,
  ///     fail CLOSED: the error banner is shown, the OAuth phase is
  ///     cleared, and this screen stays open so the customer can retry.
  ///     We never `pop(true)` on this path, so BrokerSelectionPage
  ///     cannot hand a fabricated connection to the rebalance flow.
  ///
  /// The retry covers only the idempotent status read — never the
  /// broker's single-use OAuth request token.
  Future<bool> _verifyPersisted() async {
    final brokerName = _brokerName;
    if (brokerName == null) return true;
    final client = AqSdkService.instance.client;
    if (client == null) {
      debugPrint(
        '[Phase3SdkConnectScreen] SDK client unavailable — skipping '
        'persistence verification (fail open)',
      );
      return true;
    }
    try {
      final verified = await client.verifyPersistedBrokerConnection(
        brokerName,
        onUnreadable: (message) => debugPrint(
          '[Phase3SdkConnectScreen] persistence verification unreadable '
          '(fail open): $message',
        ),
      );
      if (kDebugMode && verified != null) {
        debugPrint(
          '[Phase3SdkConnectScreen] ${brokerName.wireName} verified as '
          'canonical (${verified.connectBrokerStatus})',
        );
      }
      return true;
    } on BrokerPersistenceNotVerifiedError catch (e) {
      debugPrint(
        '[Phase3SdkConnectScreen] ${brokerName.wireName} persistence '
        'CONTRADICTED: observed primary='
        '${e.observed?.primaryBrokerRaw} status='
        '${e.observed?.connectBrokerStatus}',
      );
      if (!mounted) return false;
      setState(() {
        _lastError =
            'Connection could not be verified. ${e.message} '
            'Please retry now or reconnect later.';
        _lastErrorCode = null;
        _oauthExtraBody = null;
        _showingSuccess = false;
      });
      return false;
    }
  }

  Future<void> _onSuccess() async {
    if (kDebugMode) {
      debugPrint(
        '[Phase3SdkConnectScreen] ${widget.brokerConfig.name} connect OK via SDK — verifying persistence',
      );
    }
    // The verification read must not be served from the warm user cache.
    AqApiService.instance.invalidateUserCache();
    if (!await _verifyPersisted()) return;
    if (!mounted) return;

    // Mirror BrokerAuthPage._onConnectionSuccess so the SDK path leaves
    // the app in the same state legacy does after a connect:
    //
    //   1. Invalidate the per-email brokers cache so the next read of
    //      `aq/user/brokers:<email>` hits the network and returns the
    //      newly-stored row instead of stale data.
    //   2. Clear the AqApiService user cache for the same reason.
    //   3. Clear the "no broker" preference — the user JUST connected one.
    //   4. Save the session start time. BrokerTokenExpiryBanner reads
    //      this to compute "Expires in Xh Ym" labels on ManageBrokersPage
    //      and to fire the proactive token-expiry banner.
    //   5. Auto-switch model portfolios to the newly connected broker.
    //      Without this, the user's existing model portfolios stay
    //      pinned to the OLD broker and the rebalance flow asks them
    //      to "reconnect" until they manually pick the new one. Legacy
    //      always does this on every successful connect.
    //   6. Show success splash for ~1s — same beat as legacy.
    //   7. Open ReviewBrokerRecordsSheet so the user can migrate prior
    //      execution records to the new broker (matches the prod web
    //      `ReviewBrokerRecordsModal` UX).
    //   8. Pop back to BrokerSelectionPage with `true`.
    CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
    AqApiService.instance.invalidateUserCache();
    AqApiService.instance.setNoBrokerPreference(false);
    await BrokerSessionService.instance.saveSessionTime(
      widget.brokerConfig.name,
    );

    try {
      await AqApiService.instance.changeBrokerModelPortfolio(
        email: widget.email,
        broker: widget.brokerConfig.name,
      );
    } catch (e) {
      // Non-fatal — the connect succeeded; if the model-portfolio switch
      // fails the user can still manually switch in InvestedPortfoliosPage.
      // Legacy treats it the same way (no rollback / no error UI).
      debugPrint(
        '[Phase3SdkConnectScreen] changeBrokerModelPortfolio failed (non-fatal): $e',
      );
    }

    if (!mounted) return;
    setState(() => _showingSuccess = true);
    await Future.delayed(const Duration(seconds: 1));
    if (!mounted) return;

    // Match legacy: open the migration sheet AFTER the splash. If the
    // sheet is dismissed (returns null) we still pop true — the connect
    // itself succeeded regardless of what the user does in the sheet.
    await ReviewBrokerRecordsSheet.show(
      context,
      userEmail: widget.email,
      newBroker: widget.brokerConfig.name,
    );

    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    // Success splash — shown for the ~1s window between SDK reporting
    // success and ReviewBrokerRecordsSheet opening. Matches the legacy
    // `_status == 'success'` UI in BrokerAuthPage._buildSuccess (the
    // green check, "Broker Connected!" title, "Setting things up..."
    // subtitle).
    if (_showingSuccess) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.green.shade100,
                  ),
                  child: Icon(
                    Icons.check_circle,
                    color: Colors.green.shade700,
                    size: 56,
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Broker Connected!',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  'Setting things up…',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final brokerName = _brokerName;
    if (brokerName == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Connect ${widget.brokerConfig.name}')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 48),
                const SizedBox(height: 12),
                Text(
                  '${widget.brokerConfig.name} is not yet mapped in the SDK '
                  'broker schema. Use the legacy connect flow until the SDK '
                  'enum is updated.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // OAuth phase — WebView round-trip after form has collected creds.
    if (_oauthExtraBody != null) {
      return Scaffold(
        appBar: AppBar(title: Text('Connect ${widget.brokerConfig.name}')),
        body: WebViewBrokerAuthFlow(
          broker: brokerName,
          // Per-broker redirect URL — MUST be the exact URL the user
          // registered in the broker's dev portal (the green "Redirect
          // URL" box shown by BrokerHelpSection / legacy), because the
          // SDK uses this value for BOTH the redirect_uri it sends to
          // /login-url AND the callback match-target it watches for.
          //
          // Previously hardcoded to `appLinksRedirectUrl`
          // (app-links.alphaquark.in/broker-callback). With
          // `useAppLinksOAuth == false` (the default — only Groww uses
          // App Links), the user is told to register
          // `brokerRedirectUrl` (the advisor web URL), so the app-links
          // value never matched what the broker actually redirects to.
          // The broker either rejected the OAuth request (redirect_uri
          // mismatch → "We couldn't connect") or redirected to the web
          // URL the matcher then missed → the WebView navigated to the
          // advisor sign-in page instead of completing in-app.
          // (2026-05-28 user-reported on Fyers; same root cause as the
          // ICICI "redirects to signup after connect" sub-report.)
          // Now mirrors legacy `_connectFyers` / `_connectUpstox`
          // (which pass `brokerRedirectUrl`). When `useAppLinksOAuth`
          // is ON, `brokerRedirectUrl` returns `appLinksRedirectUrl`,
          // so the App Links flow still works.
          redirectUrl:
              widget.brokerConfig.redirectUrl ??
              AqApiService.instance.brokerRedirectUrl,
          extraExchangeBody: _oauthExtraBody,
          onSuccess: (_) => _onSuccess(),
          onError: _onError,
          onClose: () {
            // User backed out of WebView — drop back to form so they can
            // retry. Don't pop the route; that'd return false and the
            // upstream BrokerSelectionPage would think the connect failed.
            setState(() => _oauthExtraBody = null);
          },
        ),
      );
    }

    // Credential / TOTP / oauth-collect-creds phase.
    //
    // Layout: the IP callout + help section are passed to the SDK form
    // as `header` so they live INSIDE its existing SingleChildScrollView.
    // Earlier this screen stacked them above an `Expanded`-wrapped form
    // in a Column — that froze the entire top half of the screen and
    // the user couldn't scroll past the help/video to reach the form
    // fields. Threading them as `header` gives a single unified scroll.
    final headerWidgets = <Widget>[
      EgressIpCallout(
        broker: widget.brokerConfig.name,
        email: widget.email,
        // Informational only: the callout explains the IP-whitelist
        // requirement and lets the user claim a dedicated IP. We no
        // longer gate the form on acknowledgment (the backend rejects
        // a premature submit with an actionable message), so there's
        // nothing to track here.
        onAcknowledgeChange: (_) {},
      ),
      // Per-broker help: video tutorial + expandable setup steps + note.
      // Data-driven from BrokerConfig — same source the legacy
      // BrokerCredentialPage uses, so legacy and SDK lanes never diverge.
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: BrokerHelpSection(brokerConfig: widget.brokerConfig),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text('Connect ${widget.brokerConfig.name}')),
      body: SafeArea(
        child: Column(
          children: [
            if (_lastError != null)
              Container(
                width: double.infinity,
                color: const Color(0xFFFEE2E2),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _lastError!,
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        height: 1.4,
                      ),
                    ),
                    if (_lastErrorCode != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _lastErrorCode!,
                        style: const TextStyle(
                          color: Color(0xFFB91C1C),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              // IgnorePointer blocks user interaction with the SDK
              // form ONLY during `_schemaOverridePending` — the
              // short-lived async race in initState while pre-fill /
              // transformValue hooks are wired in (~milliseconds; users
              // will not get stuck).
              //
              // The IP-whitelist gate (EgressIpCallout) is NOT expressed
              // visually here. It used to dim the whole form to
              // Opacity 0.5 until the user acknowledged the gate, but
              // that washed out the SAME help text, setup instructions,
              // and Redirect URL box the user must READ while they go
              // claim/whitelist the IP in the broker's developer
              // portal — actively hiding the information they need
              // during the gated state.
              // (2026-05-28 user-reported: "all broker pages have a
              // white transparent layer" + "I can't see the redirect
              // URL".) The EgressIpCallout already communicates the
              // IP-whitelist requirement, and the backend rejects a
              // premature submit with an actionable message — both are
              // clearer signals than a faded screen.
              child: IgnorePointer(
                ignoring: _schemaOverridePending,
                child: BrokerCredentialForm(
                  broker: brokerName,
                  schemaOverride: _schemaOverride,
                  header: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: headerWidgets,
                  ),
                  encrypt: (fieldName, raw) async =>
                      BrokerCryptoService.instance.encryptCredential(raw),
                  onContinueToOauth: (collected) {
                    // For Zerodha (empty fields → collected is `{}`),
                    // seed the static apiKey from dotenv. ccxt-india's
                    // gen-access-token endpoint requires apiKey alongside
                    // requestToken.
                    final extras = Map<String, dynamic>.from(collected);
                    if (brokerName == BrokerName.zerodha) {
                      extras['apiKey'] ??= dotenv.env['ZERODHA_API_KEY'] ?? '';
                    }
                    setState(() {
                      _oauthExtraBody = extras;
                      _lastError = null;
                      _lastErrorCode = null;
                    });
                  },
                  onSuccess: _onSuccess,
                  onError: _onError,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
