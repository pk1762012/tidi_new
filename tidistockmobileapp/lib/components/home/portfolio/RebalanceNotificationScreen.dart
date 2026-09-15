import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';

import 'BrokerAuthPage.dart';
import 'BrokerCredentialPage.dart';
import 'BrokerSelectionPage.dart';
import 'canonical_rebalance_flow.dart';
import 'package:tidistockmobileapp/models/broker_config.dart';
import 'package:tidistockmobileapp/models/broker_connection.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/service/CacheService.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class RebalanceNotificationScreen extends StatefulWidget {
  final String modelName;
  final String advisorName;
  final List<Map<String, dynamic>> trades;
  final String? modelId;
  final String? uniqueId;

  const RebalanceNotificationScreen({
    super.key,
    required this.modelName,
    required this.advisorName,
    required this.trades,
    this.modelId,
    this.uniqueId,
  });

  @override
  State<RebalanceNotificationScreen> createState() =>
      _RebalanceNotificationScreenState();
}

class _RebalanceNotificationScreenState
    extends State<RebalanceNotificationScreen> {
  bool _isExpanded = false;
  bool _isLoading = false;
  String? _userEmail;
  BrokerConnection? _brokerConnection;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final email = await const FlutterSecureStorage().read(key: 'user_email');
    if (mounted) {
      setState(() {
        _userEmail = email;
      });
    }
    // Preload the broker only. The canonical portfolio/recommendation is
    // resolved when the customer continues, so a delayed notification can
    // never execute stale payload trades.
    if (email != null && email.isNotEmpty) {
      await _checkBrokerConnection(email);
    }
  }

  Future<void> _checkBrokerConnection(String email) async {
    try {
      // Check user-level broker status first (matching prod refreshBrokerStatus)
      final userDetails = await AqApiService.instance.getUserDetails(email);
      final currentBroker = userDetails?['user_broker'];
      final brokerStatus = userDetails?['connect_broker_status'];

      // If broker is undefined/DummyBroker or status not connected, skip
      if (currentBroker == null ||
          currentBroker == 'DummyBroker' ||
          brokerStatus != 'connected') {
        return;
      }

      final response = await AqApiService.instance.getConnectedBrokers(email);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = json.decode(response.body);
        final connections = BrokerConnection.parseApiResponse(
          data is Map<String, dynamic> ? data : {'data': data},
        );
        // Find the primary broker, or first effectively connected one (exclude DummyBroker)
        final primary = connections
            .where(
              (b) =>
                  b.isPrimary &&
                  b.isEffectivelyConnected &&
                  b.broker != 'DummyBroker',
            )
            .toList();
        final connected = connections
            .where((b) => b.isEffectivelyConnected && b.broker != 'DummyBroker')
            .toList();
        final broker = primary.isNotEmpty
            ? primary.first
            : (connected.isNotEmpty ? connected.first : null);
        if (broker != null && mounted) {
          setState(() => _brokerConnection = broker);
        }
      }
    } catch (e) {
      debugPrint('[RebalanceNotification] Error checking broker: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: "Rebalance Alert",
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildHeaderCard(),
              const SizedBox(height: 16),
              _buildPortfolioDetails(),
              const SizedBox(height: 16),
              if (widget.trades.isNotEmpty) ...[_buildTradesSection()],
              const SizedBox(height: 16),
              _buildBrokerSection(),
            ],
          ),
        ),
        _buildBottomActions(),
      ],
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.blue.shade700, Colors.blue.shade900],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.sync_alt_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  "Portfolio Rebalance Alert",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            "Your portfolio \"${widget.modelName}\" has received a new rebalance update.",
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          if (widget.advisorName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              "Advisor: ${widget.advisorName}",
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPortfolioDetails() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Portfolio Details",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          _detailRow("Portfolio Name", widget.modelName),
          _detailRow(
            "Rebalance Date",
            DateFormat("dd MMM yyyy, HH:mm").format(DateTime.now()),
          ),
          _detailRow("Calculation", "Verified live before execution"),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildTradesSection() {
    final tradesToShow = _isExpanded
        ? widget.trades
        : widget.trades.take(5).toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "Notification Preview",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                if (widget.trades.length > 5)
                  TextButton(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      setState(() => _isExpanded = !_isExpanded);
                    },
                    child: Text(
                      _isExpanded
                          ? "Show Less"
                          : "Show All (${widget.trades.length})",
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              "These notification details are informational. The latest stocks and quantities will be recalculated from your canonical portfolio before you can accept.",
              style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.4),
            ),
          ),
          const Divider(height: 1),
          ...tradesToShow.map((trade) => _buildTradeItem(trade)),
        ],
      ),
    );
  }

  Widget _buildTradeItem(Map<String, dynamic> trade) {
    final symbol = trade['symbol'] ?? trade['Symbol'] ?? 'N/A';
    final action = (trade['action'] ?? trade['Action'] ?? 'BUY')
        .toString()
        .toUpperCase();
    final price = trade['price'] ?? trade['Price'] ?? 0.0;
    final quantity = trade['quantity'] ?? trade['Quantity'] ?? 0;
    final exchange = trade['exchange'] ?? trade['Exchange'] ?? 'NSE';

    final isBuy = action == 'BUY';
    final actionColor = isBuy ? Colors.green : Colors.red;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.grey.shade100)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: actionColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isBuy ? Icons.add_circle_outline : Icons.remove_circle_outline,
              color: actionColor,
              size: 20,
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
                      symbol,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: actionColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        action,
                        style: TextStyle(
                          color: actionColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  "$exchange \u2022 Qty: $quantity",
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                "₹${NumberFormat('#,##0.00').format(price)}",
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              Text(
                "Total: ₹${NumberFormat('#,##0').format(price * quantity)}",
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBrokerSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Broker Connection",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          if (_brokerConnection != null) ...[
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _brokerConnection!.isTokenExpired
                        ? Colors.orange.withOpacity(0.1)
                        : Colors.green.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _brokerConnection!.isTokenExpired
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle,
                    color: _brokerConnection!.isTokenExpired
                        ? Colors.orange
                        : Colors.green,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _brokerConnection!.broker,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        _brokerConnection!.isTokenExpired
                            ? 'Session expired — please reconnect'
                            : (_brokerConnection!.clientCode ?? 'Connected'),
                        style: TextStyle(
                          fontSize: 12,
                          color: _brokerConnection!.isTokenExpired
                              ? Colors.orange
                              : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_brokerConnection!.isTokenExpired)
                  TextButton(
                    onPressed: _reconnectBroker,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.orange.shade700,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      "Reconnect",
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange.shade700,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    "No broker connected. Connect your broker for seamless execution.",
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    if (_userEmail == null) return;
                    final connection = await BrokerSelectionPage.show(
                      context,
                      email: _userEmail!,
                    );
                    if (connection != null && mounted) {
                      setState(() => _brokerConnection = connection);
                    }
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF1565C0),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    "Connect",
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  Navigator.pop(context);
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text("Later"),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _isLoading ? null : _executeTrades,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text("Review & Continue"),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Navigate to the appropriate broker auth page for reconnection.
  void _reconnectBroker() async {
    if (_brokerConnection == null || _userEmail == null) return;
    final brokerName = _brokerConnection!.broker;
    final config = BrokerRegistry.getByName(brokerName);

    bool? result;
    if (config != null && config.authType == BrokerAuthType.oauth) {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              BrokerAuthPage(email: _userEmail!, brokerName: config.name),
        ),
      );
    } else if (config != null) {
      result = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              BrokerCredentialPage(email: _userEmail!, brokerConfig: config),
        ),
      );
    } else {
      // Unknown broker — open broker selection modal
      final connection = await BrokerSelectionPage.show(
        context,
        email: _userEmail!,
      );
      result = connection != null;
    }

    if (result == true && _userEmail != null) {
      CacheService.instance.invalidate('aq/user/brokers:${_userEmail!}');
      await _checkBrokerConnection(_userEmail!);
    }
  }

  Future<void> _executeTrades() async {
    if (_userEmail == null || _userEmail!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please login to execute trades")),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isLoading = true);

    try {
      // Notifications are only discovery signals. Resolve the current
      // subscription and enter the exact same holdings → calculation → review
      // → guarded execution path used by every in-app rebalance action.
      await CanonicalRebalanceFlow.openFromIdentity(
        context: context,
        email: _userEmail!,
        modelName: widget.modelName,
        modelId: widget.modelId,
        brokerConnection: _brokerConnection,
      );
    } catch (e) {
      debugPrint('[RebalanceNotification] Error executing trades: $e');
      if (mounted) {
        final message = e is StateError
            ? e.message
            : 'Unable to load the latest rebalance. Please try again.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }
}
