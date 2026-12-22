import 'package:tidistockmobileapp/widgets/app_sheet.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:tidistockmobileapp/widgets/ddpi_declaration_sheet.dart';
import 'package:tidistockmobileapp/widgets/sheet_notice.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/models/model_portfolio.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import 'BrokerAuthPage.dart';
import 'BrokerCredentialPage.dart';
import 'InvestmentModal.dart';
import 'ManageBrokersPage.dart';
import 'Phase3SdkConnectScreen.dart';

bool get _useSdkBrokerFlow {
  final value = (dotenv.env['USE_SDK_BROKER_FLOW'] ?? '').trim().toLowerCase();
  return value == 'true' || value == '1' || value == 'yes';
}

/// Shows the Angel One pre-connect cautionary-listing warning sheet.
///
/// Returns `true` if the user acknowledges and wants to proceed with
/// the connect, `false` if they back out (Cancel button or dismiss
/// the sheet by tapping the scrim).
///
/// 2026-05-01 user-reported: when an Angel One user runs a rebalance
/// that includes a stock currently flagged as cautionary by the
/// exchange, the broker silently rejects ONLY those stocks while
/// placing the rest. The Trade Details screen then shows a confusing
/// mix of green PLACED rows + a red FAILED row + a "place these
/// manually in your broker app" cautionary banner. Telling the user
/// up-front — at the moment they connect Angel One — that this
/// limitation is broker-side (not an app bug) and that they'll need
/// to place such stocks manually in the Angel One app sets the right
/// expectation BEFORE the rebalance, instead of after.
///
/// Why Angel One specifically and not the other 13 brokers: the
/// cautionary-stock policy is a published Angel One restriction
/// (Angel One's API docs explicitly list it), and it's the broker
/// where this issue has actually been reported. Other brokers
/// either accept cautionary orders + flag them at the order-book
/// level, or use a different rejection path that the rebalance
/// flow handles transparently.
Future<bool> showAngelOneCautionaryWarning(BuildContext context) async {
  final ack = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    isDismissible: true,
    enableDrag: true,
    builder: (ctx) => Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.info_outline,
                    color: Color(0xFF92400E),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Before connecting Angel One',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F2937),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Cautionary-listed stocks',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1F2937),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Angel One does not allow stocks under "Exchange '
              'Cautionary Listing" to be placed through the broker '
              'API. If your portfolio includes such stocks during a '
              'rebalance, they will be skipped automatically — you\'ll '
              'need to place those orders manually inside the Angel '
              'One app or web platform.',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                border: Border.all(color: const Color(0xFFBFDBFE)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_outline,
                          size: 16, color: Color(0xFF1E40AF)),
                      SizedBox(width: 6),
                      Text(
                        'What this means for you',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1E40AF),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    '• Most rebalance orders go through normally.\n'
                    '• Orders for cautionary stocks (like some '
                    'small-caps or stocks under exchange surveillance) '
                    'will be marked as needing manual placement.\n'
                    '• You\'ll see exactly which stocks need manual '
                    'placement in the Trade Details screen after the '
                    'rebalance runs.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF1D4ED8),
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: Colors.grey.shade400),
                      foregroundColor: Colors.grey.shade700,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: const Color(0xFF1A237E),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Got it — Connect Angel One',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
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
  return ack == true;
}

class BrokerSelectionPage extends StatefulWidget {
  final String email;
  final ModelPortfolio? portfolio;

  /// When true, renders as modal content (no scaffold).
  /// When false (default), renders as a full page with CustomScaffold.
  final bool asModal;

  /// ScrollController from DraggableScrollableSheet — MUST be attached to the
  /// inner scrollable so the sheet can coordinate gestures properly.
  final ScrollController? scrollController;

  /// When true, shows "Continue without connecting broker" option
  /// matching AllBrokerList.js: the button now shows when
  /// [onContinueWithoutBroker] is non-null (matching prod's check on
  /// handleAcceptRebalance being defined, rather than a separate boolean).
  /// Kept for backward compatibility but defaults to true.
  final bool showContinueWithoutBroker;

  /// Callback when user chooses to continue without broker (DummyBroker flow).
  /// When non-null, the "Continue without broker" button is shown
  /// (matching prod AllBrokerList.js handleAcceptRebalance truthy check).
  final VoidCallback? onContinueWithoutBroker;

  const BrokerSelectionPage({
    super.key,
    required this.email,
    this.portfolio,
    this.asModal = false,
    this.scrollController,
    this.showContinueWithoutBroker = true,
    this.onContinueWithoutBroker,
  });

  /// Opens broker selection as a modal bottom sheet (matching rgx_app style).
  /// Returns a [BrokerConnection] if the user successfully connects, or null.
  static Future<BrokerConnection?> show(BuildContext context, {required String email, ModelPortfolio? portfolio}) {
    return showAppSheet<BrokerConnection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, scrollController) => BrokerSelectionPage(
          email: email,
          portfolio: portfolio,
          asModal: true,
          scrollController: scrollController,
        ),
      ),
    );
  }

  @override
  State<BrokerSelectionPage> createState() => _BrokerSelectionPageState();
}

class _BrokerSelectionPageState extends State<BrokerSelectionPage> {
  List<BrokerConnection> connectedBrokers = [];
  bool loading = true;
  bool _withoutBrokerLoading = false;

  @override
  void initState() {
    super.initState();
    _fetchConnectedBrokers();
  }

  Future<void> _fetchConnectedBrokers() async {
    try {
      final response = await AqApiService.instance
          .getConnectedBrokers(widget.email)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          connectedBrokers = BrokerConnection.parseApiResponse(data);
          loading = false;
        });
      } else {
        setState(() => loading = false);
      }
    } catch (_) {
      setState(() => loading = false);
    }
  }

  BrokerConnection? _getConnection(String brokerName) {
    try {
      return connectedBrokers.firstWhere(
        (b) => b.broker.toLowerCase() == brokerName.toLowerCase(),
      );
    } catch (_) {
      return null;
    }
  }

  void _onBrokerTap(BrokerConfig brokerConfig) async {
    HapticFeedback.mediumImpact();
    final connection = _getConnection(brokerConfig.name);

    // If already connected with valid token AND we have credentials — return
    // it to the caller. The /api/user/brokers response may not include
    // jwtToken for security, so also verify credentials are present before
    // short-circuiting. Without jwtToken the connection is unusable.
    final hasCredentials = connection != null &&
        (connection.jwtToken ?? '').isNotEmpty;
    if (hasCredentials && connection!.isEffectivelyConnected) {
      debugPrint('[BrokerSelection] ${brokerConfig.name} connected with valid credentials, returning');
      if (!mounted) return;
      Navigator.pop(context, connection);
      return;
    }

    // Token expired, missing credentials, or not connected — proceed to auth
    if (connection != null) {
      debugPrint('[BrokerSelection] ${brokerConfig.name} needs (re)connection: status=${connection.status}, hasToken=${(connection.jwtToken ?? '').isNotEmpty}, expired=${connection.isTokenExpired}');
    }

    if (!mounted) return;

    // Push auth page ON TOP of the modal — it renders above the bottom sheet.
    // Do NOT pop the modal first: the caller awaits BrokerSelectionPage.show()
    // and needs a BrokerConnection result to continue the rebalance flow.
    // Angel One rejects exchange-cautionary-listed stocks over its API. Say so
    // before a FIRST connect; a reconnect (existing connection) already saw it.
    if (brokerConfig.key == 'angelone' && connection == null) {
      final proceed = await showAngelOneCautionaryWarning(context);
      if (!proceed || !mounted) return;
    }

    bool? result;
    // Angel One's retired shared-key legacy page cannot register personal keys.
    if (_useSdkBrokerFlow || brokerConfig.key == 'angelone') {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => Phase3SdkConnectScreen(
            email: widget.email,
            brokerConfig: brokerConfig,
          ),
        ),
      );
    } else if (brokerConfig.authType == BrokerAuthType.oauth) {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => BrokerAuthPage(
            email: widget.email,
            brokerName: brokerConfig.name,
          ),
        ),
      );
    } else {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => BrokerCredentialPage(
            email: widget.email,
            brokerConfig: brokerConfig,
          ),
        ),
      );
    }

    // Auth page returned — we're back in the modal
    if (result == true) {
      // Broker connected successfully — clear "no broker" preference
      AqApiService.instance.setNoBrokerPreference(false);
      // Refresh and return the connection. The SDK lane has already
      // verified persistence (Phase3SdkConnectScreen._verifyPersisted), so
      // the canonical brokers list is expected to carry the new slot; one
      // bounded re-read absorbs a transient miss.
      final newConnection = await _readConnectionAfterConnect(brokerConfig);
      if (!mounted) return;
      if (newConnection != null) {
        // Plan item 4: ask once about DDPI right after connecting. Never
        // blocks; dismissing or a failed save continues normally.
        await maybeAskDdpiDeclaration(
          context,
          email: widget.email,
          broker: newConnection.broker,
        );
        if (!mounted) return;
        Navigator.pop(context, newConnection);
        return;
      }
      // Do NOT fabricate a credential-less "connected" stub here. A broker
      // WebView login is not a saved connection (2026-09-17 — RN port
      // 1d5a943): handing the rebalance flow a credential-less stub let it
      // advance with the new broker in local state while the database
      // still named the old one, then block at "Login to <broker>". Stay
      // in the modal so the customer can retry; the rebalance-entry gate
      // re-reads canonical state before any order path.
      showSheetNotice(
        context,
        '${brokerConfig.name} login completed, but the saved connection '
        'could not be confirmed yet. Please tap ${brokerConfig.name} '
        'again to retry.',
        backgroundColor: Colors.orange.shade800,
        duration: const Duration(seconds: 7),
      );
    }
    // If result != true (user cancelled auth), stay in modal so they can pick another broker
  }

  /// Re-read `/api/user/brokers` after a successful connect and return the
  /// connected slot for [brokerConfig]. Retries the idempotent read once
  /// (never the OAuth exchange) to absorb a transient miss. Returns null
  /// when the slot is still absent — the caller must not proceed on that.
  Future<BrokerConnection?> _readConnectionAfterConnect(
    BrokerConfig brokerConfig,
  ) async {
    for (var attempt = 0; attempt < 2; attempt += 1) {
      CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
      await _fetchConnectedBrokers();
      if (!mounted) return null;
      final match = connectedBrokers
          .where((b) =>
              b.broker.toLowerCase() == brokerConfig.name.toLowerCase() &&
              b.isConnected)
          .firstOrNull;
      if (match != null) return match;
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }
    return null;
  }

  /// Handle "Continue without connecting broker" — saves DummyBroker preference.
  /// Matching prod AllBrokerList.js handleContinueWithoutBrokerSave +
  /// connectBroker.js handleContinueWithoutBroker logic:
  ///   1. PUT comms/no-broker-required/save
  ///   2. POST rebalance/change_broker_model_pf → DummyBroker
  Future<void> _handleContinueWithoutBroker() async {
    setState(() => _withoutBrokerLoading = true);
    try {
      // Step 1: Mark user as not needing a broker (matching prod)
      final noBrokerResp = await AqApiService.instance.saveNoBrokerRequired(widget.email);
      if (noBrokerResp.statusCode != 200) {
        throw Exception('Failed to save no-broker preference');
      }
      // Step 2: Switch model portfolios to DummyBroker
      final changeResp = await AqApiService.instance.changeBrokerModelPortfolio(
        email: widget.email,
        broker: 'DummyBroker',
      );
      if (changeResp.statusCode != 200) {
        throw Exception('Failed to set DummyBroker');
      }
      // Step 3: Save local preference so rebalance gate works
      await AqApiService.instance.setNoBrokerPreference(true);
      if (widget.onContinueWithoutBroker != null) {
        widget.onContinueWithoutBroker!();
      } else if (mounted) {
        // Return a special "DummyBroker" connection to the caller
        Navigator.pop(context, BrokerConnection(
          id: '',
          broker: 'DummyBroker',
          clientCode: '',
          status: 'connected',
        ));
      }
    } catch (e) {
      if (mounted) {
        showSheetNotice(
          context,
          'Unable to continue without broker. Please try again.',
          backgroundColor: Colors.red.shade700,
        );
      }
    } finally {
      if (mounted) setState(() => _withoutBrokerLoading = false);
    }
  }

  void _openManageBrokers() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManageBrokersPage(email: widget.email),
      ),
    );
    // Refresh after returning from manage page
    _fetchConnectedBrokers();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.asModal) return _buildModalContent();
    return _buildFullPage();
  }

  // ---------------------------------------------------------------------------
  // Full-page version (used from profile page / direct navigation)
  // ---------------------------------------------------------------------------

  Widget _buildFullPage() {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "Connect Broker",
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                // Manage Connected Brokers link
                if (connectedBrokers.any((b) => b.isConnected))
                  GestureDetector(
                    onTap: _openManageBrokers,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.blue.shade100),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.settings, size: 18, color: Colors.blue.shade600),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "Manage Connected Brokers",
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade700),
                            ),
                          ),
                          Icon(Icons.chevron_right, size: 20, color: Colors.blue.shade400),
                        ],
                      ),
                    ),
                  ),

                // SEBI disclaimer (matching AllBrokerList.js BrokerDisclaimer)
                _brokerDisclaimer(),

                // Header text (matching AllBrokerList.js)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    "Select your broker for connection",
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.black87),
                    textAlign: TextAlign.center,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    "For seamless execution post your approval, please connect your broker",
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.4),
                    textAlign: TextAlign.center,
                  ),
                ),

                // Broker grid
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 0.9,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: BrokerRegistry.brokers.length,
                  itemBuilder: (context, index) {
                    final config = BrokerRegistry.brokers[index];
                    return _brokerCard(config, darkMode: false);
                  },
                ),

                // "Continue without connecting broker" button (matching AllBrokerList.js)
                if (widget.showContinueWithoutBroker || widget.onContinueWithoutBroker != null) ...[
                  const SizedBox(height: 20),
                  _continueWithoutBrokerButton(),
                ],
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal bottom sheet version (matching rgx_app BrokerSelectionModal)
  // ---------------------------------------------------------------------------

  Widget _buildModalContent() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF002651),
            Color(0xFF003572),
            Color(0xFF0053B1),
          ],
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: loading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(60),
                child: CircularProgressIndicator(color: Colors.white),
              ),
            )
          : Column(
              children: [
                // Drag handle
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.chevron_left, color: Colors.white, size: 28),
                      ),
                      const Expanded(
                        child: Text(
                          "Select your broker for connection",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Scrollable content
                Expanded(
                  child: ListView(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [
                      // Important notice box (amber border)
                      Container(
                        padding: const EdgeInsets.all(16),
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.3),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFFB800), width: 2),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Important:",
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFFB800),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...[
                              "Actions and decisions are solely yours.",
                              "RA doesn't control or influence your action.",
                              "RA isn't responsible for your outcome.",
                              "You act independently on the broker platform.",
                            ].map((text) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    "• $text",
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Colors.white,
                                      height: 1.5,
                                    ),
                                  ),
                                )),
                          ],
                        ),
                      ),

                      // 4-column broker grid
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          childAspectRatio: 0.85,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 14,
                        ),
                        itemCount: BrokerRegistry.brokers.length,
                        itemBuilder: (context, index) {
                          final config = BrokerRegistry.brokers[index];
                          return _brokerCard(config, darkMode: true);
                        },
                      ),

                      // "Continue without connecting broker" (matching AllBrokerList.js)
                      if (widget.showContinueWithoutBroker || widget.onContinueWithoutBroker != null) ...[
                        const SizedBox(height: 24),
                        _continueWithoutBrokerButton(darkMode: true),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Broker card widget
  // ---------------------------------------------------------------------------

  /// SEBI Disclaimer matching AllBrokerList.js BrokerDisclaimer component.
  Widget _brokerDisclaimer() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.amber.shade50, Colors.yellow.shade50],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.amber.shade200, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Colors.amber.shade100,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Icon(Icons.warning_amber_rounded, size: 20, color: Colors.amber.shade700),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Important Disclaimer",
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.amber.shade900)),
                const SizedBox(height: 6),
                ...["Actions and decisions are solely yours",
                    "RA does not control or influence your action",
                    "RA isn't responsible for any outcome",
                    "You act independently on the broker platform",
                ].map((text) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("• ", style: TextStyle(fontSize: 12, color: Colors.amber.shade800)),
                      Expanded(
                        child: Text(text,
                          style: TextStyle(fontSize: 12, color: Colors.amber.shade800, height: 1.4)),
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () {
                    // Open SEBI RA Regulations link
                    // Note: url_launcher would be used in production
                  },
                  child: Row(
                    children: [
                      Icon(Icons.open_in_new, size: 14, color: Colors.amber.shade700),
                      const SizedBox(width: 4),
                      Text("View SEBI Research Analyst Regulations",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.amber.shade700,
                        )),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Continue without connecting broker" button matching AllBrokerList.js.
  Widget _continueWithoutBrokerButton({bool darkMode = false}) {
    return GestureDetector(
      onTap: _withoutBrokerLoading ? null : _handleContinueWithoutBroker,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: darkMode ? Colors.white.withOpacity(0.1) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: darkMode ? Colors.white.withOpacity(0.3) : Colors.grey.shade200,
            width: 2,
          ),
          boxShadow: darkMode ? null : [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: _withoutBrokerLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: darkMode ? Colors.white : Colors.grey.shade700,
                  ),
                )
              : Text(
                  "Continue without connecting broker",
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: darkMode ? Colors.white : Colors.grey.shade700,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _brokerCard(BrokerConfig config, {bool darkMode = false}) {
    final connection = _getConnection(config.name);
    final isConnected = connection?.isEffectivelyConnected ?? false;

    return GestureDetector(
      onTap: () => _onBrokerTap(config),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(darkMode ? 16 : 14),
          border: darkMode
              ? null
              : Border.all(
                  color: isConnected ? Colors.green.shade300 : Colors.grey.shade200,
                  width: 1.5,
                ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(darkMode ? 0.15 : 0.04),
              blurRadius: darkMode ? 6 : 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                config.logoAsset,
                width: darkMode ? 36 : 42,
                height: darkMode ? 36 : 42,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Container(
                  width: darkMode ? 36 : 42,
                  height: darkMode ? 36 : 42,
                  decoration: BoxDecoration(
                    color: isConnected
                        ? Colors.green.withOpacity(0.1)
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      config.iconLetter,
                      style: TextStyle(
                        fontSize: darkMode ? 16 : 20,
                        fontWeight: FontWeight.w800,
                        color: isConnected ? Colors.green : Colors.grey.shade700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: darkMode ? 6 : 8),
            Text(
              config.name,
              style: TextStyle(
                fontSize: darkMode ? 10 : 11,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (!darkMode) ...[
              const SizedBox(height: 4),
              Text(
                isConnected
                    ? "Connected"
                    : (connection != null &&
                            connection.isConnected &&
                            connection.isTokenExpired)
                        ? "Reconnect"
                        : "Connect",
                style: TextStyle(
                  fontSize: 10,
                  color: isConnected
                      ? Colors.green
                      : (connection != null &&
                              connection.isConnected &&
                              connection.isTokenExpired)
                          ? Colors.orange
                          : Colors.grey,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
