/// Central feature-flag configuration.
///
/// To switch the advisory "portfolio" card between Smallcase and Model Portfolios:
///   - Set [advisoryMode] to [AdvisoryPortfolioMode.smallcase]   → shows Smallcase card
///   - Set [advisoryMode] to [AdvisoryPortfolioMode.modelPortfolio] → shows Model Portfolios card
enum AdvisoryPortfolioMode { smallcase, modelPortfolio }

/// Controls which login UI is shown on WelcomeScreen.
///   - [phone]:  Phone number + OTP only. OTP is always required.
///   - [social]: Google + Email/Password (+ Apple on iOS). No direct phone input.
enum LoginMode { phone, social }

class AppConfig {
  // ── Login mode ────────────────────────────────────────────────────────────
  /// Set to [LoginMode.phone] for phone-only login (OTP always enforced).
  /// Set to [LoginMode.social] for Google/Email login (OTP decided by server).
  static const LoginMode loginMode = LoginMode.social;

  // ── Advisory tab third card ──────────────────────────────────────────────
  static const AdvisoryPortfolioMode advisoryMode =
      AdvisoryPortfolioMode.modelPortfolio;

  /// Smallcase gateway URL used when [advisoryMode] == [AdvisoryPortfolioMode.smallcase]
  static const String smallcaseUrl = 'https://tidiwealth.smallcase.com/';

  // ── In-app update prompt ─────────────────────────────────────────────────
  /// When true the update sheet cannot be dismissed (mandatory update).

  /// When false the user can tap "Maybe Later" to skip.
  static const bool forceUpdate = false;
}
