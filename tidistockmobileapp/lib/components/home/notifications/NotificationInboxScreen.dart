import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/app_notification.dart';
import '../../../service/NotificationInboxService.dart';
import '../../../theme/theme.dart';
import '../../../widgets/customScaffold.dart';

class NotificationInboxScreen extends StatefulWidget {
  const NotificationInboxScreen({super.key});

  @override
  State<NotificationInboxScreen> createState() =>
      _NotificationInboxScreenState();
}

class _NotificationInboxScreenState extends State<NotificationInboxScreen> {
  List<AppNotification> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await NotificationInboxService.fetch(limit: 100);
      if (mounted) setState(() => _items = page.items);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not load notifications. Pull down to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markRead(AppNotification item) async {
    if (item.isRead) return;
    try {
      await NotificationInboxService.markRead(item.id);
      if (!mounted) return;
      setState(() {
        _items = _items
            .map(
              (entry) => entry.id == item.id
                  ? AppNotification(
                      id: entry.id,
                      title: entry.title,
                      body: entry.body,
                      dateCreated: entry.dateCreated,
                      readAt: DateTime.now(),
                    )
                  : entry,
            )
            .toList();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not mark notification as read.')),
        );
      }
    }
  }

  Future<void> _markAllRead() async {
    try {
      await NotificationInboxService.markAllRead();
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        _items = _items
            .map(
              (entry) => AppNotification(
                id: entry.id,
                title: entry.title,
                body: entry.body,
                dateCreated: entry.dateCreated,
                readAt: entry.readAt ?? now,
              ),
            )
            .toList();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not mark notifications as read.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
      menu: 'Notifications',
      child: RefreshIndicator(onRefresh: _load, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 280),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 140),
          Icon(Icons.cloud_off_rounded, size: 52, color: Colors.grey.shade500),
          const SizedBox(height: 16),
          Text(_error!, textAlign: TextAlign.center),
        ],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 140),
          Icon(
            Icons.notifications_none_rounded,
            size: 58,
            color: Colors.grey.shade500,
          ),
          const SizedBox(height: 14),
          const Text(
            'No notifications yet',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Updates from TIDI Wealth will appear here.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    final hasUnread = _items.any((item) => !item.isRead);
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: _items.length + (hasUnread ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (hasUnread && index == 0) {
          return Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _markAllRead,
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('Mark all as read'),
            ),
          );
        }
        final item = _items[index - (hasUnread ? 1 : 0)];
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _markRead(item),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: item.isRead
                  ? Colors.white
                  : lightColorScheme.primary.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: item.isRead
                    ? Colors.grey.shade200
                    : lightColorScheme.primary.withValues(alpha: .25),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: lightColorScheme.primary.withValues(alpha: .12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.notifications_rounded,
                    color: lightColorScheme.primary,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: item.isRead
                                    ? FontWeight.w600
                                    : FontWeight.w800,
                              ),
                            ),
                          ),
                          if (!item.isRead)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: lightColorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          item.body,
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            height: 1.35,
                          ),
                        ),
                      ],
                      const SizedBox(height: 9),
                      Text(
                        DateFormat(
                          'd MMM yyyy, h:mm a',
                        ).format(item.dateCreated.toLocal()),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
