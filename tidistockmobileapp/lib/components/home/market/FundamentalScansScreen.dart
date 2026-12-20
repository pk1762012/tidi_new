import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/components/home/profile/SubscriptionPlanScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';
import 'package:tidistockmobileapp/service/SubscriptionService.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

/// Native Fundamental Scans screen consuming `/api/fundamental-scans`:
/// 6 core Manoj scans (2 Free + 4 Pro blurred/locked for non-subscribers),
/// Bank/NBFC criteria badge, "why it qualified", risks, data date, and SEBI disclaimer.
class FundamentalScansScreen extends StatefulWidget {
  const FundamentalScansScreen({super.key});

  @override
  State<FundamentalScansScreen> createState() => _FundamentalScansScreenState();
}

class _FundamentalScansScreenState extends State<FundamentalScansScreen> {
  List<FundamentalScanItem> _scans = [];
  bool _loading = true;
  bool _isPro = false;
  String _selectedFilter = 'all'; // all | free | pro | bfsi
  String? _expandedScanId;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      AppConfigService.instance.fetchFundamentalScans(),
      SubscriptionService.hasPaidAccess(),
    ]);
    if (!mounted) return;
    final scans = results[0] as List<FundamentalScanItem>;
    final isPro = results[1] as bool;
    setState(() {
      _scans = scans;
      _isPro = isPro;
      _loading = false;
      if (_expandedScanId == null && scans.isNotEmpty) {
        final firstFree = scans.firstWhere(
          (s) => s.isFree,
          orElse: () => scans.first,
        );
        _expandedScanId = firstFree.id;
      }
    });
  }

  List<FundamentalScanItem> get _filteredScans {
    switch (_selectedFilter) {
      case 'free':
        return _scans.where((s) => s.isFree).toList();
      case 'pro':
        return _scans.where((s) => !s.isFree).toList();
      case 'bfsi':
        return _scans.where((s) => s.isBankNbfcAware).toList();
      default:
        return _scans;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final freeCount = _scans.where((s) => s.isFree).length;
        final proCount = _scans.where((s) => !s.isFree).length;

        return CustomScaffold(
          allowBackNavigation: true,
          displayActions: false,
          imageUrl: null,
          menu: isKn ? 'ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು' : 'Fundamental Scans',
          child: RefreshIndicator(
            onRefresh: _loadData,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                // Header Banner
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              isKn
                                  ? '$freeCount ಉಚಿತ • $proCount Pro ಸ್ಕ್ಯಾನ್‌ಗಳು'
                                  : '$freeCount Free • $proCount Pro Scans',
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => AppConfigService.instance.toggleLanguage(),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              isKn ? 'EN' : 'ಕನ್ನಡ',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isKn
                            ? 'ಮನೋಜ್ ಅವರ ಪ್ರಮುಖ ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು'
                            : 'Manoj’s Core Fundamental Scans',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isKn
                            ? 'ಬ್ಯಾಂಕ್ ಮತ್ತು NBFC ಕಂಪನಿಗಳಿಗೆ ಪ್ರತ್ಯೇಕ ROE/GNPA ಮಾನದಂಡದೊಂದಿಗೆ ಗುಣಮಟ್ಟದ ಷೇರು ಶೋಧನೆ.'
                            : 'Quantitative fundamental screens with dedicated Bank/NBFC criteria, qualification logic, and key risks.',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Filter chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('all', isKn ? 'ಎಲ್ಲಾ (${_scans.length})' : 'All (${_scans.length})'),
                      const SizedBox(width: 8),
                      _filterChip('free', isKn ? 'ಉಚಿತ ($freeCount)' : 'Free ($freeCount)'),
                      const SizedBox(width: 8),
                      _filterChip('pro', isKn ? 'Pro ($proCount)' : 'Pro ($proCount)'),
                      const SizedBox(width: 8),
                      _filterChip('bfsi', isKn ? 'Bank/NBFC ಮಾನದಂಡ' : 'Bank/NBFC Aware'),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_filteredScans.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: Text(
                        isKn ? 'ಯಾವುದೇ ಸ್ಕ್ಯಾನ್‌ಗಳು ಲಭ್ಯವಿಲ್ಲ.' : 'No scans match this filter.',
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                    ),
                  )
                else
                  ..._filteredScans.map((scan) => _buildScanCard(context, scan, lang)),

                const SizedBox(height: 6),
                const SebiComplianceFooter(padding: EdgeInsets.only(top: 10)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _filterChip(String value, String label) {
    final selected = _selectedFilter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : const Color(0xFF334155),
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFF0F172A),
      backgroundColor: const Color(0xFFF1F5F9),
      onSelected: (_) => setState(() => _selectedFilter = value),
    );
  }

  Widget _buildScanCard(
    BuildContext context,
    FundamentalScanItem scan,
    String lang,
  ) {
    final isKn = lang == 'kn';
    final isLocked = !scan.isFree && !_isPro;
    final isExpanded = _expandedScanId == scan.id;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isLocked ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              if (isLocked) {
                showSubscriptionBottomCurtain(context);
                return;
              }
              setState(() {
                _expandedScanId = isExpanded ? null : scan.id;
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scan.isFree
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          scan.isFree ? (isKn ? 'ಉಚಿತ' : 'FREE') : 'TIDI PRO',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: scan.isFree
                                ? const Color(0xFF166534)
                                : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (scan.isBankNbfcAware)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F2FE),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.account_balance_outlined,
                                  size: 12,
                                  color: Color(0xFF0369A1),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    scan.criteriaBadge,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0369A1),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const Spacer(),
                      Icon(
                        isLocked
                            ? Icons.lock_rounded
                            : (isExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded),
                        color: isLocked ? const Color(0xFFD97706) : const Color(0xFF475569),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    scan.titleFor(lang),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    scan.descriptionFor(lang),
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Color(0xFF475569),
                    ),
                  ),
                  if (scan.criteriaSummary.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        scan.criteriaSummary,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.calendar_today_outlined, size: 12, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Text(
                        scan.dataAsOf.isNotEmpty
                            ? (isKn ? 'ಡೇಟಾ ದಿನಾಂಕ: ${scan.dataAsOf}' : 'Data as of: ${scan.dataAsOf}')
                            : (isKn ? 'ಇತ್ತೀಚಿನ ಫೈಲಿಂಗ್' : 'Latest EOD data'),
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      ),
                      const Spacer(),
                      Text(
                        isKn
                            ? '${scan.matchCount} ಅರ್ಹ ಷೇರುಗಳು'
                            : '${scan.matchCount} qualified stocks',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Locked Pro preview (blurred teaser + Unlock CTA)
          if (isLocked)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        color: const Color(0xFFF8FAFC),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'QUALIFIED STOCK • ROE 21.4% • ROCE 28.2%',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Why it qualified: Consistent multi-quarter margin expansion with strong operating cash flows.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => showSubscriptionBottomCurtain(context),
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: Text(
                      isKn ? 'TIDI Pro ನೊಂದಿಗೆ ಅನ್‌ಲಾಕ್ ಮಾಡಿ' : 'Unlock Scan with TIDI Pro',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Unlocked qualified stocks
          if (!isLocked && isExpanded) ...[
            const Divider(height: 1),
            if (scan.stocks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  isKn
                      ? 'ಇಂದಿನ ಸ್ಕ್ರೀನ್ ಫಲಿತಾಂಶಗಳು ಶೀಘ್ರದಲ್ಲೇ ಅಪ್‌ಡೇಟ್ ಆಗುತ್ತವೆ.'
                      : 'Qualified stocks for this scan will appear after the next EOD refresh.',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              )
            else
              ...scan.stocks.map((stock) => _buildStockTile(stock, lang)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Text(
                scan.sebiDisclaimer,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontStyle: FontStyle.italic,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStockTile(FundamentalScanStock stock, String lang) {
    final isKn = lang == 'kn';
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          stock.symbol,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (stock.isBankNbfc)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDBEAFE),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Bank/NBFC',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (stock.companyName.isNotEmpty)
                      Text(
                        '${stock.companyName}${stock.sector.isNotEmpty ? ' • ${stock.sector}' : ''}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
              if (stock.ltp != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '₹${stock.ltp!.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (stock.changePct != null)
                      Text(
                        '${stock.changePct! >= 0 ? '+' : ''}${stock.changePct!.toStringAsFixed(2)}%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: stock.changePct! >= 0
                              ? const Color(0xFF15803D)
                              : const Color(0xFFDC2626),
                        ),
                      ),
                  ],
                ),
              if (!isIndexSymbol(stock.symbol)) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: isKn ? 'ಚಾರ್ಟ್ ಮತ್ತು ಫಲಿತಾಂಶಗಳು' : 'Chart & XBRL Results',
                  onPressed: () {
                    StockChartSheet.open(
                      context,
                      symbol: stock.symbol,
                      exchange: 'NSE',
                      lastPrice: stock.ltp,
                    );
                  },
                  icon: const Icon(
                    Icons.candlestick_chart_rounded,
                    size: 20,
                    color: Color(0xFF1D4ED8),
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFEFF6FF),
                    padding: const EdgeInsets.all(7),
                    minimumSize: const Size(34, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ],
          ),
          if (stock.metrics.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: stock.metrics.entries.map((e) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: Text(
                    '${e.key}: ${e.value}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (stock.whyQualifiedFor(lang).isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 15,
                  color: Color(0xFF15803D),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${isKn ? 'ಏಕೆ ಅರ್ಹವಾಗಿದೆ: ' : 'Why it qualified: '}${stock.whyQualifiedFor(lang)}',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (stock.risksFor(lang).isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 15,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${isKn ? 'ಅಪಾಯಗಳು: ' : 'Risks: '}${stock.risksFor(lang)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: Color(0xFF78350F),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
