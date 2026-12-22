import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';
import 'package:tidistockmobileapp/widgets/PipVideoPlayerScreen.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';

/// Educational 4:00 PM Chart of the Day card rendered on `MarketPage`,
/// linking directly to Manoj's `PipVideoPlayerScreen` explainer and Financial
/// Planning Course (plus 1-tap `StockChartSheet` when a stock symbol is set).
class ChartOfTheDayCard extends StatelessWidget {
  const ChartOfTheDayCard({super.key});

  // No stand-in videos: a button only appears when a real TIDI video is
  // configured. The cdn.tidiwealth.* hosts were placeholders that never
  // resolved (Dec 2026), and sample clips are not TIDI content.
  static String? _realVideo(String? url) {
    final u = url?.trim();
    if (u == null || u.isEmpty) return null;
    final uri = Uri.tryParse(u);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    const placeholders = {'cdn.tidiwealth.in', 'cdn.tidiwealth.com'};
    if (placeholders.contains(uri.host)) return null;
    if (uri.host == 'commondatastorage.googleapis.com' ||
        uri.host == 'interactive-examples.mdn.mozilla.net') return null;
    return u;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        return ValueListenableBuilder<AppRemoteConfig>(
          valueListenable: AppConfigService.instance.configNotifier,
          builder: (context, remote, _) {
            final chart = remote.chartOfTheDay;
            final videoUrl = _realVideo(chart.videoUrl) ??
                _realVideo(remote.chartOfTheDayVideoUrl);
            final courseUrl = _realVideo(chart.courseVideoUrl) ??
                _realVideo(remote.featuredCourseVideoUrl);
            final symbol = chart.symbol?.trim();
            final hasSymbol = symbol != null &&
                symbol.isNotEmpty &&
                !isIndexSymbol(symbol);

            return Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1E1B4B).withValues(alpha: 0.22),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          chart.scheduleLabelFor(lang),
                          style: const TextStyle(
                            color: Color(0xFFFDE68A),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (hasSymbol)
                        InkWell(
                          onTap: () => StockChartSheet.open(
                            context,
                            symbol: symbol,
                            exchange: chart.exchange,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.candlestick_chart_rounded,
                                  size: 13,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  symbol,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    chart.titleFor(lang),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    chart.subtitleFor(lang),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  if (chart.takeawayFor(lang).isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        chart.takeawayFor(lang),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                  if (videoUrl != null || courseUrl != null) const SizedBox(height: 12),
                  if (videoUrl != null || courseUrl != null) Row(
                    children: [
                      if (videoUrl != null) Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PipVideoPlayerScreen(
                                  title: chart.titleEn,
                                  titleKn: chart.titleKn,
                                  subtitle: chart.subtitleEn,
                                  subtitleKn: chart.subtitleKn,
                                  videoUrl: videoUrl,
                                  categoryLabel: 'CHART OF THE DAY • PiP',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.picture_in_picture_alt_rounded,
                            size: 16,
                          ),
                          label: Text(
                            isKn ? 'ಚಾರ್ಟ್ ವೀಡಿಯೊ ನೋಡಿ' : 'Watch in PiP',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      if (videoUrl != null && courseUrl != null) const SizedBox(width: 8),
                      if (courseUrl != null) Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PipVideoPlayerScreen(
                                  title: chart.courseTitleEn,
                                  titleKn: chart.courseTitleKn,
                                  subtitle:
                                      'Step-by-step asset allocation, goal planning, and risk discipline by Manoj Kumar.',
                                  subtitleKn:
                                      'ಆಸ್ತಿ ಹಂಚಿಕೆ, ಗುರಿ ಯೋಜನೆ ಮತ್ತು ರಿಸ್ಕ್ ಶಿಸ್ತು — ಮನೋಜ್ ಕುಮಾರ್.',
                                  videoUrl: courseUrl,
                                  categoryLabel: 'FINANCIAL PLANNING • PiP',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.school_rounded, size: 16),
                          label: Text(
                            isKn ? 'ಹಣಕಾಸು ಕೋರ್ಸ್' : 'Planning Course',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.4),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
