class AppNotification {
  final String id;
  final String title;
  final String body;
  final DateTime dateCreated;
  final DateTime? readAt;

  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.dateCreated,
    this.readAt,
  });

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      dateCreated:
          DateTime.tryParse((json['dateCreated'] ?? '').toString()) ??
          DateTime.now(),
      readAt: json['readAt'] == null
          ? null
          : DateTime.tryParse(json['readAt'].toString()),
    );
  }
}

class AppNotificationPage {
  final List<AppNotification> items;
  final int unreadCount;
  final int totalCount;

  const AppNotificationPage({
    required this.items,
    required this.unreadCount,
    required this.totalCount,
  });
}
