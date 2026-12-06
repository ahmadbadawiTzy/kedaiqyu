import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import 'auth_service.dart';
import 'offline_and_expense_service.dart';

class NotificationService {
  static final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);
  static String? _lastSyncedStockKey;

  final SupabaseClient _supabase = Supabase.instance.client;
  final AuthService _auth = AuthService();
  final OfflineCacheService _offlineCache = OfflineCacheService();

  static final NumberFormat _currencyFmt = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  static void clearSessionCache() {
    _lastSyncedStockKey = null;
    unreadCountNotifier.value = 0;
  }

  static bool _isMissingSchemaError(PostgrestException e) {
    final code = (e.code ?? '').toUpperCase();
    final msg = e.message.toLowerCase();
    return code == 'PGRST202' ||
        code == 'PGRST205' ||
        code == '42P01' ||
        code == '42883' ||
        msg.contains('does not exist') ||
        msg.contains('could not find');
  }

  static String _readPrefsKey(String userId, String businessId) =>
      'kedaiqyu_local_notif_read_${userId}_$businessId';

  static String _dismissedPrefsKey(String userId, String businessId) =>
      'kedaiqyu_local_notif_dismissed_${userId}_$businessId';

  Future<Set<String>> _getLocalKeySet(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => e.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _saveLocalKeySet(String key, Set<String> values) async {
    final prefs = await SharedPreferences.getInstance();
    if (values.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(values.toList()));
    }
  }

  /// Membangun daftar notifikasi dari antrian transaksi offline lokal
  /// (sebagai sumber kebenaran status pending_sync / sync_failed),
  /// sekaligus mempertahankan status baca & hapus di SharedPreferences.
  Future<List<AppNotificationModel>> buildLocalOfflineNotifications({
    required List<Map<String, dynamic>> pendingRows,
    required String userId,
    required String businessId,
    required String role,
  }) async {
    final readKeys = await _getLocalKeySet(_readPrefsKey(userId, businessId));
    final dismissedKeys = await _getLocalKeySet(
      _dismissedPrefsKey(userId, businessId),
    );

    final activeKeys = <String>{};
    final items = <AppNotificationModel>[];

    for (final row in pendingRows) {
      final rowUser = row['user_id']?.toString();
      final rowBiz = row['business_id']?.toString();
      if (rowUser != userId) continue;
      if (rowBiz != null && rowBiz.isNotEmpty && rowBiz != businessId) continue;

      final localId = (row['client_tx_id'] ?? row['id'] ?? '').toString();
      if (localId.isEmpty) continue;

      final status = (row['status'] ?? 'pending_sync').toString();
      final isFailed = status == 'sync_failed';
      final dedupKey = isFailed
          ? 'local:failed:$localId'
          : 'local:pending:$localId';
      activeKeys.add(dedupKey);

      if (dismissedKeys.contains(dedupKey)) continue;

      final total = (row['total'] as num?)?.toDouble() ?? 0.0;
      final createdAt = WibTime.parseUtc(row['tanggal'] ?? row['created_at']);
      final syncError = row['sync_error']?.toString();

      items.add(
        AppNotificationModel(
          id: dedupKey,
          businessId: businessId,
          recipientUserId: userId,
          targetRole: role,
          type: isFailed
              ? AppNotificationType.syncFailed
              : AppNotificationType.offlinePending,
          title: isFailed
              ? 'Sinkronisasi Transaksi Gagal'
              : 'Transaksi Offline Menunggu Sinkronisasi',
          body: isFailed
              ? '$localId (${_currencyFmt.format(total)}) gagal disinkronkan${syncError != null && syncError.isNotEmpty ? ': $syncError' : '.'}'
              : '$localId (${_currencyFmt.format(total)}) tersimpan offline dan menunggu koneksi internet.',
          dedupKey: dedupKey,
          isRead: readKeys.contains(dedupKey),
          createdAt: createdAt,
          isLocalOffline: true,
          metadata: {'client_tx_id': localId, 'total': total},
        ),
      );
    }

    // Bersihkan key lama yang transaksinya sudah tersinkron agar tidak menumpuk.
    final prunedRead = readKeys.intersection(activeKeys);
    if (prunedRead.length != readKeys.length) {
      await _saveLocalKeySet(_readPrefsKey(userId, businessId), prunedRead);
    }
    final prunedDismissed = dismissedKeys.intersection(activeKeys);
    if (prunedDismissed.length != dismissedKeys.length) {
      await _saveLocalKeySet(
        _dismissedPrefsKey(userId, businessId),
        prunedDismissed,
      );
    }

    return items;
  }

  /// Gabungkan, deduplikasi, dan urutkan notifikasi dari server & lokal
  /// sambil memastikan pembatasan RBAC.
  static List<AppNotificationModel> mergeAndFilterNotifications({
    required List<AppNotificationModel> serverItems,
    required List<AppNotificationModel> localItems,
    required bool isOwner,
    required String currentUserId,
    required String currentBusinessId,
  }) {
    final seenDedupKeys = <String>{};
    final merged = <AppNotificationModel>[];

    for (final item in [...localItems, ...serverItems]) {
      if (item.recipientUserId != currentUserId ||
          item.businessId != currentBusinessId) {
        continue;
      }
      if (!isOwner && (item.type.isOwnerOnly || item.targetRole == 'owner')) {
        continue;
      }
      if (item.dedupKey.isNotEmpty && !seenDedupKeys.add(item.dedupKey)) {
        continue;
      }
      merged.add(item);
    }

    merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  }

  Future<void> _syncOwnerStockIfNeeded({
    required String businessId,
    required bool isOwner,
    required bool forceStockSync,
  }) async {
    if (!isOwner) return;
    final scopeKey = '${_supabase.auth.currentUser?.id}:$businessId';
    if (!forceStockSync && _lastSyncedStockKey == scopeKey) return;
    try {
      await _supabase.rpc(
        'sync_owner_stock_notifications',
        params: {'p_business_id': businessId},
      );
      _lastSyncedStockKey = scopeKey;
    } on PostgrestException catch (e) {
      if (!_isMissingSchemaError(e)) {
        // Biarkan feed tetap termuat walau sync stok sementara gagal.
      }
    } catch (_) {}
  }

  Future<List<AppNotificationModel>> getNotifications({
    bool forceStockSync = false,
  }) async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      unreadCountNotifier.value = 0;
      return [];
    }

    final businessId = await _auth.getCurrentBusinessId(
      autoCreateIfOwner: false,
    );
    if (businessId == null || businessId.isEmpty) {
      unreadCountNotifier.value = 0;
      return [];
    }

    final role = await _auth.getCurrentUserRole(businessId: businessId);
    final isOwner = role == 'owner';

    await _syncOwnerStockIfNeeded(
      businessId: businessId,
      isOwner: isOwner,
      forceStockSync: forceStockSync,
    );

    final results = await Future.wait<dynamic>([
      _fetchServerNotifications(
        userId: user.id,
        businessId: businessId,
        isOwner: isOwner,
      ),
      _offlineCache.getPendingTransactions(),
    ]);

    final serverItems = results[0] as List<AppNotificationModel>;
    final pendingRows = results[1] as List<Map<String, dynamic>>;
    final localItems = await buildLocalOfflineNotifications(
      pendingRows: pendingRows,
      userId: user.id,
      businessId: businessId,
      role: role,
    );

    final merged = mergeAndFilterNotifications(
      serverItems: serverItems,
      localItems: localItems,
      isOwner: isOwner,
      currentUserId: user.id,
      currentBusinessId: businessId,
    );

    unreadCountNotifier.value = merged.where((n) => !n.isRead).length;
    return merged;
  }

  Future<List<AppNotificationModel>> _fetchServerNotifications({
    required String userId,
    required String businessId,
    required bool isOwner,
  }) async {
    try {
      final res = await _supabase
          .from('notifications')
          .select(
            'id,business_id,recipient_user_id,target_role,type,title,body,dedup_key,metadata,is_read,created_at,updated_at',
          )
          .eq('business_id', businessId)
          .eq('recipient_user_id', userId)
          .order('created_at', ascending: false)
          .limit(60);

      return (res as List)
          .map(
            (row) => AppNotificationModel.fromMap(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .where((n) => isOwner || (!n.type.isOwnerOnly && n.targetRole != 'owner'))
          .toList();
    } on PostgrestException catch (e) {
      if (_isMissingSchemaError(e)) return [];
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Memperbarui badge jumlah notifikasi belum dibaca tanpa polling timer.
  Future<int> refreshUnreadCount({bool forceStockSync = false}) async {
    final items = await getNotifications(forceStockSync: forceStockSync);
    return items.where((n) => !n.isRead).length;
  }

  Future<void> markAsRead(AppNotificationModel item) async {
    if (item.isRead) return;
    if (item.isLocalOffline) {
      final key = _readPrefsKey(item.recipientUserId, item.businessId);
      final readKeys = await _getLocalKeySet(key);
      if (readKeys.add(item.dedupKey)) {
        await _saveLocalKeySet(key, readKeys);
      }
      unreadCountNotifier.value =
          (unreadCountNotifier.value - 1).clamp(0, 999);
      return;
    }

    try {
      await _supabase
          .from('notifications')
          .update({
            'is_read': true,
            'read_at': WibTime.nowUtc().toIso8601String(),
            'updated_at': WibTime.nowUtc().toIso8601String(),
          })
          .eq('id', item.id)
          .eq('recipient_user_id', item.recipientUserId);
      unreadCountNotifier.value =
          (unreadCountNotifier.value - 1).clamp(0, 999);
    } on PostgrestException catch (e) {
      if (!_isMissingSchemaError(e)) rethrow;
    }
  }

  Future<void> markAllAsRead(List<AppNotificationModel> currentItems) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    final businessId = await _auth.getCurrentBusinessId(
      autoCreateIfOwner: false,
    );
    if (businessId == null || businessId.isEmpty) return;

    final localKeys = currentItems
        .where((n) => n.isLocalOffline && !n.isRead)
        .map((n) => n.dedupKey)
        .toSet();
    if (localKeys.isNotEmpty) {
      final key = _readPrefsKey(user.id, businessId);
      final existing = await _getLocalKeySet(key);
      existing.addAll(localKeys);
      await _saveLocalKeySet(key, existing);
    }

    try {
      await _supabase.rpc(
        'mark_all_notifications_read',
        params: {'p_business_id': businessId},
      );
    } on PostgrestException catch (e) {
      if (!_isMissingSchemaError(e)) rethrow;
    }

    unreadCountNotifier.value = 0;
  }

  Future<void> deleteNotification(AppNotificationModel item) async {
    if (item.isLocalOffline) {
      final key = _dismissedPrefsKey(item.recipientUserId, item.businessId);
      final dismissed = await _getLocalKeySet(key);
      dismissed.add(item.dedupKey);
      await _saveLocalKeySet(key, dismissed);
      if (!item.isRead) {
        unreadCountNotifier.value =
            (unreadCountNotifier.value - 1).clamp(0, 999);
      }
      return;
    }

    try {
      await _supabase
          .from('notifications')
          .delete()
          .eq('id', item.id)
          .eq('recipient_user_id', item.recipientUserId);
      if (!item.isRead) {
        unreadCountNotifier.value =
            (unreadCountNotifier.value - 1).clamp(0, 999);
      }
    } on PostgrestException catch (e) {
      if (!_isMissingSchemaError(e)) rethrow;
    }
  }

  /// Catat notifikasi persisten saat sinkronisasi transaksi offline berhasil.
  /// Bersifat best-effort: tidak pernah mengganggu alur checkout/sync.
  Future<void> recordSyncSuccess({
    required String businessId,
    required String clientTxId,
    required double total,
    String? nomorTransaksi,
  }) async {
    try {
      final label = (nomorTransaksi != null && nomorTransaksi.isNotEmpty)
          ? nomorTransaksi
          : clientTxId;
      await _supabase.rpc(
        'record_user_notification',
        params: {
          'p_business_id': businessId,
          'p_type': 'sync_success',
          'p_title': 'Sinkronisasi Transaksi Berhasil',
          'p_body':
              'Transaksi $label (${_currencyFmt.format(total)}) berhasil disinkronkan ke server.',
          'p_dedup_key': 'sync:$clientTxId:success',
          'p_metadata': {
            'client_tx_id': clientTxId,
            'nomor_transaksi': nomorTransaksi,
            'total': total,
          },
        },
      );
    } catch (_) {
      // Non-blocking: kegagalan mencatat notifikasi tidak boleh membatalkan sync.
    }
  }
}
