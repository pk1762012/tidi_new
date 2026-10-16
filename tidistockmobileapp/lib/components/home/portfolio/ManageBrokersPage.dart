import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'BrokerAuthPage.dart';
import 'BrokerCredentialPage.dart';
import 'BrokerSelectionPage.dart' show showAngelOneCautionaryWarning;
import 'Phase3SdkConnectScreen.dart';
import 'package:tidistockmobileapp/widgets/SecondStaticIp.dart';

bool get _useSdkBrokerFlow {
  final value = (dotenv.env['USE_SDK_BROKER_FLOW'] ?? '').trim().toLowerCase();
  return value == 'true' || value == '1' || value == 'yes';
}

class ManageBrokersPage extends StatefulWidget {
  final String email;

  const ManageBrokersPage({super.key, required this.email});

  @override
  State<ManageBrokersPage> createState() => _ManageBrokersPageState();
}

class _ManageBrokersPageState extends State<ManageBrokersPage> {
  List<BrokerConnection> connectedBrokers = [];
  bool loading = true;
  String? _actionBroker; // broker currently being acted on
  bool _brokersChanged = false;

  @override
  void initState() {
    super.initState();
    _fetchBrokers();
  }

  Future<void> _fetchBrokers() async {
    setState(() => loading = true);
    try {
      final response =
          await AqApiService.instance.getConnectedBrokers(widget.email);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final all = BrokerConnection.parseApiResponse(data);
        setState(() {
          // Only show brokers that are actually connected (filter out disconnected/DummyBroker)
          connectedBrokers = all
              .where((b) => b.isConnected && b.broker != 'DummyBroker')
              .toList();
          loading = false;
        });
      } else {
        setState(() => loading = false);
      }
    } catch (_) {
      setState(() => loading = false);
    }
  }

  /// Get set of connected broker names (lowercase) for filtering
  Set<String> get _connectedBrokerNames =>
      connectedBrokers.map((b) => b.broker.toLowerCase()).toSet();

  /// All brokers from registry that are NOT currently connected
  List<BrokerConfig> get _availableBrokers => BrokerRegistry.brokers
      .where((config) => !_connectedBrokerNames.contains(config.name.toLowerCase()))
      .toList();

  /// Switch to a different broker by going through the full auth flow.
  /// Matching prod behaviour: switching requires re-authentication so that
  /// the user document's user_broker + credentials are updated via
  /// PUT connect-broker, then changeBrokerModelPortfolio is called in
  /// BrokerAuthPage/BrokerCredentialPage._onConnectionSuccess().
  Future<void> _switchPrimary(BrokerConnection broker) async {
    HapticFeedback.mediumImpact();
    final config = BrokerRegistry.getByName(broker.broker);
    if (config == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unknown broker: ${broker.broker}')),
        );
      }
      return;
    }
    // Navigate to broker auth flow — same as reconnect / new connection.
    // _onConnectionSuccess inside the auth page handles:
    //   1. PUT connect-broker (updates user credentials + user_broker)
    //   2. POST change_broker_model_pf (updates model portfolios)
    //   3. ReviewBrokerRecordsSheet (migrate records from old broker)
    await _navigateToBrokerAuth(config);
  }

  Future<void> _removeBroker(BrokerConnection broker) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Remove Broker'),
        content: Text(
            'Are you sure you want to disconnect ${broker.broker}? You will need to reconnect to trade.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    HapticFeedback.mediumImpact();
    setState(() => _actionBroker = broker.broker);

    try {
      final result = await AqApiService.instance.disconnectBroker(
        email: widget.email,
        broker: broker.broker,
      );
      debugPrint(
        '[ManageBrokers] disconnect ${broker.broker} ok=${result.ok} '
        'partial=${result.partial} status=${result.statusCode}',
      );

      // Caches are invalidated either way: on success the row is gone, and on
      // failure a stale cache would hide the fact that it is still connected.
      CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
      CacheService.instance.invalidateByPrefix('aq/');
      AqApiService.instance.invalidateUserCache();

      // The authoritative removal failed. Previously this path cleared the row
      // and showed a green "disconnected" toast anyway, so the customer
      // believed it had worked until the broker reappeared (2026-09-18). Tell
      // them, re-read the real state, and leave the list as the server has it.
      if (!result.ok) {
        if (mounted) {
          setState(() => _actionBroker = null);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                result.partial
                    ? '${broker.broker} may be only partly disconnected. '
                          'Please check and try again.'
                    : 'Could not disconnect ${broker.broker}. Please try again.',
              ),
              backgroundColor: Colors.orange.shade800,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        _fetchBrokers();
        return;
      }

      // Remove the broker from local state immediately so the UI updates
      _brokersChanged = true;
      setState(() {
        connectedBrokers.removeWhere(
            (b) => b.broker.toLowerCase() == broker.broker.toLowerCase());
      });

      // DELIBERATELY NOT setting the "no broker" preference here.
      //
      // That flag means "the customer chose to continue WITHOUT a broker" —
      // `_handleContinueWithoutBroker` below is its only legitimate writer,
      // and RebalanceReviewPage reads it to decide whether to offer the broker
      // picker. Setting it on a DISCONNECT made the two indistinguishable: a
      // customer who removed Zerodha was treated as having opted out, so
      // accepting a rebalance never offered to connect a broker and dropped
      // them straight onto the buy list (2026-09-18 report). Clear it instead
      // — having no broker is not the same as wanting none.
      if (connectedBrokers.isEmpty) {
        await AqApiService.instance.setNoBrokerPreference(false);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${broker.broker} disconnected'),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }

      // Refresh from server to sync
      await _fetchBrokers();
    } catch (e) {
      debugPrint('[ManageBrokers] disconnect error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Network error. Please try again.')),
        );
      }
    } finally {
      setState(() => _actionBroker = null);
    }
  }

  void _reconnectBroker(BrokerConnection broker) async {
    final config = BrokerRegistry.getByName(broker.broker);
    if (config == null) return;
    await _navigateToBrokerAuth(config);
  }

  /// Connect a new broker from the available list
  void _connectNewBroker(BrokerConfig config) async {
    HapticFeedback.mediumImpact();
    // Angel One rejects exchange-cautionary-listed stocks over its API. Warn
    // on a first connect only; reconnects and broker switches already saw it.
    if (config.key == 'angelone') {
      final proceed = await showAngelOneCautionaryWarning(context);
      if (!proceed || !mounted) return;
    }
    await _navigateToBrokerAuth(config);
  }

  /// Shared navigation to broker auth/credential page
  Future<void> _navigateToBrokerAuth(BrokerConfig config) async {
    bool? result;
    // Personal SmartAPI setup is owned by the SDK flow, including reconnects.
    if (_useSdkBrokerFlow || config.key == 'angelone') {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              Phase3SdkConnectScreen(email: widget.email, brokerConfig: config),
        ),
      );
    } else if (config.authType == BrokerAuthType.oauth) {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => BrokerAuthPage(
            email: widget.email,
            brokerName: config.name,
          ),
        ),
      );
    } else {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => BrokerCredentialPage(
            email: widget.email,
            brokerConfig: config,
          ),
        ),
      );
    }

    if (result == true) {
      CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
      // Clear "no broker" preference since user just connected one
      AqApiService.instance.setNoBrokerPreference(false);
      _fetchBrokers();
    }
  }

  bool _withoutBrokerLoading = false;

  /// Handle "Continue without connecting broker" — matching prod AllBrokerList.js
  Future<void> _handleContinueWithoutBroker() async {
    setState(() => _withoutBrokerLoading = true);
    try {
      await AqApiService.instance.saveNoBrokerRequired(widget.email);
      await AqApiService.instance.changeBrokerModelPortfolio(
        email: widget.email,
        broker: 'DummyBroker',
      );
      await AqApiService.instance.setNoBrokerPreference(true);
      AqApiService.instance.invalidateUserCache();
      CacheService.instance.invalidate('aq/user/brokers:${widget.email}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Preference saved. You can execute trades manually.'),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      if (mounted) setState(() => _withoutBrokerLoading = false);
    }
  }

  Widget _continueWithoutBrokerButton() {
    return GestureDetector(
      onTap: _withoutBrokerLoading ? null : _handleContinueWithoutBroker,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade300, width: 1.5),
        ),
        child: Center(
          child: _withoutBrokerLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.grey.shade700,
                  ),
                )
              : Text(
                  "Continue without connecting broker",
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _brokersChanged);
      },
      child: CustomScaffold(
        allowBackNavigation: true,
        displayActions: false,
        imageUrl: null,
        menu: "Manage Connections",
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final available = _availableBrokers;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // ── Connected Brokers Section ──
        if (connectedBrokers.isNotEmpty) ...[
          _sectionHeader("Connected Brokers", Icons.check_circle_outline, Colors.green),
          const SizedBox(height: 8),
          ...connectedBrokers.expand((broker) => [
                _connectedBrokerCard(broker),
                // Second whitelisted IP (backup); renders nothing when not applicable.
                BackupStaticIpCard(brokerName: broker.broker, email: widget.email),
              ]),
          const SizedBox(height: 24),
        ],

        // ── Continue without broker option ──
        _continueWithoutBrokerButton(),
        const SizedBox(height: 24),

        // ── Available Brokers Section ──
        _sectionHeader("Add New Broker", Icons.add_circle_outline, Colors.blue.shade700),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            "Connect a new broker to start trading",
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
          ),
        ),
        if (available.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                "All brokers are already connected",
                style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              childAspectRatio: 0.85,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: available.length,
            itemBuilder: (context, index) =>
                _availableBrokerCard(available[index]),
          ),
      ],
    );
  }

  Widget _sectionHeader(String title, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.grey.shade800,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Connected broker card (existing functionality)
  // ---------------------------------------------------------------------------

  Widget _buildBrokerLogo(String brokerName, {double size = 42}) {
    final config = BrokerRegistry.getByName(brokerName);
    if (config != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          config.logoAsset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _letterIcon(brokerName, size: size),
        ),
      );
    }
    return _letterIcon(brokerName, size: size);
  }

  Widget _letterIcon(String name, {double size = 42}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: Text(
          name.isNotEmpty ? name[0] : '?',
          style: TextStyle(
              fontSize: size * 0.48,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade700),
        ),
      ),
    );
  }

  Widget _connectedBrokerCard(BrokerConnection broker) {
    final isActive = broker.isPrimary;
    final isActing = _actionBroker == broker.broker;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive ? Colors.green.shade300 : Colors.grey.shade200,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          _buildBrokerLogo(broker.broker),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      broker.broker,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "Active",
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.green.shade700),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  broker.isEffectivelyConnected
                      ? "Connected"
                      : broker.isTokenExpired
                          ? "Session expired — reconnect required"
                          : broker.isExpired
                              ? "Session expired"
                              : broker.status,
                  style: TextStyle(
                    fontSize: 12,
                    color: broker.isEffectivelyConnected
                        ? Colors.green
                        : (broker.isTokenExpired || broker.isExpired)
                            ? Colors.orange
                            : Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          if (isActing)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            if (broker.isTokenExpired || broker.isExpired)
              TextButton(
                onPressed: () => _reconnectBroker(broker),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: Colors.orange.shade700,
                ),
                child: const Text("Reconnect",
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              )
            else if (!isActive)
              TextButton(
                onPressed: () => _switchPrimary(broker),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text("Switch",
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            TextButton(
              onPressed: () => _removeBroker(broker),
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: Colors.red.shade600,
              ),
              child: const Text("Disconnect",
                  style:
                      TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Available (not connected) broker card
  // ---------------------------------------------------------------------------

  Widget _availableBrokerCard(BrokerConfig config) {
    return GestureDetector(
      onTap: () => _connectNewBroker(config),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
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
                width: 36,
                height: 36,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => _letterIcon(config.name, size: 36),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              config.name,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              "Connect",
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Colors.blue.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
