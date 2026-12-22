import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/components/home/profile/SubscriptionPlanScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/SubscriptionService.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'scans/ScanUi.dart';

/// Native Fundamental Scans screen consuming `GET /api/fundamental-scans`:
/// All 10 scans (2 Free + 8 Pro with locked teaser counts), rich per-scan
/// filters bottom sheet (sector group, sector dropdown, market cap bucket,
/// dynamic `filterSpecs` sliders, sort), 1-tap Watchlist bookmark, 1-tap
/// Stock Chart, and side-by-side Compare (up to 4 stocks, shared basket).
///
/// Layout: each scan is a short card; opening it lists one compact row per
/// stock (price + three facts). Everything else is in the details sheet.
class FundamentalScansScreen extends StatefulWidget {
  const FundamentalScansScreen({super.key, this.initialScanId, this.embedded = false});

  /// Scan to open expanded (e.g. "Scan of the day" on Home).
  final String? initialScanId;

  /// True when shown as the Scans tab inside HomeScreen, which already
  /// provides the app bar: render the body without CustomScaffold.
  final bool embedded;

  @override
  State<FundamentalScansScreen> createState() => _FundamentalScansScreenState();
}

class _FundamentalScansScreenState extends State<FundamentalScansScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<FundamentalScanItem> _scans = [];
  bool _loading = true;
  bool _isPro = false;
  String _selectedTierFilter = 'all'; // all | free | pro | bfsi
  String? _expandedScanId;

  FundamentalScanFilterState _filterState = const FundamentalScanFilterState();
  /// Scans showing their full list rather than the first [_previewRows].
  final Set<String> _showAll = {};
  static const int _previewRows = 12;

  @override
  void initState() {
    super.initState();
    _loadData();
    AppConfigService.instance.fetchWatchlist();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
      if (_expandedScanId == null &&
          widget.initialScanId != null &&
          scans.any((s) => s.id == widget.initialScanId)) {
        _expandedScanId = widget.initialScanId;
      }
      if (_expandedScanId == null && scans.isNotEmpty) {
        final firstFree = scans.firstWhere(
          (s) => s.isFree,
          orElse: () => scans.first,
        );
        _expandedScanId = firstFree.id;
      }
    });
  }

  List<FundamentalScanItem> get _visibleScans {
    switch (_selectedTierFilter) {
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

  FundamentalScanItem? get _activeExpandedScan {
    if (_scans.isEmpty) return null;
    if (_expandedScanId != null) {
      for (final s in _scans) {
        if (s.id == _expandedScanId) return s;
      }
    }
    return _scans.first;
  }

  List<String> get _allAvailableSectors {
    final active = _activeExpandedScan;
    final set = <String>{};
    if (active != null && active.resolvedAvailableSectors.isNotEmpty) {
      set.addAll(active.resolvedAvailableSectors);
    }
    for (final scan in _scans) {
      set.addAll(scan.resolvedAvailableSectors);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<FundamentalScanFilterSpec> get _activeFilterSpecs {
    return _activeExpandedScan?.resolvedFilterSpecs ??
        FundamentalScanFilterSpec.defaultSpecs;
  }

  static const List<Map<String, String>> _sortOptions = [
    {'id': 'score', 'en': 'Score', 'kn': 'ಸ್ಕೋರ್'},
    {'id': 'marketCap', 'en': 'Market Cap', 'kn': 'ಮಾರ್ಕೆಟ್ ಕ್ಯಾಪ್'},
    {'id': 'peAsc', 'en': 'Lowest P/E', 'kn': 'ಕಡಿಮೆ P/E'},
    {'id': 'pbAsc', 'en': 'Lowest P/B', 'kn': 'ಕಡಿಮೆ P/B'},
    {'id': 'divYieldDesc', 'en': 'Highest Div Yield', 'kn': 'ಗರಿಷ್ಠ ಡಿವಿಡೆಂಡ್'},
    {'id': 'betaAsc', 'en': 'Lowest Beta', 'kn': 'ಕಡಿಮೆ ಬೀಟಾ'},
    {'id': 'epsDesc', 'en': 'Highest EPS', 'kn': 'ಗರಿಷ್ಠ EPS'},
  ];

  String _sortLabel(String sortId, bool isKn) {
    final match = _sortOptions.firstWhere(
      (o) => o['id'] == sortId,
      orElse: () => _sortOptions.first,
    );
    return isKn ? (match['kn'] ?? 'ಸ್ಕೋರ್') : (match['en'] ?? 'Score');
  }

  Future<void> _openFiltersSheet(String lang) async {
    final isKn = lang == 'kn';
    final sectors = _allAvailableSectors;
    final specs = _activeFilterSpecs;

    String sectorGroup = _filterState.sectorGroup;
    String? sector = _filterState.sector;
    String marketCapBucket = _filterState.marketCapBucket;
    String sortBy = _filterState.sortBy;
    final Map<String, double> numericFilters =
        Map<String, double>.from(_filterState.numericFilters);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.82,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollController) {
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.tune_rounded,
                            color: Color(0xFF0F172A),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isKn ? 'ಸ್ಕ್ಯಾನ್ ಫಿಲ್ಟರ್‌ಗಳು & ವಿಂಗಡಣೆ' : 'Scan Filters & Sort',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                sectorGroup = 'ALL';
                                sector = null;
                                marketCapBucket = 'ALL';
                                sortBy = 'score';
                                numericFilters.clear();
                              });
                            },
                            child: Text(
                              isKn ? 'ಮರುಹೊಂದಿಸಿ' : 'Reset',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                        children: [
                          // 1. Sector Group
                          _sheetSectionTitle(isKn ? 'ವಲಯ ಗುಂಪು' : 'Sector Group'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _sheetChoiceChip(
                                label: isKn ? 'ಎಲ್ಲಾ' : 'All',
                                selected: sectorGroup == 'ALL',
                                onTap: () => setSheetState(() => sectorGroup = 'ALL'),
                              ),
                              _sheetChoiceChip(
                                label: isKn ? 'ನಾನ್-ಫೈನಾನ್ಷಿಯಲ್' : 'Non-Financial',
                                selected: sectorGroup == 'NON_FINANCIAL',
                                onTap: () => setSheetState(
                                  () => sectorGroup = 'NON_FINANCIAL',
                                ),
                              ),
                              _sheetChoiceChip(
                                label: isKn ? 'ಬ್ಯಾಂಕ್ / NBFC' : 'Banks / NBFCs',
                                selected: sectorGroup == 'BANK_NBFC_INSURER',
                                onTap: () => setSheetState(
                                  () => sectorGroup = 'BANK_NBFC_INSURER',
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // 2. Specific Sector Dropdown
                          _sheetSectionTitle(isKn ? 'ನಿರ್ದಿಷ್ಟ ವಲಯ' : 'Specific Sector'),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String?>(
                            initialValue: sectors.contains(sector) ? sector : null,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: const Color(0xFFF8FAFC),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                            ),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(isKn ? 'ಎಲ್ಲಾ ವಲಯಗಳು' : 'All Sectors'),
                              ),
                              ...sectors.map(
                                (s) => DropdownMenuItem<String?>(
                                  value: s,
                                  child: Text(s),
                                ),
                              ),
                            ],
                            onChanged: (v) => setSheetState(() => sector = v),
                          ),

                          const SizedBox(height: 16),

                          // 3. Market Cap Bucket
                          _sheetSectionTitle(isKn ? 'ಮಾರ್ಕೆಟ್ ಕ್ಯಾಪ್ ವಿಭಾಗ' : 'Market Cap Bucket'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _sheetChoiceChip(
                                label: isKn ? 'ಎಲ್ಲಾ' : 'All',
                                selected: marketCapBucket == 'ALL',
                                onTap: () => setSheetState(() => marketCapBucket = 'ALL'),
                              ),
                              _sheetChoiceChip(
                                label: isKn ? 'ಲಾರ್ಜ್ ಕ್ಯಾಪ್' : 'Large Cap',
                                selected: marketCapBucket == 'LARGE',
                                onTap: () => setSheetState(() => marketCapBucket = 'LARGE'),
                              ),
                              _sheetChoiceChip(
                                label: isKn ? 'ಮಿಡ್ ಕ್ಯಾಪ್' : 'Mid Cap',
                                selected: marketCapBucket == 'MID',
                                onTap: () => setSheetState(() => marketCapBucket = 'MID'),
                              ),
                              _sheetChoiceChip(
                                label: isKn ? 'ಸ್ಮಾಲ್ ಕ್ಯಾಪ್' : 'Small Cap',
                                selected: marketCapBucket == 'SMALL',
                                onTap: () => setSheetState(() => marketCapBucket = 'SMALL'),
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // 4. Sort Selector
                          _sheetSectionTitle(isKn ? 'ವಿಂಗಡಣೆ (Sort By)' : 'Sort By'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _sortOptions.map((opt) {
                              final id = opt['id']!;
                              return _sheetChoiceChip(
                                label: isKn ? opt['kn']! : opt['en']!,
                                selected: sortBy == id,
                                onTap: () => setSheetState(() => sortBy = id),
                              );
                            }).toList(),
                          ),

                          const SizedBox(height: 18),

                          // 5. Dynamic scan-specific numeric sliders
                          _sheetSectionTitle(
                            isKn ? 'ಸ್ಕ್ಯಾನ್-ನಿರ್ದಿಷ್ಟ ಮೆಟ್ರಿಕ್ ಫಿಲ್ಟರ್‌ಗಳು' : 'Scan-Specific Metric Sliders',
                          ),
                          const SizedBox(height: 6),
                          ...specs.map((spec) {
                            final isEnabled = numericFilters.containsKey(spec.key);
                            final currentVal = (numericFilters[spec.key] ??
                                    spec.defaultValue ??
                                    (spec.isMaxFilter ? spec.max : spec.min))
                                .clamp(spec.min, spec.max);
                            final divisions =
                                ((spec.max - spec.min) / spec.step).round().clamp(1, 200);
                            final formattedVal = spec.step < 1
                                ? currentVal.toStringAsFixed(2)
                                : currentVal.toStringAsFixed(0);
                            final valueText = spec.unit == '₹'
                                ? '₹$formattedVal'
                                : '$formattedVal${spec.unit.isNotEmpty ? ' ${spec.unit}' : ''}';

                            return Container(
                              margin: const EdgeInsets.only(top: 8),
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                              decoration: BoxDecoration(
                                color: isEnabled
                                    ? const Color(0xFFF0FDF4)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isEnabled
                                      ? const Color(0xFF86EFAC)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          spec.labelFor(lang),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                      Text(
                                        isEnabled
                                            ? '${spec.isMaxFilter ? '≤' : '≥'} $valueText'
                                            : (isKn ? 'ಯಾವುದಾದರೂ' : 'Any'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: isEnabled
                                              ? const Color(0xFF15803D)
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                      if (isEnabled)
                                        IconButton(
                                          icon: const Icon(Icons.close, size: 16),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: () => setSheetState(
                                            () => numericFilters.remove(spec.key),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Slider(
                                    value: currentVal,
                                    min: spec.min,
                                    max: spec.max,
                                    divisions: divisions,
                                    activeColor: const Color(0xFF0F172A),
                                    onChanged: (v) {
                                      setSheetState(() {
                                        numericFilters[spec.key] = v;
                                      });
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            setState(() {
                              _filterState = _filterState.copyWith(
                                sectorGroup: sectorGroup,
                                sector: sector,
                                clearSector: sector == null,
                                marketCapBucket: marketCapBucket,
                                sortBy: sortBy,
                                numericFilters: Map<String, double>.from(numericFilters),
                              );
                            });
                            Navigator.pop(ctx);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            isKn ? 'ಫಿಲ್ಟರ್‌ಗಳನ್ನು ಅನ್ವಯಿಸಿ' : 'Apply Filters',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _sheetSectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w800,
        color: Color(0xFF0F172A),
      ),
    );
  }

  Widget _sheetChoiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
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
      onSelected: (_) => onTap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final freeCount = _scans.where((s) => s.isFree).length;
        final proCount = _scans.where((s) => !s.isFree).length;
        final badgeCount = _filterState.activeFilterCount;

        final content = Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      // Header: one line of title, one line of help.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isKn ? 'TIDI ಯ ಟಾಪ್ 10 ಸ್ಕ್ಯಾನ್‌ಗಳು' : 'TIDI’s Top 10 Scans',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isKn
                                      ? 'ಸ್ಕ್ಯಾನ್ ತೆರೆಯಿರಿ, ಷೇರು ಟ್ಯಾಪ್ ಮಾಡಿ, 4 ರವರೆಗೆ ಹೋಲಿಸಿ.'
                                      : 'Open a scan, tap a stock for details, compare up to 4.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => AppConfigService.instance.toggleLanguage(),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              isKn ? 'EN' : 'ಕನ್ನಡ',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),

                      // Search + Filters Bottom Sheet Trigger Bar
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onChanged: (val) => setState(() {
                                _filterState = _filterState.copyWith(query: val);
                              }),
                              decoration: InputDecoration(
                                hintText: isKn
                                    ? 'ಷೇರು, ಕಂಪನಿ ಅಥವಾ ವಲಯ ಹುಡುಕಿ...'
                                    : 'Search symbol, company, industry...',
                                hintStyle: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF94A3B8),
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: Color(0xFF475569),
                                ),
                                suffixIcon: _filterState.query.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.close_rounded, size: 18),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() {
                                            _filterState =
                                                _filterState.copyWith(query: '');
                                          });
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide:
                                      const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide:
                                      const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => _openFiltersSheet(lang),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: badgeCount > 0
                                    ? const Color(0xFF0F172A)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: badgeCount > 0
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.tune_rounded,
                                    size: 18,
                                    color: badgeCount > 0
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isKn ? 'ಫಿಲ್ಟರ್' : 'Filters',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: badgeCount > 0
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  if (badgeCount > 0) ...[
                                    const SizedBox(width: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '$badgeCount',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),

                      // Active filter summary / Reset chips row
                      if (badgeCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _activePill(
                                  '${isKn ? 'ವಿಂಗಡಣೆ' : 'Sort'}: ${_sortLabel(_filterState.sortBy, isKn)}',
                                ),
                                if (_filterState.sectorGroup != 'ALL')
                                  _activePill(
                                    _filterState.sectorGroup == 'BANK_NBFC_INSURER'
                                        ? 'Banks / NBFCs'
                                        : 'Non-Financial',
                                  ),
                                if (_filterState.sector != null)
                                  _activePill(_filterState.sector!),
                                if (_filterState.marketCapBucket != 'ALL')
                                  _activePill('${_filterState.marketCapBucket} CAP'),
                                ..._filterState.numericFilters.entries.map(
                                  (e) => _activePill('${e.key}: ${e.value.toStringAsFixed(1)}'),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      _filterState = FundamentalScanFilterState(
                                        query: _filterState.query,
                                      );
                                    });
                                  },
                                  icon: const Icon(Icons.refresh_rounded, size: 14),
                                  label: Text(
                                    isKn ? 'ರೀಸೆಟ್' : 'Reset',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Tier Filter chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _tierChip(
                              'all',
                              isKn
                                  ? 'ಎಲ್ಲಾ (${_scans.length})'
                                  : 'All (${_scans.length})',
                            ),
                            const SizedBox(width: 8),
                            _tierChip(
                              'free',
                              isKn ? 'ಉಚಿತ ($freeCount)' : 'Free ($freeCount)',
                            ),
                            const SizedBox(width: 8),
                            _tierChip(
                              'pro',
                              isKn ? 'Pro ($proCount)' : 'Pro ($proCount)',
                            ),
                            const SizedBox(width: 8),
                            _tierChip(
                              'bfsi',
                              isKn ? 'Bank/NBFC ಮಾನದಂಡ' : 'Bank/NBFC Aware',
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_visibleScans.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 36),
                          child: Center(
                            child: Text(
                              isKn
                                  ? 'ಯಾವುದೇ ಸ್ಕ್ಯಾನ್‌ಗಳು ಲಭ್ಯವಿಲ್ಲ.'
                                  : 'No scans match this filter.',
                              style: const TextStyle(color: Color(0xFF64748B)),
                            ),
                          ),
                        )
                      else
                        ValueListenableBuilder<List<FundamentalScanStock>>(
                          valueListenable: CompareBasket.instance.items,
                          builder: (context, _, __) {
                            return Column(
                              children: _visibleScans
                                  .map((scan) => _buildScanCard(context, scan, lang))
                                  .toList(),
                            );
                          },
                        ),

                      const SizedBox(height: 6),
                      const SebiComplianceFooter(padding: EdgeInsets.only(top: 10)),
                    ],
                  ),
                ),
              ),

              const CompareTray(),
            ],
          );
        if (widget.embedded) return content;
        return CustomScaffold(
          allowBackNavigation: true,
          displayActions: false,
          imageUrl: null,
          menu: isKn ? 'ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳು' : 'Fundamental Scans',
          child: content,
        );
      },
    );
  }

  Widget _activePill(String text) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFE0F2FE),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Color(0xFF0369A1),
        ),
      ),
    );
  }

  Widget _tierChip(String value, String label) {
    final selected = _selectedTierFilter == value;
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
      onSelected: (_) => setState(() => _selectedTierFilter = value),
    );
  }

  Widget _buildScanCard(
    BuildContext context,
    FundamentalScanItem scan,
    String lang,
  ) {
    final isKn = lang == 'kn';
    final isLocked = scan.isLockedFor(_isPro);
    final isExpanded = _expandedScanId == scan.id;
    final filteredStocks =
        isLocked ? const <FundamentalScanStock>[] : applyFundamentalScanFilters(scan.stocks, _filterState);
    final displayCount = isLocked
        ? (scan.teaserCount > 0 ? scan.teaserCount : scan.matchCount)
        : (scan.stocks.isNotEmpty ? filteredStocks.length : scan.matchCount);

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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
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
                        color: isLocked
                            ? const Color(0xFFD97706)
                            : const Color(0xFF475569),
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
                    maxLines: isExpanded ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isKn ? '$displayCount ಷೇರುಗಳು' : '$displayCount stocks',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (!isLocked)
                        Text(
                          isExpanded
                              ? (isKn ? 'ಮುಚ್ಚಿ' : 'Hide')
                              : (isKn ? 'ಷೇರುಗಳನ್ನು ನೋಡಿ' : 'See stocks'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Locked Pro preview (blurred teaser + Unlock CTA with live count)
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$displayCount QUALIFIED STOCKS • P/E • P/B • SCORE',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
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
                      isKn
                          ? '$displayCount ಷೇರುಗಳನ್ನು TIDI Pro ನೊಂದಿಗೆ ಅನ್‌ಲಾಕ್ ಮಾಡಿ'
                          : 'Unlock $displayCount Stocks with TIDI Pro',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Unlocked: what the scan checks, sort, then one compact row per stock.
          if (!isLocked && isExpanded) ...[
            const Divider(height: 1),
            if (scan.criteriaSummary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _criteriaBlock(scan, isKn),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final o in _sortOptions)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            isKn ? o['kn']! : o['en']!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _filterState.sortBy == o['id']
                                  ? Colors.white
                                  : const Color(0xFF334155),
                            ),
                          ),
                          selected: _filterState.sortBy == o['id'],
                          selectedColor: const Color(0xFF0F172A),
                          backgroundColor: const Color(0xFFF1F5F9),
                          onSelected: (_) => setState(() {
                            _filterState = _filterState.copyWith(sortBy: o['id']);
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (filteredStocks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  scan.stocks.isEmpty
                      ? (isKn
                          ? 'ಇಂದಿನ ಸ್ಕ್ರೀನ್ ಫಲಿತಾಂಶಗಳು ಶೀಘ್ರದಲ್ಲೇ ಅಪ್‌ಡೇಟ್ ಆಗುತ್ತವೆ.'
                          : 'Qualified stocks for this scan will appear after the next EOD refresh.')
                      : (isKn
                          ? 'ನಿಮ್ಮ ಫಿಲ್ಟರ್‌ಗಳಿಗೆ ಹೊಂದುವ ಯಾವುದೇ ಷೇರುಗಳಿಲ್ಲ. ಫಿಲ್ಟರ್ ಮರುಹೊಂದಿಸಿ.'
                          : 'No stocks match the active filters. Tap Filters → Reset to view all ${scan.stocks.length}.'),
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              )
            else ...[
              for (final stock in (_showAll.contains(scan.id)
                  ? filteredStocks
                  : filteredStocks.take(_previewRows)))
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: ScanStockRow(
                    symbol: stock.symbol,
                    subtitle: stock.companyName.isNotEmpty ? stock.companyName : stock.sector,
                    price: stock.ltp,
                    changePct: stock.changePct,
                    facts: fundamentalRowFacts(stock),
                    onTap: () => showFundamentalStockSheet(context, stock),
                    inCompare: CompareBasket.instance.contains(stock.symbol),
                    onCompare: () =>
                        CompareBasket.instance.toggle(context, stock, isKn: isKn),
                  ),
                ),
              if (filteredStocks.length > _previewRows && !_showAll.contains(scan.id))
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _showAll.add(scan.id)),
                    child: Text(isKn
                        ? 'ಎಲ್ಲಾ ${filteredStocks.length} ಷೇರುಗಳನ್ನು ನೋಡಿ'
                        : 'Show all ${filteredStocks.length} stocks'),
                  ),
                ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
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

  /// The scan's rules as short bullets ("Non-BFSI: … | BFSI: …").
  Widget _criteriaBlock(FundamentalScanItem scan, bool isKn) {
    final parts = scan.criteriaSummary
        .split('|')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isKn ? 'ಈ ಸ್ಕ್ಯಾನ್ ಏನು ನೋಡುತ್ತದೆ' : 'What this scan checks',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          for (final p in parts)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '• ${p.replaceFirst('Non-BFSI:', 'Most companies:').replaceFirst('BFSI:', 'Banks & NBFCs:')}',
                style: const TextStyle(fontSize: 11.5, height: 1.35, color: Color(0xFF334155)),
              ),
            ),
          if (scan.dataAsOf.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              isKn ? 'ಡೇಟಾ ದಿನಾಂಕ: ${scan.dataAsOf}' : 'Data as of ${scan.dataAsOf}',
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
            ),
          ],
        ],
      ),
    );
  }
}
