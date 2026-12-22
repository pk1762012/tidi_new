import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:tidistockmobileapp/service/AppConfigService.dart';

/// Pure SEBI-compliance & UTM URL helpers for [ShareInsightCardSheet].
class ShareInsightCardHelper {
  static final RegExp _paidPickLeakPattern = RegExp(
    r'\b(target\s*price|stop\s*loss|buy\s+at|sell\s+at|entry\s+price|sl\s*[:=]|tgt\s*[:=])\b',
    caseSensitive: false,
  );

  /// Guarantees that paid stock picks / actionable buy-target-SL tips are never
  /// leaked into publicly shareable insight cards.
  static InsightCardItem sanitizeCardForSharing(InsightCardItem card) {
    if (card.containsPaidPick ||
        _paidPickLeakPattern.hasMatch(card.titleEn) ||
        _paidPickLeakPattern.hasMatch(card.bodyEn) ||
        _paidPickLeakPattern.hasMatch(card.takeawayEn)) {
      return InsightCardItem(
        id: card.id,
        category: 'TIDI RESEARCH INSIGHT',
        titleEn: 'Daily Market & Discipline Insight by TIDI Wealth',
        titleKn: 'TIDI ವೆಲ್ತ್ ದೈನಂದಿನ ಮಾರುಕಟ್ಟೆ ಒಳನೋಟ',
        bodyEn:
            'Actionable stock calls are reserved exclusively for TIDI Wealth members inside the app. Join to explore SEBI RA research and structured portfolios.',
        bodyKn:
            'ಷೇರು ಶಿಫಾರಸುಗಳು TIDI ವೆಲ್ತ್ ಸದಸ್ಯರಿಗೆ ಮಾತ್ರ ಲಭ್ಯವಿದೆ. SEBI ನೋಂದಾಯಿತ ಸಂಶೋಧನೆ ಮತ್ತು ಪೋರ್ಟ್‌ಫೋಲಿಯೊಗಳಿಗಾಗಿ ಆ್ಯಪ್‌ನಲ್ಲಿ ಸೇರಿರಿ.',
        takeawayEn: 'Scan the QR code to listen to Manoj’s daily 8:30 AM briefing.',
        takeawayKn: 'ಮನೋಜ್ ಅವರ 8:30 AM ಬ್ರೀಫಿಂಗ್ ಕೇಳಲು QR ಕೋಡ್ ಸ್ಕ್ಯಾನ್ ಮಾಡಿ.',
        metricLabel: 'TIDI Wealth',
        metricValue: 'SEBI RA',
        publishedAt: card.publishedAt,
        shareUrl: card.shareUrl,
        disclaimerEn: card.disclaimerEn,
        disclaimerKn: card.disclaimerKn,
        containsPaidPick: false,
      );
    }
    return card;
  }

  /// Builds a tracked UTM + optional referral URL embedded in the QR code and
  /// share caption so installs from WhatsApp shares are attributed cleanly.
  static String buildReferralUrl({
    required InsightCardItem card,
    required String baseUrl,
    required String language,
    String? referralCode,
  }) {
    final rawBase = (card.shareUrl != null && card.shareUrl!.trim().isNotEmpty)
        ? card.shareUrl!.trim()
        : (baseUrl.trim().isNotEmpty ? baseUrl.trim() : 'https://tidiwealth.com/app');
    final parsed = Uri.tryParse(rawBase);
    if (parsed == null) return 'https://tidiwealth.com/app';

    final params = Map<String, String>.from(parsed.queryParameters);
    params.putIfAbsent('utm_source', () => 'app_share');
    params.putIfAbsent('utm_medium', () => 'insight_card');
    params.putIfAbsent('utm_campaign', () => card.id);
    params['lang'] = language == 'kn' ? 'kn' : 'en';
    if (referralCode != null && referralCode.trim().isNotEmpty) {
      params['ref'] = referralCode.trim();
    }
    return parsed.replace(queryParameters: params).toString();
  }

  static String buildShareCaption({
    required InsightCardItem card,
    required String shareUrl,
    required String language,
  }) {
    final safe = sanitizeCardForSharing(card);
    final title = safe.titleFor(language);
    final takeaway = safe.takeawayFor(language);
    final cta = language == 'kn'
        ? 'TIDI Wealth ಆ್ಯಪ್‌ನಲ್ಲಿ ಇನ್ನಷ್ಟು ಓದಿ:'
        : 'Explore daily research on TIDI Wealth:';
    final disclaimer = language == 'kn'
        ? 'ಶೈಕ್ಷಣಿಕ ಒಳನೋಟ ಮಾತ್ರ. ಷೇರು ಮಾರುಕಟ್ಟೆ ಹೂಡಿಕೆಗಳು ಅಪಾಯಗಳಿಗೆ ಒಳಪಟ್ಟಿರುತ್ತವೆ.'
        : 'Educational insight only. Investments in securities market are subject to market risks.';
    return [
      title,
      if (takeaway.isNotEmpty) takeaway,
      '$cta $shareUrl',
      disclaimer,
    ].join('\n\n');
  }
}

/// 1-Tap Shareable Kannada/English SEBI-compliant Insight Card bottom sheet.
/// Captures the branded card via [RepaintBoundary] to PNG and shares via `share_plus`.
class ShareInsightCardSheet extends StatefulWidget {
  final InsightCardItem card;
  final String? referralCode;

  const ShareInsightCardSheet({
    super.key,
    required this.card,
    this.referralCode,
  });

  static Future<void> show(
    BuildContext context, {
    InsightCardItem? card,
    String? referralCode,
  }) async {
    InsightCardItem resolvedCard = card ?? InsightCardItem.fallback();
    if (card == null) {
      final fetched = await AppConfigService.instance.fetchLatestInsightCards();
      if (fetched.isNotEmpty) {
        resolvedCard = fetched.first;
      }
    }
    if (!context.mounted) return;
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ShareInsightCardSheet(
        card: resolvedCard,
        referralCode: referralCode,
      ),
    );
  }

  @override
  State<ShareInsightCardSheet> createState() => _ShareInsightCardSheetState();
}

class _ShareInsightCardSheetState extends State<ShareInsightCardSheet> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  late String _lang;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _lang = AppConfigService.instance.language;
  }

  Future<void> _captureAndShare() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final safeCard = ShareInsightCardHelper.sanitizeCardForSharing(widget.card);
      final shareUrl = ShareInsightCardHelper.buildReferralUrl(
        card: safeCard,
        baseUrl: AppConfigService.instance.config.referralBaseUrl,
        language: _lang,
        referralCode: widget.referralCode,
      );
      final caption = ShareInsightCardHelper.buildShareCaption(
        card: safeCard,
        shareUrl: shareUrl,
        language: _lang,
      );

      final boundary = _cardBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final pngBytes = byteData.buffer.asUint8List();
          XFile xFile;
          try {
            final file = File(
              '${Directory.systemTemp.path}/tidi_insight_${safeCard.id}_$_lang.png',
            );
            await file.writeAsBytes(pngBytes, flush: true);
            xFile = XFile(file.path, mimeType: 'image/png', name: 'tidi_insight.png');
          } catch (_) {
            xFile = XFile.fromData(
              pngBytes,
              mimeType: 'image/png',
              name: 'tidi_insight.png',
            );
          }

          await Share.shareXFiles([xFile], text: caption);
          AppConfigService.instance.postUserAttribution(
            source: 'insight_card_share',
            medium: 'png_share',
            campaign: safeCard.id,
            referralCode: widget.referralCode,
          );
          if (mounted) setState(() => _sharing = false);
          return;
        }
      }

      // Fallback text share if RepaintBoundary wasn't ready
      await Share.share(caption);
    } catch (e) {
      debugPrint('[ShareInsightCardSheet] share failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _lang == 'kn'
                  ? 'ಕಾರ್ಡ್ ಹಂಚಲು ಸಾಧ್ಯವಾಗಲಿಲ್ಲ. ದಯವಿಟ್ಟು ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ.'
                  : 'Unable to share insight card right now. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeCard = ShareInsightCardHelper.sanitizeCardForSharing(widget.card);
    final config = AppConfigService.instance.config;
    final shareUrl = ShareInsightCardHelper.buildReferralUrl(
      card: safeCard,
      baseUrl: config.referralBaseUrl,
      language: _lang,
      referralCode: widget.referralCode,
    );
    final disclaimer = _lang == 'kn'
        ? (safeCard.disclaimerKn ?? config.sebiCompliance.disclaimerKn)
        : (safeCard.disclaimerEn ?? config.sebiCompliance.disclaimerEn);

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _lang == 'kn' ? 'ಒಳನೋಟ ಕಾರ್ಡ್ ಹಂಚಿಕೊಳ್ಳಿ' : 'Share Market Insight',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('EN')),
                      ButtonSegment(value: 'kn', label: Text('ಕನ್ನಡ')),
                    ],
                    selected: {_lang},
                    onSelectionChanged: (sel) {
                      setState(() => _lang = sel.first);
                    },
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Capturable Branded Insight Card
              RepaintBoundary(
                key: _cardBoundaryKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF334155),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFF10B981),
                              ),
                            ),
                            child: Text(
                              safeCard.category.toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            'TIDI WEALTH',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        safeCard.titleFor(_lang),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        safeCard.bodyFor(_lang),
                        style: const TextStyle(
                          color: Color(0xFFE2E8F0),
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      if (safeCard.takeawayFor(_lang).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.lightbulb_outline_rounded,
                                color: Color(0xFFFBBF24),
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  safeCard.takeawayFor(_lang),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: QrImageView(
                              data: shareUrl,
                              version: QrVersions.auto,
                              size: 62,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _lang == 'kn'
                                      ? 'TIDI Wealth ಆ್ಯಪ್ ಡೌನ್‌ಲೋಡ್ ಮಾಡಿ'
                                      : 'Scan for Daily 8:30 AM Briefings',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  config.sebiCompliance.raName,
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  disclaimer,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 8.5,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: shareUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _lang == 'kn' ? 'ಲಿಂಕ್ ಕಾಪಿ ಮಾಡಲಾಗಿದೆ' : 'Share link copied',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: Text(_lang == 'kn' ? 'ಲಿಂಕ್ ಕಾಪಿ' : 'Copy Link'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: _sharing ? null : _captureAndShare,
                      icon: _sharing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.share_rounded, size: 18),
                      label: Text(
                        _lang == 'kn' ? 'ಕಾರ್ಡ್ ಹಂಚಿಕೊಳ್ಳಿ' : '1-Tap Share Card',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
