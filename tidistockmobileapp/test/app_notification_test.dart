import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/app_notification.dart';

void main() {
  test('parses unread admin notification payload', () {
    final item = AppNotification.fromJson({
      'id': 'notification-1',
      'title': 'Market update',
      'body': 'The market closes early today.',
      'dateCreated': '2026-09-15T08:00:00.000Z',
      'readAt': null,
    });

    expect(item.id, 'notification-1');
    expect(item.title, 'Market update');
    expect(item.isRead, isFalse);
    expect(item.dateCreated.toUtc(), DateTime.utc(2026, 9, 15, 8));
  });

  test('readAt controls read state', () {
    final item = AppNotification.fromJson({
      'id': 'notification-2',
      'title': 'Read message',
      'body': '',
      'dateCreated': '2026-09-15T08:00:00.000Z',
      'readAt': '2026-09-15T08:05:00.000Z',
    });

    expect(item.isRead, isTrue);
  });
}
