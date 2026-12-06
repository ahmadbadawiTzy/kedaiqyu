import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/models/app_models.dart';
import 'package:kedaiqyu/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      Supabase.instance.client;
    } catch (_) {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'anon-test-key',
      );
    }
  });

  group('NotificationService RBAC, Deduplication & Persistence', () {
    test('Owner menerima notifikasi stok menipis, stok habis, dan sync', () {
      final serverItems = [
        AppNotificationModel.fromMap({
          'id': 'n-1',
          'business_id': 'biz-1',
          'recipient_user_id': 'owner-1',
          'target_role': 'owner',
          'type': 'low_stock',
          'title': 'Stok Produk Menipis',
          'body': 'Stok "Beras 5kg" tersisa 3 unit.',
          'dedup_key': 'stock:p1:low',
          'is_read': false,
          'created_at': '2026-12-07T00:00:00Z',
        }),
        AppNotificationModel.fromMap({
          'id': 'n-2',
          'business_id': 'biz-1',
          'recipient_user_id': 'owner-1',
          'target_role': 'owner',
          'type': 'out_of_stock',
          'title': 'Stok Produk Habis',
          'body': 'Stok "Gula 1kg" telah habis (0).',
          'dedup_key': 'stock:p2:out',
          'is_read': false,
          'created_at': '2026-12-07T00:05:00Z',
        }),
        AppNotificationModel.fromMap({
          'id': 'n-3',
          'business_id': 'biz-1',
          'recipient_user_id': 'owner-1',
          'target_role': 'owner',
          'type': 'sync_success',
          'title': 'Sinkronisasi Transaksi Berhasil',
          'body': 'TRX-001 berhasil disinkronkan.',
          'dedup_key': 'sync:off-1:success',
          'is_read': true,
          'created_at': '2026-12-07T00:10:00Z',
        }),
      ];

      final merged = NotificationService.mergeAndFilterNotifications(
        serverItems: serverItems,
        localItems: const [],
        isOwner: true,
        currentUserId: 'owner-1',
        currentBusinessId: 'biz-1',
      );

      expect(merged.length, 3);
      expect(merged.map((e) => e.type), containsAll([
        AppNotificationType.lowStock,
        AppNotificationType.outOfStock,
        AppNotificationType.syncSuccess,
      ]));
    });

    test('Kasir diblokir dari notifikasi stok & hanya melihat miliknya di toko aktif', () {
      final serverItems = [
        AppNotificationModel.fromMap({
          'id': 'n-owner-stock',
          'business_id': 'biz-1',
          'recipient_user_id': 'cashier-1',
          'target_role': 'owner',
          'type': 'low_stock',
          'title': 'Stok Produk Menipis',
          'body': 'Bocoran stok',
          'dedup_key': 'stock:p1:low',
          'is_read': false,
          'created_at': '2026-12-07T00:00:00Z',
        }),
        AppNotificationModel.fromMap({
          'id': 'n-other-user',
          'business_id': 'biz-1',
          'recipient_user_id': 'cashier-2',
          'target_role': 'cashier',
          'type': 'sync_success',
          'title': 'Sync Kasir Lain',
          'body': 'Tidak boleh tampil',
          'dedup_key': 'sync:other:success',
          'is_read': false,
          'created_at': '2026-12-07T00:01:00Z',
        }),
        AppNotificationModel.fromMap({
          'id': 'n-other-biz',
          'business_id': 'biz-2',
          'recipient_user_id': 'cashier-1',
          'target_role': 'cashier',
          'type': 'sync_success',
          'title': 'Sync Toko Lain',
          'body': 'Tidak boleh tampil',
          'dedup_key': 'sync:biz2:success',
          'is_read': false,
          'created_at': '2026-12-07T00:02:00Z',
        }),
        AppNotificationModel.fromMap({
          'id': 'n-cashier-ok',
          'business_id': 'biz-1',
          'recipient_user_id': 'cashier-1',
          'target_role': 'cashier',
          'type': 'sync_success',
          'title': 'Sinkronisasi Transaksi Berhasil',
          'body': 'Transaksi kasir sendiri berhasil.',
          'dedup_key': 'sync:c1:success',
          'is_read': false,
          'created_at': '2026-12-07T00:03:00Z',
        }),
      ];

      final merged = NotificationService.mergeAndFilterNotifications(
        serverItems: serverItems,
        localItems: const [],
        isOwner: false,
        currentUserId: 'cashier-1',
        currentBusinessId: 'biz-1',
      );

      expect(merged.length, 1);
      expect(merged.first.id, 'n-cashier-ok');
    });

    test('Deduplikasi mencegah notifikasi dengan dedupKey sama muncul ganda', () {
      final itemA = AppNotificationModel.fromMap({
        'id': 'a',
        'business_id': 'biz-1',
        'recipient_user_id': 'owner-1',
        'target_role': 'owner',
        'type': 'sync_failed',
        'title': 'Gagal Sync',
        'body': 'A',
        'dedup_key': 'local:failed:OFFLINE-1',
        'is_read': false,
        'created_at': '2026-12-07T00:00:00Z',
      });
      final itemB = itemA.copyWith(isRead: true);

      final merged = NotificationService.mergeAndFilterNotifications(
        serverItems: [itemB],
        localItems: [itemA],
        isOwner: true,
        currentUserId: 'owner-1',
        currentBusinessId: 'biz-1',
      );

      expect(merged.length, 1);
      expect(merged.first.dedupKey, 'local:failed:OFFLINE-1');
    });

    test('Antrian offline lokal membentuk offlinePending & syncFailed, dan status baca/hapus persisten', () async {
      SharedPreferences.setMockInitialValues({});
      final service = NotificationService();

      final pendingRows = [
        {
          'id': 'OFFLINE-1',
          'client_tx_id': 'OFFLINE-1',
          'user_id': 'cashier-1',
          'business_id': 'biz-1',
          'status': 'pending_sync',
          'total': 25000,
          'created_at': '2026-12-07T00:00:00Z',
        },
        {
          'id': 'OFFLINE-2',
          'client_tx_id': 'OFFLINE-2',
          'user_id': 'cashier-1',
          'business_id': 'biz-1',
          'status': 'sync_failed',
          'sync_error': 'Stok habis',
          'total': 50000,
          'created_at': '2026-12-07T00:01:00Z',
        },
        {
          // Milik kasir lain: tidak boleh muncul
          'id': 'OFFLINE-3',
          'client_tx_id': 'OFFLINE-3',
          'user_id': 'cashier-2',
          'business_id': 'biz-1',
          'status': 'pending_sync',
          'total': 10000,
          'created_at': '2026-12-07T00:02:00Z',
        },
      ];

      final initial = await service.buildLocalOfflineNotifications(
        pendingRows: pendingRows,
        userId: 'cashier-1',
        businessId: 'biz-1',
        role: 'cashier',
      );
      expect(initial.length, 2);
      expect(
        initial.any((n) => n.type == AppNotificationType.offlinePending),
        isTrue,
      );
      expect(
        initial.any((n) => n.type == AppNotificationType.syncFailed),
        isTrue,
      );

      // Tandai OFFLINE-1 sudah dibaca dan hapus OFFLINE-2
      final pendingNotif = initial.firstWhere(
        (n) => n.type == AppNotificationType.offlinePending,
      );
      final failedNotif = initial.firstWhere(
        (n) => n.type == AppNotificationType.syncFailed,
      );
      await service.markAsRead(pendingNotif);
      await service.deleteNotification(failedNotif);

      // Simulasi buka ulang aplikasi dengan instance NotificationService baru
      final reopenedService = NotificationService();
      final afterReopen = await reopenedService.buildLocalOfflineNotifications(
        pendingRows: pendingRows,
        userId: 'cashier-1',
        businessId: 'biz-1',
        role: 'cashier',
      );
      expect(afterReopen.length, 1);
      expect(afterReopen.first.dedupKey, 'local:pending:OFFLINE-1');
      expect(afterReopen.first.isRead, isTrue);
    });
  });
}
