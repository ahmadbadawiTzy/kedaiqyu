import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../services/notification_service.dart';

class NotificationsScreen extends StatefulWidget {
  final bool isOwner;
  const NotificationsScreen({super.key, required this.isOwner});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final NotificationService _service = NotificationService();
  List<AppNotificationModel> _items = [];
  bool _loading = true;
  bool _onlyUnread = false;

  @override
  void initState() {
    super.initState();
    _load(forceStockSync: true);
  }

  Future<void> _load({bool forceStockSync = false}) async {
    setState(() => _loading = true);
    try {
      final list = await _service.getNotifications(
        forceStockSync: forceStockSync,
      );
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(
            'Gagal memuat notifikasi: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  Future<void> _markAsRead(AppNotificationModel item) async {
    if (item.isRead) return;
    final idx = _items.indexWhere((n) => n.id == item.id);
    if (idx >= 0) {
      setState(() {
        _items[idx] = item.copyWith(isRead: true);
      });
    }
    try {
      await _service.markAsRead(item);
    } catch (e) {
      if (!mounted) return;
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
      _load();
    }
  }

  Future<void> _markAllRead() async {
    if (_items.every((n) => n.isRead)) return;
    final snapshot = List<AppNotificationModel>.from(_items);
    setState(() {
      _items = _items.map((n) => n.copyWith(isRead: true)).toList();
    });
    try {
      await _service.markAllAsRead(snapshot);
      if (!mounted) return;
      AppTheme.showSnackBar(
        context,
        const SnackBar(
          content: Text('Semua notifikasi ditandai sudah dibaca.'),
          backgroundColor: AppTheme.success,
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = snapshot);
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  Future<void> _deleteItem(AppNotificationModel item) async {
    final snapshot = List<AppNotificationModel>.from(_items);
    setState(() {
      _items.removeWhere((n) => n.id == item.id);
    });
    try {
      await _service.deleteNotification(item);
      if (!mounted) return;
      AppTheme.showSnackBar(
        context,
        const SnackBar(
          content: Text('Notifikasi dihapus.'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = snapshot);
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  (IconData, Color, Color, String) _styleFor(AppNotificationType type) {
    return switch (type) {
      AppNotificationType.outOfStock => (
        Icons.error_outline_rounded,
        AppTheme.error,
        const Color(0xFFFEF2F2),
        'Stok Habis',
      ),
      AppNotificationType.lowStock => (
        Icons.warning_amber_rounded,
        AppTheme.ownerOrange,
        AppTheme.softOrange,
        'Stok Menipis',
      ),
      AppNotificationType.syncFailed => (
        Icons.sync_problem_rounded,
        AppTheme.error,
        const Color(0xFFFEF2F2),
        'Sync Gagal',
      ),
      AppNotificationType.offlinePending => (
        Icons.cloud_upload_outlined,
        AppTheme.warning,
        AppTheme.softYellow,
        'Menunggu Sync',
      ),
      AppNotificationType.syncSuccess => (
        Icons.cloud_done_outlined,
        AppTheme.success,
        AppTheme.softGreen,
        'Sync Berhasil',
      ),
      AppNotificationType.transactionInfo => (
        Icons.receipt_long_rounded,
        AppTheme.primary,
        AppTheme.softBlue,
        'Info Transaksi',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _items.where((n) => !n.isRead).length;
    final visible = _onlyUnread
        ? _items.where((n) => !n.isRead).toList()
        : _items;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            color: AppTheme.darkNavy,
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'Notifikasi',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppTheme.darkNavy,
            ),
          ),
          centerTitle: true,
          actions: [
            if (unreadCount > 0)
              TextButton(
                onPressed: _markAllRead,
                child: const Text(
                  'Baca Semua',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            IconButton(
              onPressed: () => _load(forceStockSync: true),
              icon: const Icon(Icons.refresh_rounded, size: 22),
              color: AppTheme.darkNavy,
              tooltip: 'Refresh',
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    ChoiceChip(
                      label: Text('Semua (${_items.length})'),
                      selected: !_onlyUnread,
                      onSelected: (_) => setState(() => _onlyUnread = false),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text('Belum Dibaca ($unreadCount)'),
                      selected: _onlyUnread,
                      onSelected: (_) => setState(() => _onlyUnread = true),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: 4,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, _) => Container(
                          height: 92,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      )
                    : visible.isEmpty
                    ? RefreshIndicator(
                        onRefresh: () => _load(forceStockSync: true),
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(32),
                          children: [
                            const SizedBox(height: 48),
                            Icon(
                              Icons.notifications_none_rounded,
                              size: 56,
                              color: AppTheme.secondary.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _onlyUnread
                                  ? 'Semua notifikasi sudah dibaca.'
                                  : 'Belum ada notifikasi saat ini.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(forceStockSync: true),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) {
                            final item = visible[index];
                            final (icon, fg, bg, badge) = _styleFor(item.type);
                            return InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _markAsRead(item),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: item.isRead
                                      ? Colors.white
                                      : const Color(0xFFF8FAFF),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: item.isRead
                                        ? const Color(0xFFF1F5F9)
                                        : AppTheme.primary.withValues(
                                            alpha: 0.28,
                                          ),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: bg,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(icon, color: fg, size: 20),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: bg,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  badge,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: fg,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              if (!item.isRead)
                                                Container(
                                                  width: 7,
                                                  height: 7,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: AppTheme.primary,
                                                        shape: BoxShape.circle,
                                                      ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: item.isRead
                                                  ? FontWeight.w600
                                                  : FontWeight.w800,
                                              color: AppTheme.darkNavy,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            item.body,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.secondary,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            WibTime.formatDateTime(
                                              item.createdAt,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!item.isRead)
                                          IconButton(
                                            icon: const Icon(
                                              Icons.done_rounded,
                                              size: 18,
                                              color: AppTheme.primary,
                                            ),
                                            tooltip: 'Tandai dibaca',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () => _markAsRead(item),
                                          ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                            color: AppTheme.secondary,
                                          ),
                                          tooltip: 'Hapus notifikasi',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _deleteItem(item),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
