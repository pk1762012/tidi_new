import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/app_notification.dart';
import 'ApiService.dart';

class NotificationInboxService {
  NotificationInboxService._();

  static final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);
  static final ValueNotifier<bool> openRequested = ValueNotifier<bool>(false);

  static void requestOpenInbox() {
    openRequested.value = true;
  }

  static Future<AppNotificationPage> fetch({
    int limit = 50,
    int offset = 0,
  }) async {
    final response = await ApiService().getAppNotifications(
      limit: limit,
      offset: offset,
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to load notifications');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final data = (decoded['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rawItems = (data['items'] as List?) ?? const [];
    final page = AppNotificationPage(
      items: rawItems
          .whereType<Map>()
          .map((item) => AppNotification.fromJson(item.cast<String, dynamic>()))
          .toList(),
      unreadCount: (data['unreadCount'] as num?)?.toInt() ?? 0,
      totalCount: (data['totalCount'] as num?)?.toInt() ?? 0,
    );
    unreadCount.value = page.unreadCount;
    return page;
  }

  static Future<void> refreshUnreadCount() async {
    try {
      await fetch(limit: 1);
    } catch (error) {
      debugPrint('[NotificationInbox] unread refresh failed: $error');
    }
  }

  static Future<void> markRead(String notificationId) async {
    final response = await ApiService().markAppNotificationRead(notificationId);
    if (response.statusCode != 200) {
      throw Exception('Unable to update notification');
    }
    if (unreadCount.value > 0) unreadCount.value--;
  }

  static Future<void> markAllRead() async {
    final response = await ApiService().markAllAppNotificationsRead();
    if (response.statusCode != 200) {
      throw Exception('Unable to update notifications');
    }
    unreadCount.value = 0;
  }
}
