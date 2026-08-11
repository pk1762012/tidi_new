import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/broker_config.dart';
import '../service/AqApiService.dart';
import 'LinkifiedText.dart';

/// Per-broker instructional content — video tutorial, a numbered
/// step "stepper", a copyable Redirect URL box, and an IP-whitelist
/// note. Optionally bilingual (English / Kannada) via an inline toggle.
///
/// Driven entirely by [BrokerConfig]'s `youtubeVideoId`,
/// `instructionSteps` / `instructionStepsKn`, and `instructionNote` /
/// `instructionNoteKn` fields. Renders nothing when none of those are
/// populated, so it's safe to drop into any broker-connect page.
///
/// Theming: the stepper accent, card chrome and toggle all read from
/// `Theme.of(context).colorScheme` so the widget inherits the host
/// app's own brand (Tidi is monochrome — black primary), NOT a
/// hard-coded AlphaQuark green. Light/dark are handled automatically.
///
/// History:
/// - 2026-05-01 user-reported: tidi's `Phase3SdkConnectScreen` shipped
///   with no setup instructions. Extracted the legacy inline content
///   into this shared widget so both legacy `BrokerCredentialPage` and
///   the SDK-primary path use the SAME source of truth (`BrokerConfig`).
/// - 2026-06-21 green-stepper rebuild: themed (colorScheme-driven, no
///   hard-coded blue/green), polished numbered stepper, and an EN/KN
///   language toggle for the guide (Kannada strings live on
///   `BrokerConfig.instructionStepsKn` / `instructionNoteKn`; falls
///   back to English when a broker has no Kannada copy).
class BrokerHelpSection extends StatefulWidget {
  final BrokerConfig brokerConfig;

  /// Initial expanded state of the "Setup Instructions" accordion.
  /// Defaults to false (collapsed), matching the legacy
  /// BrokerCredentialPage UX where the user opts in to read steps.
  final bool initiallyExpanded;

  const BrokerHelpSection({
    super.key,
    required this.brokerConfig,
    this.initiallyExpanded = false,
  });

  @override
  State<BrokerHelpSection> createState() => _BrokerHelpSectionState();
}

class _BrokerHelpSectionState extends State<BrokerHelpSection> {
  late bool _instructionsExpanded;

  /// Guide language: 'en' or 'kn'. Remembered for the app session so the
  /// choice sticks as the user moves between broker pages.
  static String _lang = 'en';

  @override
  void initState() {
    super.initState();
    _instructionsExpanded = widget.initiallyExpanded;
  }

  // ── localization helpers ────────────────────────────────────────────
  /// Whether this broker ships any Kannada copy (gates the toggle).
  bool get _hasKn =>
      widget.brokerConfig.instructionStepsKn.isNotEmpty ||
      widget.brokerConfig.instructionNoteKn != null;

  /// Active language, coerced to 'en' when no Kannada copy exists.
  String get _active => (_lang == 'kn' && _hasKn) ? 'kn' : 'en';

  /// Pick an English/Kannada UI string for the chrome labels.
  String _t(String en, String kn) => _active == 'kn' ? kn : en;

  List<String> get _steps {
    if (_active == 'kn' && widget.brokerConfig.instructionStepsKn.isNotEmpty) {
      return widget.brokerConfig.instructionStepsKn;
    }
    return widget.brokerConfig.instructionSteps;
  }

  String? get _note {
    if (_active == 'kn' && widget.brokerConfig.instructionNoteKn != null) {
      return widget.brokerConfig.instructionNoteKn;
    }
    return widget.brokerConfig.instructionNote;
  }

  Future<void> _openYouTubeVideo() async {
    final videoId = widget.brokerConfig.youtubeVideoId;
    if (videoId == null) return;
    final uri = Uri.parse('https://www.youtube.com/watch?v=$videoId');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasVideo = widget.brokerConfig.youtubeVideoId != null;
    final hasSteps = _steps.isNotEmpty;
    final hasNote = _note != null;
    // Hybrid brokers (Upstox / ICICI / HDFC / …) ask the user to paste a
    // Redirect URL into the broker's developer portal. The setup steps
    // reference "the box below" — this is that box.
    final hasRedirectUrl =
        widget.brokerConfig.authType == BrokerAuthType.hybrid;

    if (!hasVideo && !hasSteps && !hasNote && !hasRedirectUrl) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasKn) ...[_buildLangToggle(cs), const SizedBox(height: 12)],
        if (hasVideo) _buildVideoCard(cs),
        if (hasSteps) ...[
          if (hasVideo) const SizedBox(height: 12),
          _buildInstructionsCard(cs),
        ],
        if (hasNote) ...[
          if (hasVideo || hasSteps) const SizedBox(height: 12),
          _buildNoteCard(cs),
        ],
        if (hasRedirectUrl) ...[
          if (hasVideo || hasSteps || hasNote) const SizedBox(height: 12),
          _buildRedirectUrlCard(context, cs),
        ],
      ],
    );
  }

  // ── EN / KN toggle ──────────────────────────────────────────────────
  Widget _buildLangToggle(ColorScheme cs) {
    Widget seg(String code, String label) {
      final selected = _active == code;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _lang = code),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? cs.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected
                    ? cs.onPrimary
                    : cs.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        Icon(
          Icons.translate,
          size: 16,
          color: cs.onSurface.withValues(alpha: 0.55),
        ),
        const SizedBox(width: 8),
        Text(
          _t('Guide language', 'ಮಾರ್ಗದರ್ಶಿ ಭಾಷೆ'),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: cs.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: cs.onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: cs.outline.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                seg('en', 'EN'),
                const SizedBox(width: 3),
                seg('kn', 'ಕನ್ನಡ'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── video tutorial card ─────────────────────────────────────────────
  Widget _buildVideoCard(ColorScheme cs) {
    final videoId = widget.brokerConfig.youtubeVideoId!;
    return GestureDetector(
      onTap: _openYouTubeVideo,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outline.withValues(alpha: 0.6)),
          color: _cardFill(cs),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Image.network(
                    'https://img.youtube.com/vi/$videoId/mqdefault.jpg',
                    width: double.infinity,
                    height: 160,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 160,
                      color: cs.onSurface.withValues(alpha: 0.06),
                      child: Center(
                        child: Icon(
                          Icons.play_circle_outline,
                          size: 48,
                          color: cs.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                  ),
                  // YouTube-convention red play button (kept red on purpose
                  // — universally read as "play video").
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF0000).withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              child: Row(
                children: [
                  Icon(
                    Icons.play_circle_filled,
                    size: 18,
                    color: cs.onSurface.withValues(alpha: 0.75),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t('Watch setup tutorial', 'ಸೆಟಪ್ ಟ್ಯುಟೋರಿಯಲ್ ವೀಕ್ಷಿಸಿ'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.open_in_new,
                    size: 16,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── numbered stepper ────────────────────────────────────────────────
  Widget _buildInstructionsCard(ColorScheme cs) {
    final steps = _steps;
    return Container(
      decoration: BoxDecoration(
        color: _cardFill(cs),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            onTap: () =>
                setState(() => _instructionsExpanded = !_instructionsExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.list_alt, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t('Setup instructions', 'ಸೆಟಪ್ ಸೂಚನೆಗಳು'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${steps.length} ${_t('steps', 'ಹಂತಗಳು')}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _instructionsExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 22,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
          ),
          if (_instructionsExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(height: 1, color: cs.outline.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  ...steps.asMap().entries.map(
                    (entry) => _buildStepRow(
                      cs,
                      entry.key + 1,
                      entry.value,
                      isLast: entry.key == steps.length - 1,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStepRow(
    ColorScheme cs,
    int number,
    String text, {
    required bool isLast,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: cs.primary,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: cs.onPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              // Connector line between steps.
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    color: cs.primary.withValues(alpha: 0.18),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 8 : 16, top: 2),
              child: LinkifiedText(
                text,
                style: TextStyle(
                  fontSize: 13,
                  color: cs.onSurface.withValues(alpha: 0.85),
                  height: 1.45,
                ),
                linkStyle: TextStyle(
                  fontSize: 13,
                  color: cs.primary,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── copyable Redirect URL box ───────────────────────────────────────
  Widget _buildRedirectUrlCard(BuildContext context, ColorScheme cs) {
    final url =
        widget.brokerConfig.redirectUrl ??
        AqApiService.instance.brokerRedirectUrl;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardFill(cs),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cs.primary.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.link, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t(
                    'Redirect URL (use this in your app)',
                    'Redirect URL (ನಿಮ್ಮ ಆ್ಯಪ್‌ನಲ್ಲಿ ಇದನ್ನು ಬಳಸಿ)',
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outline.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    url,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          _t(
                            'Redirect URL copied!',
                            'Redirect URL ಕಾಪಿ ಆಗಿದೆ!',
                          ),
                        ),
                        backgroundColor: cs.primary,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(Icons.copy, size: 18, color: cs.primary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _t(
              'Copy and paste this exact URL as the Redirect URL when '
                  'creating your app on the broker\'s developer portal.',
              'ಬ್ರೋಕರ್‌ನ ಡೆವಲಪರ್ ಪೋರ್ಟಲ್‌ನಲ್ಲಿ ಆ್ಯಪ್ ರಚಿಸುವಾಗ ಈ URL ಅನ್ನು '
                  'Redirect URL ಆಗಿ ನಿಖರವಾಗಿ ಕಾಪಿ ಮಾಡಿ ಅಂಟಿಸಿ.',
            ),
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withValues(alpha: 0.6),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  // ── IP-whitelist / gotcha note ──────────────────────────────────────
  Widget _buildNoteCard(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardFill(cs),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outline.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left accent + icon to read as "important note".
          Icon(Icons.info_outline, size: 16, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: LinkifiedText(
              _note!,
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.8),
                height: 1.35,
              ),
              linkStyle: TextStyle(
                fontSize: 12,
                color: cs.primary,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A faint primary-tinted fill over the surface so cards read as
  /// grouped panels in both light and dark themes without hard-coding hex.
  Color _cardFill(ColorScheme cs) =>
      Color.alphaBlend(cs.primary.withValues(alpha: 0.03), cs.surface);
}
