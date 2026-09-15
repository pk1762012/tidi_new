import 'portfolio_stock.dart';

class RebalanceHistoryEntry {
  final String? modelId;
  final DateTime? rebalanceDate;
  final String? updatedModelName;
  final double? totalInvestmentValue;
  final String? researchReportLink;
  final List<PortfolioStock> adviceEntries;
  final List<SubscriberExecution> subscriberExecutions;

  RebalanceHistoryEntry({
    this.modelId,
    this.rebalanceDate,
    this.updatedModelName,
    this.totalInvestmentValue,
    this.researchReportLink,
    this.adviceEntries = const [],
    this.subscriberExecutions = const [],
  });

  factory RebalanceHistoryEntry.fromJson(Map<String, dynamic> json) {
    return RebalanceHistoryEntry(
      modelId: json['model_Id'] ?? json['_id'],
      rebalanceDate: json['rebalanceDate'] != null
          ? DateTime.tryParse(json['rebalanceDate'].toString())
          : null,
      updatedModelName: json['updatedModelName'],
      totalInvestmentValue: _toDouble(json['totalInvestmentvalue']),
      researchReportLink: json['rr_link_mpf'],
      adviceEntries:
          (json['adviceEntries'] as List<dynamic>?)
              ?.map((e) => PortfolioStock.fromJson(e))
              .toList() ??
          [],
      subscriberExecutions:
          (json['subscriberExecutions'] as List<dynamic>?)
              ?.map((e) => SubscriberExecution.fromJson(e))
              .toList() ??
          [],
    );
  }

  /// Backend responses are not consistent about rebalanceHistory ordering.
  /// AlphaB2B sorts by rebalanceDate before selecting the active model_Id;
  /// keep Tidi's list oldest-to-newest so every existing `.last` call has the
  /// same meaning regardless of whether the API returned newest-first.
  static List<RebalanceHistoryEntry> chronological(
    Iterable<RebalanceHistoryEntry> entries,
  ) {
    final indexed = entries.indexed.toList();
    indexed.sort((a, b) {
      final aDate = a.$2.rebalanceDate;
      final bDate = b.$2.rebalanceDate;
      if (aDate == null && bDate == null) return a.$1.compareTo(b.$1);
      if (aDate == null) return -1;
      if (bDate == null) return 1;
      final dateOrder = aDate.compareTo(bDate);
      return dateOrder != 0 ? dateOrder : a.$1.compareTo(b.$1);
    });
    return indexed.map((entry) => entry.$2).toList();
  }

  /// Check if a specific user has a pending execution
  SubscriberExecution? getExecutionForUser(String email) {
    try {
      return subscriberExecutions.firstWhere((e) => e.userEmail == email);
    } catch (_) {
      return null;
    }
  }

  bool hasPendingExecution(String email) {
    final exec = getExecutionForUser(email);
    return exec != null &&
        (exec.status == 'pending' || exec.status == 'toExecute');
  }
}

class SubscriberExecution {
  final String? userEmail;
  final String? userBroker;
  final String status; // pending, executed, toExecute, partial, failed
  final DateTime? executionDate;

  SubscriberExecution({
    this.userEmail,
    this.userBroker,
    this.status = 'pending',
    this.executionDate,
  });

  factory SubscriberExecution.fromJson(Map<String, dynamic> json) {
    return SubscriberExecution(
      userEmail: json['user_email'],
      userBroker: json['user_broker'],
      status: json['status'] ?? 'pending',
      executionDate: json['executionDate'] != null
          ? DateTime.tryParse(json['executionDate'].toString())
          : null,
    );
  }

  bool get isPending => status == 'pending' || status == 'toExecute';
  bool get isExecuted => status == 'executed';
}

/// Safely parse a dynamic value (String or num) to double.
double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
