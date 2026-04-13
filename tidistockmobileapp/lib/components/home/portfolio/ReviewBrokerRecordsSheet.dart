import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';

/// Bottom sheet matching prod ReviewBrokerRecordsModal.js.
///
/// After connecting a new broker, shows portfolio records from other brokers
/// and lets the user migrate them to the new broker.
class ReviewBrokerRecordsSheet extends StatefulWidget {
  final String userEmail;
  final String newBroker;
  final ScrollController? scrollController;

  const ReviewBrokerRecordsSheet({
    super.key,
    required this.userEmail,
    required this.newBroker,
    this.scrollController,
  });

  /// Show as a modal bottom sheet. Returns true if migration happened.
  static Future<bool?> show(
    BuildContext context, {
    required String userEmail,
    required String newBroker,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        expand: false,
        builder: (ctx, scrollController) => ReviewBrokerRecordsSheet(
          userEmail: userEmail,
          newBroker: newBroker,
          scrollController: scrollController,
        ),
      ),
    );
  }

  @override
  State<ReviewBrokerRecordsSheet> createState() =>
      _ReviewBrokerRecordsSheetState();
}

class _ReviewBrokerRecordsSheetState extends State<ReviewBrokerRecordsSheet> {
  bool _fetching = true;
  bool _migrating = false;
  List<_BrokerRecord> _records = [];
  final Map<String, bool> _selected = {};

  @override
  void initState() {
    super.initState();
    _fetchRecords();
  }

  Future<void> _fetchRecords() async {
    try {
      final resp =
          await AqApiService.instance.getUserBrokerRecords(widget.userEmail);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final List<dynamic> rawRecords = data['data']?['records'] ?? [];
        final filtered = rawRecords
            .where((r) =>
                r is Map &&
                r['user_broker'] != widget.newBroker &&
                r['hasHoldings'] == true)
            .map((r) => _BrokerRecord.fromJson(r as Map<String, dynamic>))
            .toList();
        for (final record in filtered) {
          _selected[record.id] = true;
        }
        if (mounted) setState(() => _records = filtered);
      }
    } catch (e) {
      debugPrint('[ReviewBrokerRecords] fetch error: $e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _migrate() async {
    final toMigrate =
        _records.where((r) => _selected[r.id] == true).toList();
    if (toMigrate.isEmpty) {
      Navigator.pop(context, false);
      return;
    }

    setState(() => _migrating = true);
    try {
      final resp = await AqApiService.instance.migrateBrokerRecords(
        userEmail: widget.userEmail,
        newBroker: widget.newBroker,
        recordIds: toMigrate.map((r) => r.id).toList(),
      );
      if (mounted) {
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Migrated ${toMigrate.length} portfolio(s) to ${widget.newBroker}'),
              backgroundColor: Colors.green.shade700,
            ),
          );
          Navigator.pop(context, true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('Migration failed (${resp.statusCode}). Please retry.'),
              backgroundColor: Colors.red.shade700,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('[ReviewBrokerRecords] migrate error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Migration failed. Please try again.'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _migrating = false);
    }
  }

  void _toggleAll() {
    final allSelected = _records.every((r) => _selected[r.id] == true);
    setState(() {
      for (final r in _records) {
        _selected[r.id] = !allSelected;
      }
    });
  }

  int get _selectedCount =>
      _selected.values.where((v) => v == true).length;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.blue.shade50, Colors.indigo.shade50],
              ),
              border: Border(
                bottom: BorderSide(color: Colors.grey.shade200),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.green.shade600, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        "Broker Connected Successfully!",
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context, false),
                      icon: const Icon(Icons.close, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                RichText(
                  text: TextSpan(
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                    children: [
                      const TextSpan(text: "You've connected "),
                      TextSpan(
                        text: widget.newBroker,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.indigo.shade600,
                        ),
                      ),
                      const TextSpan(
                        text:
                            ". Would you like to apply your existing portfolio records to this broker?",
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Body
          Expanded(
            child: _fetching
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text("Loading portfolio records...",
                            style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  )
                : _records.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.info_outline,
                                size: 48, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Text(
                              "No existing portfolio records found to migrate.",
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "You can start fresh with your new broker.",
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      )
                    : _buildRecordsList(),
          ),

          // Footer
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildRecordsList() {
    // Group records by broker
    final Map<String, List<_BrokerRecord>> byBroker = {};
    for (final record in _records) {
      byBroker.putIfAbsent(record.userBroker, () => []).add(record);
    }

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      children: [
        // Select all row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "Found ${_records.length} portfolio record(s) from other brokers",
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
            GestureDetector(
              onTap: _toggleAll,
              child: Text(
                _records.every((r) => _selected[r.id] == true)
                    ? "Deselect All"
                    : "Select All",
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.indigo.shade600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Grouped records
        ...byBroker.entries.map((entry) {
          final broker = entry.key;
          final records = entry.value;
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade200),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                // Group header
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(12)),
                    border: Border(
                      bottom: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: broker == 'DummyBroker'
                              ? Colors.grey.shade400
                              : Colors.orange.shade500,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        broker == 'DummyBroker'
                            ? 'Manual Records (No Broker)'
                            : broker,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.arrow_forward,
                          size: 14, color: Colors.grey.shade400),
                      const SizedBox(width: 6),
                      Text(
                        widget.newBroker,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.indigo.shade600,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        "${records.length} model(s)",
                        style:
                            TextStyle(fontSize: 11, color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                ),
                // Records
                ...records.map((record) => _recordRow(record)),
              ],
            ),
          );
        }),

        // Info box
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(top: 4, bottom: 8),
          decoration: BoxDecoration(
            color: Colors.amber.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.amber.shade200),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline,
                  size: 16, color: Colors.amber.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("What happens when you migrate?",
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.amber.shade800)),
                    const SizedBox(height: 4),
                    Text(
                      "Your selected portfolio records will be associated with ${widget.newBroker}. "
                      "Future rebalances for these portfolios will use your new broker for execution.",
                      style: TextStyle(
                          fontSize: 11, color: Colors.amber.shade800, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _recordRow(_BrokerRecord record) {
    final isSelected = _selected[record.id] == true;
    return InkWell(
      onTap: () {
        setState(() => _selected[record.id] = !isSelected);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Colors.grey.shade100)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: isSelected,
                onChanged: (v) {
                  setState(() => _selected[record.id] = v ?? false);
                },
                activeColor: Colors.indigo.shade600,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.modelName,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "${record.holdingsCount} holdings"
                    "${record.totalValue > 0 ? ' \u2022 \u20B9${record.totalValue.toStringAsFixed(0)}' : ''}",
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
            if (record.latestDate != null)
              Text(
                _formatDate(record.latestDate!),
                style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _migrating ? null : () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(_records.isEmpty ? "Close" : "Skip for Now"),
              ),
            ),
            if (_records.isNotEmpty) ...[
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed:
                      (_migrating || _selectedCount == 0) ? null : _migrate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo.shade600,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _migrating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text("Migrate $_selectedCount Record(s)"),
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_forward, size: 16),
                          ],
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${date.day} ${months[date.month]} ${date.year}';
  }
}

class _BrokerRecord {
  final String id;
  final String modelName;
  final String userBroker;
  final int holdingsCount;
  final double totalValue;
  final DateTime? latestDate;

  _BrokerRecord({
    required this.id,
    required this.modelName,
    required this.userBroker,
    this.holdingsCount = 0,
    this.totalValue = 0,
    this.latestDate,
  });

  factory _BrokerRecord.fromJson(Map<String, dynamic> json) {
    return _BrokerRecord(
      id: json['_id'] ?? '',
      modelName: json['model_name'] ?? json['modelName'] ?? 'Unknown',
      userBroker: json['user_broker'] ?? 'Unknown',
      holdingsCount: json['holdingsCount'] ?? 0,
      totalValue: (json['totalValue'] ?? 0).toDouble(),
      latestDate: json['latestDate'] != null
          ? DateTime.tryParse(json['latestDate'].toString())
          : null,
    );
  }
}
