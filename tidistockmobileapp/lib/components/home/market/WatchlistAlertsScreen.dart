import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/widgets/SebiComplianceFooter.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

/// Manage personal Watchlist stocks (1-tap `StockChartSheet.open`) and Smart
/// Alerts (`Price Above`, `Price Below`, `Results Filing`, `Research Update`).
/// Persisted locally in Hive (`tidi_app_config_v1`) and synced to
/// `/api/watchlist` & `/api/alerts` when logged in.
class WatchlistAlertsScreen extends StatefulWidget {
  final int initialTab; // 0 = Watchlist, 1 = Smart Alerts

  const WatchlistAlertsScreen({super.key, this.initialTab = 0});

  @override
  State<WatchlistAlertsScreen> createState() => _WatchlistAlertsScreenState();
}

class _WatchlistAlertsScreenState extends State<WatchlistAlertsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _refresh();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await Future.wait([
      AppConfigService.instance.fetchWatchlist(),
      AppConfigService.instance.fetchAlerts(),
    ]);
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _openAddWatchlistDialog(String lang) async {
    final isKn = lang == 'kn';
    final symbolCtrl = TextEditingController();
    final companyCtrl = TextEditingController();
    String exchange = 'NSE';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್‌ಗೆ ಷೇರು ಸೇರಿಸಿ' : 'Add Stock to Watchlist',
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: symbolCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: isKn ? 'ಷೇರು ಸಂಕೇತ (ಉದಾ: HDFCBANK)' : 'Symbol (e.g. HDFCBANK)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: companyCtrl,
                    decoration: InputDecoration(
                      labelText: isKn ? 'ಕಂಪನಿ ಹೆಸರು (ಐಚ್ಛಿಕ)' : 'Company Name (optional)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('NSE'),
                        selected: exchange == 'NSE',
                        onSelected: (_) => setSheetState(() => exchange = 'NSE'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('BSE'),
                        selected: exchange == 'BSE',
                        onSelected: (_) => setSheetState(() => exchange = 'BSE'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final sym = symbolCtrl.text.trim().toUpperCase();
                        if (sym.isEmpty) return;
                        if (!AppConfigService.instance.isWatchlisted(sym)) {
                          await AppConfigService.instance.toggleWatchlistSymbol(
                            sym,
                            exchange: exchange,
                            companyName: companyCtrl.text.trim(),
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್‌ಗೆ ಸೇರಿಸಿ' : 'Save to Watchlist',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    symbolCtrl.dispose();
    companyCtrl.dispose();
  }

  Future<void> _openCreateAlertSheet(String lang, {String? prefillSymbol}) async {
    final isKn = lang == 'kn';
    final symbolCtrl = TextEditingController(text: prefillSymbol ?? '');
    final priceCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String alertType = SmartAlertItem.typePriceAbove;
    String? validationError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final needsPrice = alertType == SmartAlertItem.typePriceAbove ||
                alertType == SmartAlertItem.typePriceBelow;

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isKn ? 'ಹೊಸ ಸ್ಮಾರ್ಟ್ ಅಲರ್ಟ್ ರಚಿಸಿ' : 'Create Smart Alert',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: symbolCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: isKn ? 'ಷೇರು ಸಂಕೇತ (ಉದಾ: TCS)' : 'Stock Symbol (e.g. TCS)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isKn ? 'ಅಲರ್ಟ್ ಪ್ರಕಾರ' : 'Alert Type',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _alertTypeChip(
                          SmartAlertItem.typePriceAbove,
                          isKn ? 'ಬೆಲೆ ಮೇಲಕ್ಕೆ' : 'Price Above',
                          alertType,
                          (v) => setSheetState(() => alertType = v),
                        ),
                        _alertTypeChip(
                          SmartAlertItem.typePriceBelow,
                          isKn ? 'ಬೆಲೆ ಕೆಳಕ್ಕೆ' : 'Price Below',
                          alertType,
                          (v) => setSheetState(() => alertType = v),
                        ),
                        _alertTypeChip(
                          SmartAlertItem.typeResultsFiling,
                          isKn ? 'ಫಲಿತಾಂಶ ಫೈಲಿಂಗ್' : 'Results Filing',
                          alertType,
                          (v) => setSheetState(() => alertType = v),
                        ),
                        _alertTypeChip(
                          SmartAlertItem.typeResearchUpdate,
                          isKn ? 'ಸಂಶೋಧನಾ ಅಪ್‌ಡೇಟ್' : 'Research Update',
                          alertType,
                          (v) => setSheetState(() => alertType = v),
                        ),
                      ],
                    ),
                    if (needsPrice) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: isKn ? 'ಗುರಿ ಬೆಲೆ (₹)' : 'Target Price (₹)',
                          prefixText: '₹ ',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: isKn ? 'ಟಿಪ್ಪಣಿ (ಐಚ್ಛಿಕ)' : 'Note (optional)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final sym = symbolCtrl.text.trim().toUpperCase();
                          if (sym.isEmpty) {
                            setSheetState(() {
                              validationError = isKn
                                  ? 'ದಯವಿಟ್ಟು ಷೇರು ಸಂಕೇತ ನಮೂದಿಸಿ'
                                  : 'Please enter a stock symbol';
                            });
                            return;
                          }
                          double? target;
                          if (needsPrice) {
                            target = double.tryParse(priceCtrl.text.trim());
                            if (target == null || target <= 0) {
                              setSheetState(() {
                                validationError = isKn
                                    ? 'ಮಾನ್ಯವಾದ ಗುರಿ ಬೆಲೆ ನಮೂದಿಸಿ'
                                    : 'Enter a valid target price';
                              });
                              return;
                            }
                          }
                          await AppConfigService.instance.createAlert(
                            symbol: sym,
                            alertType: alertType,
                            targetPrice: target,
                            note: noteCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        icon: const Icon(Icons.notifications_active_rounded, size: 18),
                        label: Text(
                          isKn ? 'ಅಲರ್ಟ್ ಸೇವ್ ಮಾಡಿ' : 'Save Smart Alert',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    symbolCtrl.dispose();
    priceCtrl.dispose();
    noteCtrl.dispose();
  }

  Widget _alertTypeChip(
    String value,
    String label,
    String current,
    ValueChanged<String> onSelect,
  ) {
    final selected = value == current;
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
      onSelected: (_) => onSelect(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        return CustomScaffold(
          allowBackNavigation: true,
          displayActions: false,
          imageUrl: null,
          menu: isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್ & ಅಲರ್ಟ್‌ಗಳು' : 'Watchlist & Alerts',
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TabBar(
                  controller: _tabController,
                  indicator: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  indicatorSize: TabBarIndicatorSize.tab,
                  labelColor: Colors.white,
                  unselectedLabelColor: const Color(0xFF475569),
                  labelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                  tabs: [
                    Tab(text: isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್' : 'Watchlist'),
                    Tab(text: isKn ? 'ಸ್ಮಾರ್ಟ್ ಅಲರ್ಟ್‌ಗಳು' : 'Smart Alerts'),
                  ],
                ),
              ),
              if (_refreshing) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildWatchlistTab(lang),
                    _buildAlertsTab(lang),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWatchlistTab(String lang) {
    final isKn = lang == 'kn';
    return ValueListenableBuilder<List<WatchlistItem>>(
      valueListenable: AppConfigService.instance.watchlistNotifier,
      builder: (context, items, _) {
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isKn
                          ? 'ಸೇವ್ ಮಾಡಿದ ಷೇರುಗಳು (${items.length})'
                          : 'Saved Stocks (${items.length})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openAddWatchlistDialog(lang),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: Text(
                      isKn ? 'ಷೇರು ಸೇರಿಸಿ' : 'Add Stock',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.bookmark_add_outlined,
                        size: 36,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isKn
                            ? 'ನಿಮ್ಮ ವಾಚ್‌ಲಿಸ್ಟ್ ಖಾಲಿಯಾಗಿದೆ'
                            : 'Your watchlist is empty',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isKn
                            ? 'ಫಂಡಮೆಂಟಲ್ ಸ್ಕ್ಯಾನ್‌ಗಳಿಂದ 1-ಟ್ಯಾಪ್ ಬುಕ್‌ಮಾರ್ಕ್ ಮಾಡಿ ಅಥವಾ ಇಲ್ಲಿ ಷೇರು ಸೇರಿಸಿ.'
                            : 'Bookmark stocks from Fundamental Scans or add a symbol here for 1-tap charts & alerts.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...items.map((item) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    item.symbol,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.exchange,
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (item.companyName.isNotEmpty || item.sector.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    [item.companyName, item.sector]
                                        .where((e) => e.isNotEmpty)
                                        .join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isKn ? 'ಚಾರ್ಟ್' : 'Stock Chart',
                          onPressed: () => StockChartSheet.open(
                            context,
                            symbol: item.symbol,
                            exchange: item.exchange,
                            lastPrice: item.ltp,
                          ),
                          icon: const Icon(
                            Icons.candlestick_chart_rounded,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                        IconButton(
                          tooltip: isKn ? 'ಅಲರ್ಟ್ ಸೇರಿಸಿ' : 'Create Alert',
                          onPressed: () {
                            _tabController.animateTo(1);
                            _openCreateAlertSheet(lang, prefillSymbol: item.symbol);
                          },
                          icon: const Icon(
                            Icons.add_alert_rounded,
                            color: Color(0xFFD97706),
                          ),
                        ),
                        IconButton(
                          tooltip: isKn ? 'ತೆಗೆದುಹಾಕಿ' : 'Remove',
                          onPressed: () => AppConfigService.instance
                              .toggleWatchlistSymbol(item.symbol),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 8),
              const SebiComplianceFooter(padding: EdgeInsets.only(top: 8)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAlertsTab(String lang) {
    final isKn = lang == 'kn';
    return ValueListenableBuilder<List<SmartAlertItem>>(
      valueListenable: AppConfigService.instance.alertsNotifier,
      builder: (context, alerts, _) {
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isKn
                          ? 'ಸಕ್ರಿಯ ಅಲರ್ಟ್‌ಗಳು (${alerts.length})'
                          : 'Active Alerts (${alerts.length})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openCreateAlertSheet(lang),
                    icon: const Icon(Icons.notifications_active_outlined, size: 16),
                    label: Text(
                      isKn ? 'ಹೊಸ ಅಲರ್ಟ್' : 'New Alert',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (alerts.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.notifications_none_rounded,
                        size: 36,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isKn ? 'ಯಾವುದೇ ಅಲರ್ಟ್‌ಗಳಿಲ್ಲ' : 'No Smart Alerts yet',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isKn
                            ? 'ಬೆಲೆ ಮೇಲಕ್ಕೆ/ಕೆಳಕ್ಕೆ, ಫಲಿತಾಂಶ ಫೈಲಿಂಗ್ ಅಥವಾ ಸಂಶೋಧನಾ ಅಪ್‌ಡೇಟ್ ಅಲರ್ಟ್‌ಗಳನ್ನು ರಚಿಸಿ.'
                            : 'Set Price Above, Price Below, Results Filing, or Research Update alerts for any NSE/BSE stock.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...alerts.map((alert) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 19,
                          backgroundColor: const Color(0xFFFEF3C7),
                          child: Icon(
                            alert.requiresTargetPrice
                                ? Icons.currency_rupee_rounded
                                : Icons.event_note_rounded,
                            size: 18,
                            color: const Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    alert.symbol,
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE0F2FE),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      alert.typeLabelFor(lang),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0369A1),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (alert.targetPrice != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    '${isKn ? 'ಗುರಿ ಬೆಲೆ' : 'Target'}: ₹${alert.targetPrice!.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                ),
                              if (alert.note.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    alert.note,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isKn ? 'ಚಾರ್ಟ್' : 'Chart',
                          onPressed: () => StockChartSheet.open(
                            context,
                            symbol: alert.symbol,
                            exchange: alert.exchange,
                          ),
                          icon: const Icon(
                            Icons.candlestick_chart_rounded,
                            size: 20,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                        IconButton(
                          tooltip: isKn ? 'ಅಳಿಸಿ' : 'Delete Alert',
                          onPressed: () =>
                              AppConfigService.instance.deleteAlert(alert.id),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 8),
              const SebiComplianceFooter(padding: EdgeInsets.only(top: 8)),
            ],
          ),
        );
      },
    );
  }
}
