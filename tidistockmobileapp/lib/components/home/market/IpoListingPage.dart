import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/svg.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:tidistockmobileapp/theme/theme.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/utils/ipo_gmp_merge.dart';

import 'package:url_launcher/url_launcher.dart';

class IpoListingPage extends StatefulWidget {
  const IpoListingPage({super.key});

  @override
  State<IpoListingPage> createState() => _IpoListingPageState();
}

class _IpoListingPageState extends State<IpoListingPage>
    with SingleTickerProviderStateMixin {
  static final _whitespaceRe = RegExp(r'\s+');

  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();

  bool loading = true;
  String? errorMsg;

  List<dynamic> openIpos = [];
  List<dynamic> upcomingIpos = [];
  List<dynamic> recentlyClosedIpos = [];
  List<dynamic> _officialOpenIpos = [];
  List<dynamic> _officialUpcomingIpos = [];
  List<dynamic> _officialRecentlyClosedIpos = [];
  List<dynamic> _officialIpos = [];
  int totalFromApi = -1; // -1 = not yet loaded, 0 = server returned empty

  // GMP data from scraped source (fallback until ipoalerts GMP addon is active)
  Map<String, dynamic> _gmpByName = {};
  List<dynamic> _gmpRows = [];

  // Precomputed GMP lookup: ipo name → gmp value (built once when GMP data loads)
  final Map<String, dynamic> _gmpCache = {};

  // Memoized filtered/sorted lists (recomputed only when data changes)
  List<dynamic> _mainboardOpen = [];
  List<dynamic> _mainboardUpcoming = [];
  List<dynamic> _mainboardRecent = [];
  List<dynamic> _smeOpen = [];
  List<dynamic> _smeUpcoming = [];
  List<dynamic> _smeRecent = [];

  int get _mainboardCount =>
      _mainboardOpen.length +
      _mainboardUpcoming.length +
      _mainboardRecent.length;
  int get _smeCount =>
      _smeOpen.length + _smeUpcoming.length + _smeRecent.length;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _refreshAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  // ==========================================================
  // Filtering helpers: Mainboard vs SME
  // ==========================================================

  bool _isSme(dynamic ipo) =>
      (ipo['type'] ?? '').toString().toLowerCase() == 'sme';

  bool _isMainboard(dynamic ipo) => !_isSme(ipo);

  /// Recompute filtered/sorted lists. Call once when data changes.
  void _recomputeFilteredLists() {
    _mainboardOpen = _sortByDataScore(openIpos.where(_isMainboard).toList());
    _mainboardUpcoming = _sortByDataScore(
      upcomingIpos.where(_isMainboard).toList(),
    );
    _mainboardRecent = _sortByDataScore(
      recentlyClosedIpos.where(_isMainboard).toList(),
    );
    _smeOpen = _sortByDataScore(openIpos.where(_isSme).toList());
    _smeUpcoming = _sortByDataScore(upcomingIpos.where(_isSme).toList());
    _smeRecent = _sortByDataScore(recentlyClosedIpos.where(_isSme).toList());
  }

  // ==========================================================
  // Data score — sort data-rich IPOs first
  // ==========================================================

  int _dataScore(dynamic ipo) {
    int score = 0;
    if (ipo['about'] != null && ipo['about'].toString().isNotEmpty) score++;
    if (ipo['strengths'] != null && (ipo['strengths'] as List).isNotEmpty)
      score++;
    if (ipo['risks'] != null && (ipo['risks'] as List).isNotEmpty) score++;
    if (ipo['schedule'] != null && (ipo['schedule'] as List).isNotEmpty)
      score++;
    if (ipo['issueSize'] != null) score++;
    if (ipo['priceRange'] != null) score++;
    if (ipo['logo'] != null) score++;
    if (_getGmpValue(ipo) != null) score++;
    return score;
  }

  List<dynamic> _sortByDataScore(List<dynamic> list) {
    list.sort((a, b) => _dataScore(b).compareTo(_dataScore(a)));
    return list;
  }

  void _rebuildDisplayLists() {
    final unmatched = buildUnmatchedGmpIpos(_officialIpos, _gmpRows);
    openIpos = [
      ..._officialOpenIpos,
      ...unmatched.where((row) => row['status'] == 'open'),
    ];
    upcomingIpos = [
      ..._officialUpcomingIpos,
      ...unmatched.where((row) => row['status'] == 'upcoming'),
    ];
    recentlyClosedIpos = [..._officialRecentlyClosedIpos];
    _gmpCache.clear();
    _recomputeFilteredLists();
  }

  // ==========================================================
  // Refresh all data
  // ==========================================================

  Future<void> _refreshAll({bool forceRefresh = false}) async {
    if (forceRefresh) {
      CacheService.instance.invalidate('api/ipo');
      CacheService.instance.invalidate('api/ipo/gmp');
    }
    await Future.wait([fetchIpos(), fetchGmp()]);
  }

  // ==========================================================
  // Fetch IPOs
  // ==========================================================

  Future<void> fetchIpos() async {
    // Only show loading spinner on first load (no cached data yet)
    if (openIpos.isEmpty &&
        upcomingIpos.isEmpty &&
        recentlyClosedIpos.isEmpty) {
      setState(() => loading = true);
    }

    try {
      await ApiService().getCachedIPO(
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          final List rawList = data is List ? data : [];
          // Filter out rights issues — only show actual IPOs
          final List list = rawList.where((e) {
            final name = (e['name'] ?? '').toString().toLowerCase();
            if (name.contains('rights issue') || name.contains('rights iss'))
              return false;
            return true;
          }).toList();
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final recentCutoff = today.subtract(const Duration(days: 30));

          debugPrint('[IPO] items: ${list.length}, fromCache: $fromCache');

          const openStatuses = {'open', 'active', 'live'};

          final filteredOpen = list.where((e) {
            final status = (e['status'] ?? '').toString().toLowerCase();
            if (!openStatuses.contains(status)) return false;
            final endDateStr = e['endDate'];
            if (endDateStr != null) {
              final endDate = DateTime.tryParse(endDateStr);
              if (endDate != null && endDate.isBefore(today)) return false;
            }
            return true;
          }).toList();

          final filteredUpcoming = list.where((e) {
            final status = (e['status'] ?? '').toString().toLowerCase();
            if (status != 'upcoming') return false;
            final endDateStr = e['endDate'];
            if (endDateStr != null) {
              final endDate = DateTime.tryParse(endDateStr);
              if (endDate != null && endDate.isBefore(today)) return false;
            }
            return true;
          }).toList();

          // Recently closed: status is closed/listed, OR was open/upcoming but endDate has passed
          final filteredClosed = list.where((e) {
            final status = (e['status'] ?? '').toString().toLowerCase();
            if (openStatuses.contains(status)) {
              final endDateStr = e['endDate'];
              if (endDateStr != null) {
                final endDate = DateTime.tryParse(endDateStr);
                if (endDate != null && endDate.isBefore(today)) {
                  return !endDate.isBefore(recentCutoff);
                }
              }
              return false;
            }
            if (status == 'upcoming') {
              final endDateStr = e['endDate'];
              if (endDateStr != null) {
                final endDate = DateTime.tryParse(endDateStr);
                if (endDate != null && endDate.isBefore(today)) {
                  return !endDate.isBefore(recentCutoff);
                }
              }
              return false;
            }
            // Explicitly closed/listed
            final endDateStr = e['endDate'] ?? e['listingDate'];
            if (endDateStr != null) {
              final endDate = DateTime.tryParse(endDateStr);
              if (endDate != null && endDate.isBefore(recentCutoff))
                return false;
            }
            return true;
          }).toList();

          _officialIpos = list;
          _officialOpenIpos = filteredOpen;
          _officialUpcomingIpos = filteredUpcoming;
          _officialRecentlyClosedIpos = filteredClosed;
          _rebuildDisplayLists();

          setState(() {
            errorMsg = null;
            totalFromApi = list.length;
            loading = false;
          });

          debugPrint(
            '[IPO] Open: ${openIpos.length}, Upcoming: ${upcomingIpos.length}, RecentlyClosed: ${recentlyClosedIpos.length}',
          );
        },
      );
    } catch (e) {
      debugPrint('[IPO] Fetch error: $e');
      if (mounted) {
        setState(() {
          errorMsg = 'Unable to load IPOs. Pull down to retry.';
          loading = false;
        });
      }
    }
  }

  // ==========================================================
  // Fetch GMP data (scraped — fallback for plans without GMP addon)
  // ==========================================================

  Future<void> fetchGmp() async {
    try {
      final apiUrl = dotenv.env['API_URL'] ?? '';
      final url = Uri.parse('${apiUrl}api/ipo/gmp');
      debugPrint('[GMP] Fetching from: $url');

      final response = await http.get(url).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) return;

      final decoded = jsonDecode(response.body);
      final List list = decoded is List ? decoded : [];
      if (list.isEmpty) return;

      final Map<String, dynamic> map = {};
      for (final item in list) {
        final name = (item['companyName'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (name.isNotEmpty) {
          map[name] = item;
        }
      }

      if (!mounted) return;
      _gmpRows = list;
      _gmpByName = map;
      _rebuildDisplayLists();
      setState(() {});
      debugPrint('[GMP] Stored ${map.length} GMP entries');
    } catch (e) {
      debugPrint('[GMP] Fetch error: $e');
    }
  }

  // ==========================================================
  // GMP helpers
  // ==========================================================

  String _normalizeName(String name) {
    String n = name.toLowerCase().trim();
    for (final suffix in [
      ' limited',
      ' ltd',
      ' pvt',
      ' private',
      ' india',
      ' corporation',
      ' company',
    ]) {
      n = n.replaceAll(suffix, '');
    }
    return n.replaceAll(_whitespaceRe, ' ').trim();
  }

  /// Try to get GMP value — first from ipoalerts embedded data, then from scraped data.
  /// Results are cached per IPO name to avoid repeated fuzzy matching.
  dynamic _getGmpValue(dynamic ipo) {
    final sourceEntry = ipo['gmpSourceEntry'];
    if (sourceEntry is Map && sourceEntry['gmpValue'] != null) {
      return sourceEntry['gmpValue'];
    }

    // 1. From ipoalerts GMP addon (when enabled)
    final apiGmp = ipo['gmp']?['aggregations']?['mean'];
    if (apiGmp != null) return apiGmp;

    // 2. Fallback: fuzzy match from scraped GMP data (with cache)
    final name = (ipo['name'] ?? '').toString().trim().toLowerCase();
    if (name.isEmpty) return null;

    // Check memoized result
    if (_gmpCache.containsKey(name)) return _gmpCache[name];

    dynamic result;

    if (_gmpByName.containsKey(name)) {
      result = _gmpByName[name]?['gmpValue'];
    } else {
      // Substring match
      for (final entry in _gmpByName.entries) {
        if (entry.key.contains(name) || name.contains(entry.key)) {
          result = entry.value['gmpValue'];
          break;
        }
      }

      // Normalized match
      if (result == null) {
        final normName = _normalizeName(name);
        if (normName.isNotEmpty) {
          for (final entry in _gmpByName.entries) {
            final normGmp = _normalizeName(entry.key);
            if (normGmp == normName ||
                normGmp.contains(normName) ||
                normName.contains(normGmp)) {
              result = entry.value['gmpValue'];
              break;
            }
          }
        }
      }
    }

    _gmpCache[name] = result;
    return result;
  }

  String _getGmpDisplay(dynamic ipo) {
    final sourceEntry = ipo['gmpSourceEntry'];
    if (sourceEntry is Map && sourceEntry['estimatedListing'] != null) {
      final value = sourceEntry['estimatedListing'].toString().trim();
      if (value.isNotEmpty && value != '-') return value;
    }

    final gmpVal = _getGmpValue(ipo);
    if (gmpVal == null) return "-";

    final priceRange = ipo['priceRange'];
    double? upper;
    if (priceRange != null) {
      final parts = priceRange.toString().split("-");
      upper = double.tryParse(
        parts.last.replaceAll('₹', '').replaceAll(',', '').trim(),
      );
    }

    // If from API (numeric), show expected listing price
    if (gmpVal is num) {
      if (upper != null && upper > 0) {
        final expectedPrice = upper + gmpVal;
        final percent = (gmpVal / upper) * 100;
        final sign = gmpVal >= 0 ? "+" : "";
        return "\u20B9${expectedPrice.round()} ($sign${percent.toStringAsFixed(1)}%)";
      }
      return "\u20B9$gmpVal";
    }

    // If from scraped data (string like "+45" or "-3"), compute expected price
    final gmpStr = gmpVal.toString().replaceAll('\u20B9', '').trim();
    final gmpNum = double.tryParse(gmpStr);
    if (gmpNum != null && upper != null && upper > 0) {
      final expectedPrice = upper + gmpNum;
      final percent = (gmpNum / upper) * 100;
      final sign = gmpNum >= 0 ? "+" : "";
      return "\u20B9${expectedPrice.round()} ($sign${percent.toStringAsFixed(1)}%)";
    }

    return gmpVal.toString();
  }

  String gmpPercent(dynamic ipo) {
    final gmp = ipo['gmp']?['aggregations']?['mean'];
    final priceRange = ipo['priceRange'];

    if (gmp == null || priceRange == null) return "-";

    final parts = priceRange.toString().split("-");
    final upper = double.tryParse(parts.last.trim());

    if (upper == null || upper == 0) return "-";

    final percent = (gmp / upper) * 100;
    return "${percent.toStringAsFixed(1)}%";
  }

  // ==========================================================
  // BUILD
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "IPO",
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : errorMsg != null && openIpos.isEmpty && upcomingIpos.isEmpty
          ? RefreshIndicator(
              onRefresh: () => _refreshAll(forceRefresh: true),
              child: _buildErrorState(),
            )
          : _buildTabbedLayout(),
    );
  }

  Widget _buildErrorState() {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 80),
        Icon(Icons.cloud_off, size: 64, color: Colors.grey.shade400),
        const SizedBox(height: 16),
        Text(
          errorMsg ?? 'Something went wrong',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 24),
        Center(
          child: ElevatedButton.icon(
            onPressed: () => _refreshAll(forceRefresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text("Retry"),
            style: ElevatedButton.styleFrom(
              backgroundColor: lightColorScheme.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // TABBED LAYOUT
  // ==========================================================

  Widget _buildTabbedLayout() {
    // API returned 0 items — server has no data at all
    if (totalFromApi == 0) {
      return RefreshIndicator(
        onRefresh: () => _refreshAll(forceRefresh: true),
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            const SizedBox(height: 80),
            Icon(Icons.info_outline, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              "IPO data unavailable",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "Pull down to refresh",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // TabBar styled like ModelPortfolioListPage
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
          ),
          child: TabBar(
            controller: _tabController,
            indicator: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorPadding: const EdgeInsets.all(4),
            labelColor: Colors.black87,
            unselectedLabelColor: Colors.grey.shade500,
            labelStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            dividerColor: Colors.transparent,
            tabs: [
              Tab(child: Text('Mainboard ($_mainboardCount)')),
              Tab(child: Text('SME ($_smeCount)')),
            ],
          ),
        ),

        const SizedBox(height: 8),

        // Tab content
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              RefreshIndicator(
                onRefresh: () => _refreshAll(forceRefresh: true),
                child: _buildIpoSectionList(
                  _mainboardOpen,
                  _mainboardUpcoming,
                  _mainboardRecent,
                  "Mainboard",
                ),
              ),
              RefreshIndicator(
                onRefresh: () => _refreshAll(forceRefresh: true),
                child: _buildIpoSectionList(
                  _smeOpen,
                  _smeUpcoming,
                  _smeRecent,
                  "SME",
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // IPO SECTION LIST (per tab)
  // ==========================================================

  Widget _buildIpoSectionList(
    List<dynamic> open,
    List<dynamic> upcoming,
    List<dynamic> recent,
    String category,
  ) {
    if (open.isEmpty && upcoming.isEmpty && recent.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          Icon(Icons.info_outline, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          Text(
            "No $category IPOs right now",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
          ),
        ],
      );
    }

    final sections = <Widget>[];

    // Open IPOs
    sections.add(
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _sectionTitle("Open IPOs"),
      ),
    );
    if (open.isEmpty) {
      sections.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            "No open $category IPOs right now",
            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
          ),
        ),
      );
    } else {
      for (final ipo in open) {
        sections.add(_ipoCard(ipo));
      }
    }

    sections.add(const SizedBox(height: 32));

    // Upcoming IPOs
    sections.add(
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _sectionTitle("Upcoming IPOs"),
      ),
    );
    if (upcoming.isEmpty) {
      sections.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            "No upcoming $category IPOs right now",
            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
          ),
        ),
      );
    } else {
      for (final ipo in upcoming) {
        sections.add(_ipoCard(ipo));
      }
    }

    // Recently Closed/Listed IPOs
    if (recent.isNotEmpty) {
      sections.add(const SizedBox(height: 32));
      sections.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _sectionTitle("Recently Listed"),
        ),
      );
      for (final ipo in recent) {
        sections.add(_ipoCard(ipo));
      }
    }

    return ListView(padding: const EdgeInsets.all(16), children: sections);
  }

  // ==========================================================
  // IPO CARD
  // ==========================================================

  Widget _ipoCard(dynamic ipo) {
    final isGmpOnly = ipo['isGmpOnly'] == true;
    // Build symbol/type subtitle — handle null symbol gracefully
    final subtitleParts = <String>[
      if (ipo['symbol'] != null) ipo['symbol'],
      if (ipo['type'] != null) ipo['type'],
    ];
    final subtitle = subtitleParts.join(' \u00B7 ');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            /// SVG BACKGROUND
            Positioned.fill(
              child: Opacity(
                opacity: .1,
                child: SvgPicture.asset(
                  "assets/images/tidi_ipo.svg",
                  fit: BoxFit.fill,
                ),
              ),
            ),

            /// GLASS OVERLAY
            Positioned.fill(child: Container(color: Colors.transparent)),

            /// CONTENT
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  /// HEADER
                  Row(
                    children: [
                      if (ipo['logo'] != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: CachedNetworkImage(
                            imageUrl: ipo['logo'],
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            placeholder: (context, url) => Container(
                              width: 44,
                              height: 44,
                              color: Colors.grey.shade200,
                              child: const Icon(
                                Icons.image,
                                size: 20,
                                color: Colors.grey,
                              ),
                            ),
                            errorWidget: (context, url, error) => Container(
                              width: 44,
                              height: 44,
                              color: Colors.grey.shade200,
                              child: const Icon(
                                Icons.broken_image,
                                size: 20,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          ipo['name'] ?? '',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),

                      if (ipo['type'] == 'SME')
                        Tooltip(
                          message:
                              "SME IPO \u2013 Higher risk & lower liquidity",
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.orange.shade700,
                              size: 20,
                            ),
                          ),
                        ),

                      _statusChip(ipo['status'] ?? ''),
                    ],
                  ),

                  const SizedBox(height: 10),

                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.black.withOpacity(0.65),
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                  if (isGmpOnly) ...[
                    const SizedBox(height: 6),
                    Text(
                      "Unofficial grey-market indication · ${ipo['gmpSource'] ?? 'Third-party source'}",
                      style: TextStyle(
                        color: Colors.orange.shade900,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: _infoBox("Price", ipo['priceRange'] ?? "-"),
                      ),
                      Expanded(child: _gmpBox(ipo)),
                    ],
                  ),

                  const SizedBox(height: 10),

                  Text(
                    isGmpOnly
                        ? "Indicative window: ${ipo['gmpIssueWindow'] ?? 'Not published'}"
                        : "Issue: ${_fmt(ipo['startDate'])} \u2192 ${_fmt(ipo['endDate'])}",
                    style: TextStyle(
                      color: Colors.black.withOpacity(0.7),
                      fontSize: 13,
                    ),
                  ),

                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _openIpoDetailsSheet(ipo),
                      icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                      label: const Text("Details"),
                      style: TextButton.styleFrom(
                        foregroundColor: lightColorScheme.primary,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================================
  // GMP WIDGET
  // ==========================================================

  Widget _gmpBox(dynamic ipo) {
    final gmpDisplay = _getGmpDisplay(ipo);
    // Show as "Est. Listing" (expected listing price) instead of raw GMP value
    return _infoBox("Est. Listing", gmpDisplay == "-" ? "N/A" : gmpDisplay);
  }

  // ==========================================================
  // BOTTOM SHEET
  // ==========================================================

  void _openIpoDetailsSheet(dynamic ipo) {
    final gmpDisplay = _getGmpDisplay(ipo);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.92,
          builder: (_, controller) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade400,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            ipo['name'] ?? '',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        _statusChip(ipo['status'] ?? ''),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      controller: controller,
                      padding: const EdgeInsets.all(16),
                      children: [
                        // --- Key Metrics ---
                        if (ipo['type'] != null) _infoRow("Type", ipo['type']),
                        if (ipo['symbol'] != null)
                          _infoRow("Symbol", ipo['symbol']),
                        _infoRow("Price Range", ipo['priceRange'] ?? "-"),

                        // Expected Listing Price & GMP
                        if (gmpDisplay != "-") ...[
                          _infoRow("Est. Listing Price", gmpDisplay),
                          Builder(
                            builder: (_) {
                              final gmpVal = _getGmpValue(ipo);
                              if (gmpVal == null)
                                return const SizedBox.shrink();
                              final gmpNum = gmpVal is num
                                  ? gmpVal
                                  : double.tryParse(
                                      gmpVal
                                          .toString()
                                          .replaceAll('\u20B9', '')
                                          .trim(),
                                    );
                              if (gmpNum == null)
                                return _infoRow("GMP", gmpVal.toString());
                              final sign = gmpNum >= 0 ? "+" : "";
                              return _infoRow(
                                "GMP (Premium)",
                                "$sign\u20B9${gmpNum.round()}",
                              );
                            },
                          ),
                        ],

                        if (ipo['isGmpOnly'] == true) ...[
                          _infoRow(
                            "GMP source",
                            ipo['gmpSource'] ?? 'IPO Watch',
                          ),
                          if (ipo['gmpSourceUpdatedAt'] != null)
                            _infoRow(
                              "Source updated",
                              ipo['gmpSourceUpdatedAt'],
                            ),
                          if (ipo['gmpFetchedAt'] != null)
                            _infoRow("Fetched", ipo['gmpFetchedAt']),
                          const SizedBox(height: 8),
                          Text(
                            "Unofficial grey-market information. This is not an official NSE IPO record or investment advice.",
                            style: TextStyle(
                              color: Colors.orange.shade900,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],

                        if (ipo['issueSize'] != null)
                          _infoRow("Issue Size", ipo['issueSize']),
                        // Use minQty (lotSize doesn't exist in API)
                        if (ipo['minQty'] != null)
                          _infoRow("Lot Size", "${ipo['minQty']} shares"),
                        if (ipo['minAmount'] != null)
                          _infoRow("Min Amount", "\u20B9${ipo['minAmount']}"),

                        // --- Dates ---
                        if (ipo['startDate'] != null)
                          _infoRow("Open Date", _fmt(ipo['startDate'])),
                        if (ipo['endDate'] != null)
                          _infoRow("Close Date", _fmt(ipo['endDate'])),
                        if (ipo['listingDate'] != null)
                          _infoRow("Listing Date", _fmt(ipo['listingDate'])),
                        if (ipo['allotmentDate'] != null)
                          _infoRow(
                            "Allotment Date",
                            _fmt(ipo['allotmentDate']),
                          ),

                        // --- Listing Performance (for listed IPOs) ---
                        if (ipo['listingPrice'] != null)
                          _infoRow(
                            "Listing Price",
                            "\u20B9${ipo['listingPrice']}",
                          ),
                        if (ipo['listingGain'] != null)
                          _infoRow("Listing Gain", "${ipo['listingGain']}"),

                        // --- Subscription Data ---
                        if (ipo['subscriptionStatus'] != null)
                          _infoRow(
                            "Subscription",
                            ipo['subscriptionStatus'].toString(),
                          ),

                        const SizedBox(height: 8),

                        _textSection("About", ipo['about']),
                        _listSection("Strengths", ipo['strengths']),
                        _listSection("Risks", ipo['risks']),
                        _scheduleSection(ipo['schedule']),
                      ],
                    ),
                  ),

                  /// ACTION BUTTONS
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Row(
                      children: [
                        if (ipo['prospectusUrl'] != null)
                          _bottomButton("Prospectus", ipo['prospectusUrl']),
                        const SizedBox(width: 12),
                        if (ipo['nseInfoUrl'] != null)
                          _bottomButton("NSE", ipo['nseInfoUrl']),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================================
  // HELPERS
  // ==========================================================

  Widget _sectionTitle(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.bold,
      color: lightColorScheme.primary,
    ),
  );

  Widget _infoBox(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 12, color: Colors.black.withOpacity(0.6)),
      ),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
    ],
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: TextStyle(color: Colors.black.withOpacity(0.6)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  Widget _statusChip(String status) {
    final s = status.toLowerCase();
    final Color color;
    if (s == 'open' || s == 'active' || s == 'live') {
      color = Colors.green;
    } else if (s == 'upcoming') {
      color = Colors.orange;
    } else {
      color = Colors.blueGrey;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.3),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _bottomButton(String label, String url) {
    return Expanded(
      child: ElevatedButton(
        onPressed: () =>
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        style: ElevatedButton.styleFrom(
          backgroundColor: lightColorScheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _textSection(String title, String? content) =>
      content == null || content.isEmpty
      ? const SizedBox()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: lightColorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(content),
            const SizedBox(height: 16),
          ],
        );

  Widget _listSection(String title, List? items) =>
      items == null || items.isEmpty
      ? const SizedBox()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: lightColorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            ...items.map((e) => Text("\u2022 $e")),
            const SizedBox(height: 16),
          ],
        );

  Widget _scheduleSection(List? schedule) =>
      schedule == null || schedule.isEmpty
      ? const SizedBox()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "IPO Schedule",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: lightColorScheme.primary,
              ),
            ),
            ...schedule.map(
              (e) => ListTile(
                title: Text(e['event']),
                trailing: Text(_fmt(e['date'])),
              ),
            ),
          ],
        );

  String _fmt(String? date) => date == null
      ? "-"
      : DateFormat('dd MMM yyyy').format(DateTime.parse(date));
}
