enum BrokerAuthType { oauth, hybrid, credential }

class BrokerFieldConfig {
  final String label;
  final String key; // Used as the API body parameter key
  final bool isSecret;
  final String placeholder;

  const BrokerFieldConfig({
    required this.label,
    required this.key,
    this.isSecret = false,
    this.placeholder = '',
  });
}

class BrokerConfig {
  final String name;
  final String key;
  final String logoAsset;
  final BrokerAuthType authType;
  final List<BrokerFieldConfig> fields;
  final String? youtubeVideoId;
  final List<String> instructionSteps;
  final String? instructionNote;
  final List<String> instructionStepsKn;
  final String? instructionNoteKn;
  final String? redirectUrl;

  /// Broker name used in API calls (e.g., 'Kotak Neo' for model portfolio).
  /// Falls back to [name] if not specified.
  final String? _apiBrokerName;

  const BrokerConfig({
    required this.name,
    required this.key,
    required this.logoAsset,
    required this.authType,
    this.fields = const [],
    this.youtubeVideoId,
    this.instructionSteps = const [],
    this.instructionNote,
    this.instructionStepsKn = const [],
    this.instructionNoteKn,
    this.redirectUrl,
    String? apiBrokerName,
  }) : _apiBrokerName = apiBrokerName;

  /// The broker name to use in API calls (change_broker_model_pf, etc.)
  String get apiBrokerName => _apiBrokerName ?? name;

  String get iconLetter => name.isNotEmpty ? name[0] : '?';
}

class BrokerRegistry {
  static const List<BrokerConfig> brokers = [
    // ── Zerodha ─────────────────────────────────────────────────────────
    // Publisher login (pure OAuth) — uses company API key, no user credentials.
    BrokerConfig(
      name: 'Zerodha',
      key: 'zerodha',
      logoAsset: 'assets/images/brokers/zerodha.png',
      authType: BrokerAuthType.oauth,
      fields: [],
      instructionSteps: [],
    ),

    // ── Angel One ───────────────────────────────────────────────────────
    BrokerConfig(
      name: 'Angel One',
      key: 'angelone',
      logoAsset: 'assets/images/brokers/angelone.png',
      authType: BrokerAuthType.hybrid,
      redirectUrl: 'https://ccxtprod.alphaquark.in/angelone/callback',
      fields: [
        BrokerFieldConfig(label: 'API Key', key: 'apiKey', isSecret: true),
        BrokerFieldConfig(label: 'Client Code', key: 'clientCode'),
      ],
      instructionSteps: [
        'Open https://smartapi.angelone.in/ and sign in. Under My Apps, create or edit a Trading APIs app for your own Angel One account.',
        'Whitelist the static IP shown above in your SmartAPI app.',
        'Set the app Redirect URL to the exact URL in the box below, then save.',
        'Paste the app API Key and your Angel One Client Code here. Continue and sign in on the Angel One page to finish connecting.',
      ],
      instructionNote:
          'Use your own SmartAPI app. An API Secret is not required. Your Angel One PIN and OTP are entered only on the broker login page.',
    ),

    // ── Groww ───────────────────────────────────────────────────────────
    // Credential flow (ports Alphab2bapp 9f32937 + e833858 + 34379f6 +
    // 122c0cf; UI copy fix 2026-04-23 — see Alphab2bapp CHANGELOG 3.9.17).
    //
    // Groww deprecated partner OAuth in 2026-04. Current supported path
    // is user-created API Key + **Base32 TOTP seed** via Groww's
    // "Generate TOTP token" dialog on groww.in/trade-api/api-keys (NOT
    // the "Generate API Key & Secret" option).
    //
    // Groww's "Generate TOTP token" dialog shows TWO values:
    //   1. A field labelled "TOTP Token" at the top with a long
    //      JWT-style value (eyJraWQi…). DO NOT USE — it's a
    //      Groww-internal display token and fails Base32 validation.
    //   2. A ~32-char Base32 string (A-Z + 2-7, e.g.
    //      HYSRYAALJ3NPKVQH2K4VW4FQH4AKEENP) shown BELOW the QR code.
    //      This is the `secret=` param encoded in the otpauth URI and
    //      what we actually store.
    //
    // Backend stores the Base32 seed AES-256-CBC encrypted as
    // `totp_seed` (wire contract unchanged for backwards compat) and
    // mints a fresh access token each day at 6 AM IST via
    // /api/groww/refresh-token — pyotp.TOTP(seed).now() -> 6-digit
    // code -> POST /v1/token/api/access. No user action on daily
    // refresh. Requires per-customer IP whitelist (EgressIpCallout).
    BrokerConfig(
      name: 'Groww',
      key: 'groww',
      youtubeVideoId: 'Stba6JN-uMI',
      instructionStepsKn: [
        'https://groww.in/trade-api/api-keys ಅನ್ನು ಬ್ರೌಸರ್‌ನಲ್ಲಿ ತೆರೆಯಿರಿ ಮತ್ತು ಲಾಗಿನ್ ಆಗಿ.',
        'ಮೇಲಿನ ಬಲಭಾಗದಲ್ಲಿ, ಡ್ರಾಪ್‌ಡೌನ್ ತೆರೆಯಿರಿ ಮತ್ತು "Generate TOTP token" ಆಯ್ಕೆಮಾಡಿ ("Generate Access Token" ಅಲ್ಲ). ನಿಮಗೆ ಬೇಕಾದ ಎರಡೂ ಮೌಲ್ಯಗಳೊಂದಿಗೆ ಒಂದು ಡೈಲಾಗ್ ತೆರೆಯುತ್ತದೆ.',
        'ಆ ಡೈಲಾಗ್‌ನಿಂದ, ಎರಡು ಮೌಲ್ಯಗಳನ್ನು ಕಾಪಿ ಮಾಡಿ:\n  • ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ ಉದ್ದದ JWT (eyJraWQi… ನಿಂದ ಆರಂಭ) → ಕೆಳಗಿನ "TOTP Token" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ಅಂಟಿಸಿ.\n  • QR code ಕೆಳಗಿರುವ ~32-ಅಕ್ಷರಗಳ Base32 ಸ್ಟ್ರಿಂಗ್ (A–Z ಮತ್ತು 2–7 ಮಾತ್ರ) → ಕೆಳಗಿನ "TOTP QR Code" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ಅಂಟಿಸಿ.\nಎರಡನ್ನೂ ಒಮ್ಮೆ ಮಾತ್ರ ತೋರಿಸಲಾಗುತ್ತದೆ — ಡೈಲಾಗ್ ಮುಚ್ಚುವ ಮೊದಲು ಕಾಪಿ ಮಾಡಿ.',
        'ನಿಮ್ಮ ಮೀಸಲಾದ IP ಅನ್ನು Groww ನಲ್ಲಿ ವೈಟ್‌ಲಿಸ್ಟ್ ಮಾಡಿ. ಅದೇ ಪುಟದಲ್ಲಿ, "Update static IP" (ಮೇಲಿನ ಬಲಭಾಗ) ಕ್ಲಿಕ್ ಮಾಡಿ ಮತ್ತು ನಾವು ನೀಡುವ ಮೀಸಲಾದ static IP ಅನ್ನು ಅಂಟಿಸಿ (ಮೇಲೆ ತೋರಿಸಲಾಗಿದೆ). ವೈಟ್‌ಲಿಸ್ಟ್ ಮಾಡದ IP ನಿಂದ ಬರುವ ಪ್ರತಿ ಕರೆಯನ್ನೂ Groww ತಿರಸ್ಕರಿಸುತ್ತದೆ — "Groww rejected the credentials" ಎಂಬುದಕ್ಕೆ ಇದು ಅತ್ಯಂತ ಸಾಮಾನ್ಯ ಕಾರಣ.',
      ],
      instructionNoteKn:
          'ಎರಡೂ ಮೌಲ್ಯಗಳು ಒಂದೇ ಡೈಲಾಗ್‌ನಿಂದ ಬರುತ್ತವೆ — ಮೇಲ್ಭಾಗದ JWT → "TOTP Token", QR code ಕೆಳಗಿನ Base32 ಸೀಕ್ರೆಟ್ → "TOTP QR Code". AES-256 ಎನ್‌ಕ್ರಿಪ್ಟ್ ಆಗಿ ಸಂಗ್ರಹಿಸಲಾಗುತ್ತದೆ, ಮತ್ತೆ ಎಂದಿಗೂ ತೋರಿಸಲಾಗುವುದಿಲ್ಲ. Groww access token ಗಳು ಪ್ರತಿದಿನ ಬೆಳಿಗ್ಗೆ 6 AM IST ಗೆ ರೀಸೆಟ್ ಆಗುತ್ತವೆ; ಹೊಸ session ಪಡೆಯಲು ನಿಮ್ಮ ಕನೆಕ್ಟ್ ಆದ ಬ್ರೋಕರ್ ಕಾರ್ಡ್‌ನಲ್ಲಿರುವ Refresh ಕ್ರಿಯೆಯನ್ನು ಬಳಸಿ.',
      logoAsset: 'assets/images/brokers/groww.png',
      authType: BrokerAuthType.credential,
      fields: [
        // Wire key stays `apiKey` (matches /api/groww/update-key wire
        // contract in Alphab2bapp). UI label updated 2026-04-23 from
        // "API Key" → "TOTP Token" to match exactly
        // what Groww's "Generate TOTP token" dialog labels this field
        // — that JWT (eyJraWQi…) IS the Bearer token we send to Groww.
        BrokerFieldConfig(
          label: 'TOTP Token',
          key: 'apiKey',
          placeholder:
              "Paste the JWT (eyJraWQi…) from the TOP of Groww's dialog",
        ),
        // Wire key stays `totp_seed`. UI label "TOTP QR Code" names the
        // value exactly as it appears in Groww's UI — the Base32 string
        // shown BELOW the QR code on the same "Generate TOTP token" dialog.
        BrokerFieldConfig(
          label: 'TOTP QR Code',
          key: 'totp_seed',
          isSecret: true,
          placeholder:
              'Paste the ~32-char Base32 secret BELOW the QR (A–Z, 2–7)',
        ),
      ],
      instructionSteps: [
        'Open https://groww.in/trade-api/api-keys in a browser and log in.',
        'At the top right, open the dropdown and pick "Generate TOTP token" (NOT "Generate Access Token"). A dialog opens with both values you need.',
        'From that dialog, copy two values:\n  • The long JWT at the TOP (starts with eyJraWQi…) → paste into the "TOTP Token" field below.\n  • The ~32-character Base32 string BELOW the QR code (A–Z and 2–7 only) → paste into the "TOTP QR Code" field below.\nBoth are shown only once — copy before closing the dialog.',
        'Whitelist your dedicated IP on Groww. Still on the same page, click "Update static IP" (top right) and paste the dedicated static IP we issue you (shown above). Groww rejects every call from a non-whitelisted IP — this is the most common cause of "Groww rejected the credentials".',
      ],
      instructionNote:
          'Both values come from the same dialog — JWT at the top → "TOTP Token", Base32 secret below the QR → "TOTP QR Code". Stored AES-256 encrypted, never shown back. Groww access tokens reset daily at 6 AM IST; use the Refresh action on your connected broker card to mint a new session.',
    ),

    // ── Upstox ──────────────────────────────────────────────────────────
    BrokerConfig(
      name: 'Upstox',
      key: 'upstox',
      instructionStepsKn: [
        'https://shorturl.at/plWYJ ಗೆ ಭೇಟಿ ನೀಡಿ ಮತ್ತು ನಿಮ್ಮ ಫೋನ್ ನಂಬರ್ ಬಳಸಿ ಲಾಗಿನ್ ಆಗಿ. OTP ನಿಂದ ದೃಢೀಕರಿಸಿ.',
        'ನಿಮ್ಮ 6-ಅಂಕಿಯ PIN ನಮೂದಿಸಿ ಮತ್ತು ಮುಂದುವರಿಯಿರಿ.',
        '"New App" ಮೇಲೆ ಕ್ಲಿಕ್ ಮಾಡಿ ಮತ್ತು "App Name" ಕ್ಷೇತ್ರದಲ್ಲಿ ನಿಮ್ಮ ಇಷ್ಟದ ಯಾವುದೇ ಹೆಸರು ನಮೂದಿಸಿ.\n\nಮುಖ್ಯ: ಕೆಳಗಿನ ಹಸಿರು ಬಾಕ್ಸ್‌ನಿಂದ Redirect URL ಕಾಪಿ ಮಾಡಿ ಮತ್ತು ನಿಮ್ಮ Upstox ಆ್ಯಪ್‌ನಲ್ಲಿ "Redirect URL" ಆಗಿ ನಿಖರವಾಗಿ ಅಂಟಿಸಿ.\n\nPostback URL ಮತ್ತು Description ಅನ್ನು ಬಿಟ್ಟುಬಿಡಿ. Terms & Conditions ಅನ್ನು ಸ್ವೀಕರಿಸಿ ಮತ್ತು "Continue" ಮೇಲೆ ಕ್ಲಿಕ್ ಮಾಡಿ.',
        'ವಿವರಗಳನ್ನು ಪರಿಶೀಲಿಸಿ (ನಿಮ್ಮ ಬಳಿ 2 ಕ್ಕಿಂತ ಹೆಚ್ಚು ಆ್ಯಪ್‌ಗಳಿಲ್ಲ ಎಂದು ಖಚಿತಪಡಿಸಿಕೊಳ್ಳಿ) ಮತ್ತು "Confirm Plan" ಮೇಲೆ ಕ್ಲಿಕ್ ಮಾಡಿ. "Done" ಮೇಲೆ ಕ್ಲಿಕ್ ಮಾಡಿ.',
        'ಹೊಸದಾಗಿ ರಚಿಸಿದ ಆ್ಯಪ್ ಮೇಲೆ ಕ್ಲಿಕ್ ಮಾಡಿ, ನಿಮ್ಮ API Key ಮತ್ತು Secret Key ಕಾಪಿ ಮಾಡಿ, ಮತ್ತು ಅವುಗಳನ್ನು ಕೆಳಗೆ ನಮೂದಿಸಿ.',
      ],
      instructionNoteKn:
          'Redirect URL ನಿಖರವಾಗಿ ಹೊಂದಿಕೆಯಾಗಬೇಕು. ನಿಮಗೆ "Connection Failed" ಬಂದರೆ, ನಿಮ್ಮ Upstox ಆ್ಯಪ್‌ನಲ್ಲಿರುವ Redirect URL ಮೇಲೆ ತೋರಿಸಿರುವುದಕ್ಕೆ ಹೊಂದಿಕೆಯಾಗುತ್ತದೆಯೇ ಎಂದು ಪರಿಶೀಲಿಸಿ.\n\nIP Whitelist: ನಿಮ್ಮ ಮೀಸಲಾದ ಸ್ಟ್ಯಾಟಿಕ್ IP ಅನ್ನು (ಈ ಪರದೆಯ ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ "Dedicated IP required" ಪ್ಯಾನೆಲ್‌ನಿಂದ) ನಿಮ್ಮ Upstox ಆ್ಯಪ್ → "Allowed IPs" ನಲ್ಲಿ ಅಂಟಿಸಿ. IP ಅನ್ನು whitelist ಮಾಡದಿದ್ದರೆ Upstox "UDAPI1154 — static IP mismatch" ನೊಂದಿಗೆ ಆರ್ಡರ್‌ಗಳನ್ನು ತಿರಸ್ಕರಿಸುತ್ತದೆ.',
      logoAsset: 'assets/images/brokers/upstox.png',
      authType: BrokerAuthType.hybrid,
      youtubeVideoId: 'qYgpZTYYdyk',
      fields: [
        BrokerFieldConfig(
          label: 'API Key',
          key: 'apiKey',
          placeholder: 'Enter API key',
        ),
        BrokerFieldConfig(
          label: 'Secret Key',
          key: 'secretKey',
          isSecret: true,
          placeholder: 'Enter secret key',
        ),
      ],
      instructionSteps: [
        'Visit https://shorturl.at/plWYJ and log in using your phone number. Verify with OTP.',
        'Enter your 6-digit PIN and continue.',
        'Click "New App" and enter any name of your choice in the "App Name" field.\n\n'
            'IMPORTANT: Copy the Redirect URL from the green box below and paste it exactly as the "Redirect URL" in your Upstox app.\n\n'
            'Skip Postback URL and Description. Accept the Terms & Conditions and click "Continue".',
        'Review details (make sure you don\'t have more than 2 apps) and click "Confirm Plan". Click "Done".',
        'Click on the newly created app, copy your API and Secret Key, and enter them below.',
      ],
      instructionNote:
          'The Redirect URL must match exactly. If you get "Connection Failed", verify the Redirect URL in your Upstox app matches the one shown above.\n\n'
          'IP Whitelist: Paste your dedicated static IP (from the "Dedicated IP required" panel at the top of this screen) into your Upstox app → "Allowed IPs". Upstox rejects orders with "UDAPI1154 — static IP mismatch" if the IP is not whitelisted.',
    ),

    // ── ICICI Direct ────────────────────────────────────────────────────
    BrokerConfig(
      name: 'ICICI Direct',
      key: 'icicidirect',
      instructionStepsKn: [
        'https://api.icicidirect.com/apiuser/home ಗೆ ಭೇಟಿ ನೀಡಿ ಮತ್ತು ನಿಮ್ಮ username ಹಾಗೂ password ಬಳಸಿ ಲಾಗಿನ್ ಆಗಿ. OTP ಮೂಲಕ ಪರಿಶೀಲಿಸಿ.',
        '"Register an App" ಕ್ಲಿಕ್ ಮಾಡಿ ಮತ್ತು "App Name" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ನಿಮಗೆ ಇಷ್ಟವಾದ ಯಾವುದೇ ಹೆಸರನ್ನು ನಮೂದಿಸಿ.',
        'Breeze ನ "IP Whitelist" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ನಿಮ್ಮ dedicated static IP ಅನ್ನು ಅಂಟಿಸಿ. ಇದನ್ನು ಈ ಸ್ಕ್ರೀನ್‌ನ ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ "Dedicated IP required" ಪ್ಯಾನಲ್‌ನಿಂದ ಪಡೆಯಿರಿ — ಇನ್ನೂ ಮಾಡಿಲ್ಲದಿದ್ದರೆ "Claim dedicated IP" ಟ್ಯಾಪ್ ಮಾಡಿ, ನಂತರ ಅಲ್ಲಿ ತೋರಿಸಿರುವ IP ಅನ್ನು ಕಾಪಿ ಮಾಡಿ.',
        'Breeze ನ "Redirect URL" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ಕೆಳಗಿನ ಹಸಿರು ಬಾಕ್ಸ್‌ನಿಂದ Redirect URL ಅನ್ನು ಅಂಟಿಸಿ, ನಂತರ "Submit" ಕ್ಲಿಕ್ ಮಾಡಿ.',
        '"View Apps" ಟ್ಯಾಬ್ ತೆರೆಯಿರಿ, ನಿಮ್ಮ API Key ಮತ್ತು Secret Key ಕಾಪಿ ಮಾಡಿ, ಮತ್ತು ಕೆಳಗಿನ ಫೀಲ್ಡ್‌ಗಳಲ್ಲಿ ನಮೂದಿಸಿ.',
      ],
      instructionNoteKn:
          'IP Whitelist: ICICI Breeze whitelist ಆಗದ ಯಾವುದೇ IP ಯಿಂದ ಬರುವ ಪ್ರತಿ ಆರ್ಡರ್ ಅನ್ನೂ ತಿರಸ್ಕರಿಸುತ್ತದೆ. ಈ ಸ್ಕ್ರೀನ್‌ನ ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ "Dedicated IP required" ಪ್ಯಾನಲ್‌ನಿಂದ ಪಡೆದ IP ಅನ್ನು ನಿಮ್ಮ Breeze ಆ್ಯಪ್‌ನ "IP Whitelist" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ಅಂಟಿಸಿರುವುದನ್ನು ಖಚಿತಪಡಿಸಿಕೊಳ್ಳಿ.\n\nRedirect URL: ಇದು ನಿಖರವಾಗಿ ಹೊಂದಿಕೆಯಾಗಬೇಕು. "Connection Failed" ಬಂದರೆ, ನಿಮ್ಮ Breeze ಆ್ಯಪ್‌ನಲ್ಲಿರುವ Redirect URL ಕೆಳಗಿನ ಹಸಿರು ಬಾಕ್ಸ್‌ಗೆ ಹೊಂದಿಕೆಯಾಗುತ್ತದೆಯೇ ಎಂದು ಪರಿಶೀಲಿಸಿ.',
      logoAsset: 'assets/images/brokers/icici.png',
      authType: BrokerAuthType.hybrid,
      youtubeVideoId: 'PFiVLkdIhk8',
      fields: [
        BrokerFieldConfig(
          label: 'API Key',
          key: 'apiKey',
          placeholder: 'Enter API key',
        ),
        BrokerFieldConfig(
          label: 'Secret Key',
          key: 'secretKey',
          isSecret: true,
          placeholder: 'Enter secret key',
        ),
      ],
      instructionSteps: [
        'Visit https://api.icicidirect.com/apiuser/home and log in with your username and password. Verify with OTP.',
        'Click "Register an App" and enter any name of your choice in the "App Name" field.',
        'In the Breeze "IP Whitelist" field, paste your dedicated static IP. Get it from the "Dedicated IP required" panel at the top of this screen — tap "Claim dedicated IP" if you haven\'t already, then copy the IP shown there.',
        'In the Breeze "Redirect URL" field, paste the Redirect URL from the green box below, then click "Submit".',
        'Open the "View Apps" tab, copy your API Key and Secret Key, and enter them in the fields below.',
      ],
      instructionNote:
          'IP Whitelist: ICICI Breeze rejects every order from a non-whitelisted IP. Make sure the IP from the "Dedicated IP required" panel at the top of this screen is pasted into your Breeze app\'s "IP Whitelist" field.\n\n'
          'Redirect URL: It must match exactly. If you get "Connection Failed", check that the Redirect URL in your Breeze app matches the green box below.',
    ),

    // ── Hdfc Securities ─────────────────────────────────────────────────
    BrokerConfig(
      name: 'Hdfc Securities',
      key: 'hdfc',
      instructionStepsKn: [
        'https://developer.hdfcsky.com/ ಗೆ ಹೋಗಿ.',
        'ನಿಮ್ಮ ID, password ಮತ್ತು OTP ನಿಂದ ಲಾಗಿನ್ ಆಗಿ.',
        'Risk Disclosure ಸ್ವೀಕರಿಸಿ.',
        'ಹೊಸ app ರಚಿಸಲು "Create" ಕ್ಲಿಕ್ ಮಾಡಿ. App name, Redirect URL (ಕೆಳಗೆ ತೋರಿಸಲಾಗಿದೆ) ಮತ್ತು description ನಮೂದಿಸಿ. ನಂತರ "Create" ಕ್ಲಿಕ್ ಮಾಡಿ.',
        'API ಮತ್ತು Secret Key ಕಾಪಿ ಮಾಡಿ, ಕೆಳಗೆ ಅಂಟಿಸಿ.',
      ],
      instructionNoteKn:
          'IP Whitelist: ನಿಮ್ಮ dedicated static IP (ಈ ಸ್ಕ್ರೀನ್‌ನ ಮೇಲ್ಭಾಗದ "Dedicated IP required" ಪ್ಯಾನೆಲ್‌ನಿಂದ) ಅನ್ನು InvestRight API app → "Allowed IPs" ಫೀಲ್ಡ್‌ನಲ್ಲಿ ಅಂಟಿಸಿ. Whitelist ಆಗದ IP ಗಳಿಂದ ಬರುವ orders ಅನ್ನು HDFC ತಿರಸ್ಕರಿಸುತ್ತದೆ.',
      logoAsset: 'assets/images/brokers/hdfc.png',
      authType: BrokerAuthType.hybrid,
      youtubeVideoId: 'gNp76J0i45A',
      fields: [
        BrokerFieldConfig(
          label: 'API Key',
          key: 'apiKey',
          placeholder: 'Enter API key',
        ),
        BrokerFieldConfig(
          label: 'Secret Key',
          key: 'secretKey',
          isSecret: true,
          placeholder: 'Enter secret key',
        ),
      ],
      instructionSteps: [
        'Go to https://developer.hdfcsky.com/',
        'Log in with your ID, password, and OTP.',
        'Accept the Risk Disclosure.',
        'Click "Create" to make a new app. Enter app name, Redirect URL (shown below), and description. Then click "Create".',
        'Copy the API and Secret Key, and paste them below.',
      ],
      instructionNote:
          'IP Whitelist: Paste your dedicated static IP (from the "Dedicated IP required" panel at the top of this screen) into the InvestRight API app → "Allowed IPs" field. HDFC rejects orders from non-whitelisted IPs.',
    ),

    // ── Fyers ───────────────────────────────────────────────────────────
    BrokerConfig(
      name: 'Fyers',
      key: 'fyers',
      instructionStepsKn: [
        'ಹೊಸ Fyers API Dashboard ಅನ್ನು https://fyers.in/web/api-dashboard/user-apps ನಲ್ಲಿ ತೆರೆಯಿರಿ (ಹಳೆಯ myapi.fyers.in dashboard static-IP whitelist ಅನ್ನು ಬೆಂಬಲಿಸುವುದಿಲ್ಲ — ಹೊಸದನ್ನು ಬಳಸಿ).',
        'ನಿಮ್ಮ phone number, TOTP, ಮತ್ತು 4-ಅಂಕಿಯ PIN ಬಳಸಿ ಲಾಗಿನ್ ಆಗಿ.',
        'ಹೊಸ app ರಚಿಸಿ:\n  - "Create App" ಕ್ಲಿಕ್ ಮಾಡಿ\n  - Redirect URL ಹೊಂದಿಸಿ (ಕೆಳಗೆ ತೋರಿಸಲಾಗಿದೆ)\n  - ⚠️ "Order Placement" permission ಅನ್ನು ಕಡ್ಡಾಯವಾಗಿ ಗುರುತಿಸಿ — ಇಲ್ಲದಿದ್ದರೆ Fyers ಪ್ರತಿ basket order ಅನ್ನು "algo orders are not allowed for this app" ಎಂದು ತಿರಸ್ಕರಿಸುತ್ತದೆ. ಈ checkbox ಪೂರ್ವನಿಯೋಜಿತವಾಗಿ OFF ಆಗಿರುತ್ತದೆ.\n  - ನಿಮಗೆ ಬೇಕಾದ ಎಲ್ಲಾ ಇತರ permissions ಅನ್ನು (Holdings, Funds, Orders read, ಇತ್ಯಾದಿ) ಗುರುತಿಸಿ ಮತ್ತು API Usage Terms ಅನ್ನು ಒಪ್ಪಿಕೊಳ್ಳಿ',
        'ಹೊಸದಾಗಿ ರಚಿಸಿದ app ನಿಂದ App ID ಮತ್ತು Secret ID ಕಾಪಿ ಮಾಡಿ.',
        'ಕನೆಕ್ಟ್ ಆಗಲು ಕೆಳಗೆ credentials ಅಂಟಿಸಿ.',
      ],
      instructionNoteKn:
          'IP Whitelist: ಈ ಪರದೆಯ ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ "Dedicated IP required" panel ನಿಂದ ನಿಮ್ಮ ಮೀಸಲಾದ static IP ಅನ್ನು Fyers API Dashboard → App Details → "Allowed IPs" ನಲ್ಲಿ ಅಂಟಿಸಿ. whitelist ಆಗದ IP ಗಳಿಂದ ಬರುವ orders ಅನ್ನು Fyers ತಿರಸ್ಕರಿಸುತ್ತದೆ.\n\nನೀವು create ಮಾಡುವಾಗ "Order Placement" ಅನ್ನು ಗುರುತಿಸಲು ಮರೆತಿದ್ದರೆ ಮತ್ತು ಈಗ ಪ್ರತಿ order ನಲ್ಲಿ "algo orders are not allowed for this app" ಎಂದು ಕಾಣಿಸುತ್ತಿದ್ದರೆ, https://fyers.in/web/api-dashboard/user-apps ಗೆ ಹಿಂತಿರುಗಿ → ನಿಮ್ಮ app ಕ್ಲಿಕ್ ಮಾಡಿ → "Edit" → Order Placement permission ಗುರುತಿಸಿ → Save ಮಾಡಿ. app ಅನ್ನು ಅಳಿಸಿ ಮರುಸೃಷ್ಟಿಸುವ ಅಥವಾ ನಿಮ್ಮ keys ಅನ್ನು ಮತ್ತೆ ಅಂಟಿಸುವ ಅಗತ್ಯವಿಲ್ಲ.',
      logoAsset: 'assets/images/brokers/fyers.png',
      authType: BrokerAuthType.hybrid,
      youtubeVideoId: 'TdadXSWAxeY',
      fields: [
        BrokerFieldConfig(
          label: 'App ID',
          key: 'clientCode',
          placeholder: 'Enter App ID',
        ),
        BrokerFieldConfig(
          label: 'Secret ID',
          key: 'secretKey',
          isSecret: true,
          placeholder: 'Enter Secret ID',
        ),
      ],
      instructionSteps: [
        'Visit the new Fyers API Dashboard at https://fyers.in/web/api-dashboard/user-apps (the legacy myapi.fyers.in dashboard does NOT support static-IP whitelist — use the new one).',
        'Log in using your phone number, TOTP, and 4-digit PIN.',
        'Create a new app:\n'
            '  - Click "Create App"\n'
            '  - Set Redirect URL (shown below)\n'
            '  - ⚠️ MUST tick "Order Placement" permission — without it Fyers rejects every basket order with "algo orders are not allowed for this app". The checkbox is OFF by default.\n'
            '  - Tick all other permissions you want (Holdings, Funds, Orders read, etc.) and accept the API Usage Terms',
        'Copy App ID and Secret ID from the newly created app.',
        'Paste credentials below to connect.',
      ],
      instructionNote:
          'IP Whitelist: Paste your dedicated static IP (from the "Dedicated IP required" panel at the top of this screen) into the Fyers API Dashboard → App Details → "Allowed IPs". Fyers rejects orders from non-whitelisted IPs.\n\n'
          'If you forgot to tick "Order Placement" at create-time and now see "algo orders are not allowed for this app" on every order, go back to https://fyers.in/web/api-dashboard/user-apps → click your app → "Edit" → tick the Order Placement permission → Save. No need to delete and recreate the app or re-paste your keys.',
    ),

    // ── Motilal Oswal ───────────────────────────────────────────────────
    BrokerConfig(
      name: 'Motilal Oswal',
      key: 'motilal',
      instructionStepsKn: [
        'https://www.motilaloswal.com ಗೆ ಭೇಟಿ ನೀಡಿ',
        'Login: "Customer Login" ಕ್ಲಿಕ್ ಮಾಡಿ → ಲಾಗಿನ್ ಆಗಲು "Older Version" ಆಯ್ಕೆ ಮಾಡಿ.',
        'Client Code ಪಡೆಯಿರಿ: ನಿಮ್ಮ Client Code ಹುಡುಕಲು ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ Profile Icon ಕ್ಲಿಕ್ ಮಾಡಿ.',
        'Trading API ಗೆ ಹೋಗಿ: hamburger menu (☰) ಕ್ಲಿಕ್ ಮಾಡಿ → "Trading API".',
        'API Key ರಚಿಸಿ:\n  - "Create an API Key" ಕ್ಲಿಕ್ ಮಾಡಿ\n  - Redirect URL ಹೊಂದಿಸಿ: https://ccxtprod.alphaquark.in/motilal-oswal/callback\n  - "Create" ಕ್ಲಿಕ್ ಮಾಡಿ',
        'ನಿಮ್ಮ API Key ಮತ್ತು Client Code ನಕಲಿಸಿ, ಅವುಗಳನ್ನು ಕೆಳಗೆ ಅಂಟಿಸಿ.',
      ],
      instructionNoteKn:
          'IP Whitelist: Motilal IPv4-only ಆಗಿದೆ — ಈ ಪರದೆಯ ಮೇಲ್ಭಾಗದಲ್ಲಿರುವ "Dedicated IP required" ಪ್ಯಾನೆಲ್‌ನಲ್ಲಿ ತೋರಿಸಿರುವ server IPv4 (ಅಥವಾ ಹಂಚಿಕೆಯ 72.61.251.253) ಅನ್ನು API Key settings ಪುಟ → "Allowed IPs" ಫೀಲ್ಡ್‌ಗೆ ಅಂಟಿಸಿ. whitelist ಮಾಡದ IP ಯಿಂದ ಬರುವ ಪ್ರತಿಯೊಂದು ಆರ್ಡರ್ ಅನ್ನು Motilal ತಿರಸ್ಕರಿಸುತ್ತದೆ.',
      logoAsset: 'assets/images/brokers/motilal.png',
      authType: BrokerAuthType.hybrid,
      youtubeVideoId: 'gGKedxU-sQ0',
      redirectUrl: 'https://ccxtprod.alphaquark.in/motilal-oswal/callback',
      fields: [
        BrokerFieldConfig(
          label: 'Client Code',
          key: 'clientCode',
          placeholder: 'Enter client code',
        ),
        BrokerFieldConfig(
          label: 'API Key',
          key: 'apiKey',
          placeholder: 'Enter API key',
        ),
      ],
      instructionSteps: [
        'Visit https://www.motilaloswal.com',
        'Login: Click "Customer Login" → Select "Older Version" to log in.',
        'Get Client Code: Click the Profile Icon at the top to find your Client Code.',
        'Navigate to Trading API: Click hamburger menu (☰) → "Trading API".',
        'Create API Key:\n'
            '  - Click "Create an API Key"\n'
            '  - Set Redirect URL: https://ccxtprod.alphaquark.in/motilal-oswal/callback\n'
            '  - Click "Create"',
        'Copy your API Key and Client Code, and paste them below.',
      ],
      instructionNote:
          'IP Whitelist: Motilal is IPv4-only — paste the server IPv4 shown in the "Dedicated IP required" panel at the top of this screen (or the shared 72.61.251.253) into the API Key settings page → "Allowed IPs" field. Motilal rejects every order from a non-whitelisted IP.',
    ),

    // ── Dhan ────────────────────────────────────────────────────────────
    // Partner OAuth via CCXT — matching web's getDhanLoginUrl() in brokerAuth.js.
    // Previously credential-based (user manually entered Client ID + Access Token),
    // but Dhan's API rejects requests from non-whitelisted IPs. Partner OAuth
    // generates tokens pre-authorized for the server IP.
    BrokerConfig(
      name: 'Dhan',
      key: 'dhan',
      logoAsset: 'assets/images/brokers/dhan.png',
      authType: BrokerAuthType.oauth,
      fields: [],
      instructionSteps: [],
    ),

    // ── AliceBlue ───────────────────────────────────────────────────────
    // Matching prod: OAuth redirect to ant.aliceblueonline.com (not credential form)
    BrokerConfig(
      name: 'AliceBlue',
      key: 'aliceblue',
      logoAsset: 'assets/images/brokers/aliceblue.png',
      authType: BrokerAuthType.oauth,
    ),

    // ── Kotak ───────────────────────────────────────────────────────────
    BrokerConfig(
      name: 'Kotak',
      apiBrokerName: 'Kotak Neo',
      key: 'kotak',
      youtubeVideoId: 'J15Z4dP19o8',
      instructionStepsKn: [
        'ಹಂತ 1 — ನಿಮ್ಮ API Access Token ಪಡೆಯಿರಿ:\n  - Kotak NEO ಆ್ಯಪ್ ಅಥವಾ ವೆಬ್ ಪೋರ್ಟಲ್ ತೆರೆದು ಇಲ್ಲಿಗೆ ಹೋಗಿ: More → TradeAPI → API Dashboard\n  - "Create Application" ಕ್ಲಿಕ್ ಮಾಡಿ ಮತ್ತು ರಚನೆಯ ನಂತರ ತೋರಿಸಲಾದ token ಅನ್ನು ಕಾಪಿ ಮಾಡಿ\n  - ಈ token ಅನ್ನು ಸುರಕ್ಷಿತವಾಗಿ ಉಳಿಸಿಕೊಳ್ಳಿ — Step 4 ರಲ್ಲಿ ಇದು ನಿಮಗೆ ಬೇಕಾಗುತ್ತದೆ\n  - token UUID ರೂಪದಲ್ಲಿರುತ್ತದೆ, ಉದಾ. ec6a746c-e44b-455e-abf2-c13352b2fc45',
        'ಹಂತ 2 — TOTP Authentication ನೋಂದಾಯಿಸಿ (ಒಂದು-ಬಾರಿ ಸೆಟಪ್):\n  - ಅದೇ API Dashboard ನಲ್ಲಿ "TOTP Registration" ಕ್ಲಿಕ್ ಮಾಡಿ (ಅಥವಾ http://bit.ly/4h4LByx ಗೆ ಹೋಗಿ)\n  - ನಿಮಗೆ ಕಳುಹಿಸಲಾದ OTP ನಿಂದ ನಿಮ್ಮ ಮೊಬೈಲ್ ನಂಬರ್ ಅನ್ನು ಪರಿಶೀಲಿಸಿ\n  - Google Authenticator ಅಥವಾ Microsoft Authenticator ಡೌನ್‌ಲೋಡ್ ಮಾಡಿ, QR ಕೋಡ್ ಸ್ಕ್ಯಾನ್ ಮಾಡಿ, ಮತ್ತು ದೃಢೀಕರಿಸಲು 6-ಅಂಕಿಯ TOTP ಕೋಡ್ ನಮೂದಿಸಿ\n  - "Invalid TOTP" ಕಂಡುಬಂದರೆ: ಫೋನ್ Settings → Date & Time → "Set Automatically" ಸಕ್ರಿಯಗೊಳಿಸಿ',
        'ಹಂತ 3 — ನಿಮ್ಮ UCC ಮತ್ತು MPIN ಹುಡುಕಿ:\n  - UCC: NEO ಆ್ಯಪ್/ವೆಬ್ → Profile ವಿಭಾಗ → "Client Code" (5 ಅಕ್ಷರಗಳು, ಉದಾ. AB123)\n  - MPIN: ನಿಮ್ಮ 6-ಅಂಕಿಯ ಟ್ರೇಡಿಂಗ್ PIN. ಮರುಹೊಂದಿಸಲು: NEO ಆ್ಯಪ್ → Profile → Settings → Change MPIN',
        'ಹಂತ 4 — ಕೆಳಗಿನ ವಿವರಗಳನ್ನು ನಮೂದಿಸಿ: API Access Token, UCC, Mobile Number, MPIN, ಮತ್ತು ಪ್ರಸ್ತುತ TOTP.',
      ],
      instructionNoteKn:
          'ಪರಿಶೀಲನೆ: Mobile 10 ಅಂಕಿಗಳಿರಬೇಕು. M-PIN ಮತ್ತು TOTP ತಲಾ 6 ಅಂಕಿಗಳಿರಬೇಕು.',
      logoAsset: 'assets/images/brokers/kotak.png',
      authType: BrokerAuthType.credential,
      fields: [
        BrokerFieldConfig(
          label: 'Unique Client Code',
          key: 'ucc',
          placeholder: 'Enter your UCC Code',
        ),
        BrokerFieldConfig(
          label: 'API Access Token',
          key: 'apiKey',
          isSecret: true,
          placeholder: 'e.g. ec6a746c-e44b-455e-abf2-c13352b2fc45',
        ),
        BrokerFieldConfig(
          label: 'Mobile Number',
          key: 'mobileNumber',
          placeholder: 'Enter 10-digit mobile number',
        ),
        BrokerFieldConfig(
          label: 'M-PIN',
          key: 'mpin',
          isSecret: true,
          placeholder: 'Enter 6-digit M-PIN',
        ),
        BrokerFieldConfig(
          label: 'TOTP',
          key: 'totp',
          placeholder: 'Enter 6-digit TOTP',
        ),
      ],
      instructionSteps: [
        'Step 1 — Get Your API Access Token:\n'
            '  - Open the Kotak NEO app or web portal and navigate to: More → TradeAPI → API Dashboard\n'
            '  - Click "Create Application" and copy the token shown after creation\n'
            '  - Save this token securely — you will need it in Step 4\n'
            '  - The token is in UUID format, e.g. ec6a746c-e44b-455e-abf2-c13352b2fc45',
        'Step 2 — Register TOTP Authentication (one-time setup):\n'
            '  - In the same API Dashboard, click "TOTP Registration" (or go to http://bit.ly/4h4LByx)\n'
            '  - Verify your mobile number with the OTP sent to you\n'
            '  - Download Google Authenticator or Microsoft Authenticator, scan the QR code, and enter the 6-digit TOTP code to confirm\n'
            '  - If you see "Invalid TOTP": go to phone Settings → Date & Time → enable "Set Automatically"',
        'Step 3 — Find Your UCC and MPIN:\n'
            '  - UCC: In NEO app/web → Profile section → "Client Code" (5 characters, e.g. AB123)\n'
            '  - MPIN: Your 6-digit trading PIN. To reset: NEO app → Profile → Settings → Change MPIN',
        'Step 4 — Enter the credentials below: API Access Token, UCC, Mobile Number, MPIN, and current TOTP.',
      ],
      instructionNote:
          'Validation: Mobile must be 10 digits. M-PIN and TOTP must be 6 digits each.',
    ),

    // ── Axis Securities ────────────────────────────────────────────────
    // SSO-based OAuth: POST axis/login-url → browser redirect → ssoId callback.
    // Matches prod AxisConnection.js + connectBroker.js Axis SSO flow.
    BrokerConfig(
      name: 'Axis Securities',
      key: 'axis',
      logoAsset: 'assets/images/brokers/axis.png',
      authType: BrokerAuthType.oauth,
      fields: [],
      instructionSteps: [],
    ),
  ];

  static BrokerConfig? getByKey(String key) {
    final lowerKey = key.toLowerCase().replaceAll(' ', '');
    try {
      return brokers.firstWhere(
        (b) =>
            b.key == lowerKey ||
            b.name.toLowerCase().replaceAll(' ', '') == lowerKey,
      );
    } catch (_) {
      return null;
    }
  }

  static BrokerConfig? getByName(String name) {
    try {
      return brokers.firstWhere(
        (b) => b.name.toLowerCase() == name.toLowerCase(),
      );
    } catch (_) {
      return null;
    }
  }
}
