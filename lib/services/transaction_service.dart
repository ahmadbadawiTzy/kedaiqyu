import '../config/app_config.dart';
import '../models/app_models.dart';
import '../services/auth_service.dart';

import 'dart:async';

import 'notification_service.dart';
import 'offline_and_expense_service.dart';
import 'sync_retry_policy.dart';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TransactionService {
  final SupabaseClient _supabase = Supabase.instance.client;
  final AuthService _authService = AuthService();
  final OfflineCacheService _offlineCache = OfflineCacheService();

  /// Notifier yang bertambah setiap kali sinkronisasi transaksi offline berhasil
  /// agar halaman yang sedang terbuka dapat langsung memperbarui tampilan.
  static final ValueNotifier<int> syncEvents = ValueNotifier<int>(0);
  static Future<int>? _activeSyncFuture;
  static Timer? _autoSyncTimer;

  static bool isNetworkError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection refused') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed') ||
        msg.contains('xmlhttprequest') ||
        msg.contains('clientexception') ||
        msg.contains('failed to fetch') ||
        msg.contains('network is unreachable') ||
        msg.contains('network error') ||
        msg.contains('timed out') ||
        msg.contains('timeoutexception') ||
        msg.contains('handshakeexception') ||
        msg.contains('software caused connection abort');
  }

  static bool _isMissingRpcOrColumnError(PostgrestException e) {
    final code = (e.code ?? '').toUpperCase();
    final msg = e.message.toLowerCase();
    return code == 'PGRST202' ||
        code == 'PGRST204' ||
        code == '42883' ||
        code == '42703' ||
        msg.contains('does not exist') ||
        msg.contains('could not find the function') ||
        msg.contains('could not find the');
  }

  /// Pastikan background auto-sync aktif bila masih ada transaksi offline tertunda.
  void startAutoSyncWatcher() {
    _autoSyncTimer ??= Timer.periodic(const Duration(seconds: 15), (_) async {
      final pending = await _getPendingTransactionsForCurrentUser();
      if (pending.isEmpty) {
        stopAutoSyncWatcher();
        return;
      }
      await syncPendingTransactions();
    });
  }

  /// Hentikan timer background auto-sync (misal saat logout).
  static void stopAutoSyncWatcher() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  Future<List<Map<String, dynamic>>>
  _getPendingTransactionsForCurrentUser() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return [];
    final pending = await _offlineCache.getPendingTransactions();
    if (_supabase.auth.currentUser?.id != userId) return [];
    return pending.where((row) => row['user_id'] == userId).toList();
  }

  /// Jumlah transaksi offline yang belum tersinkronkan untuk toko aktif.
  Future<int> getPendingCount() async {
    final businessId = await _authService.getCurrentBusinessId();
    final pending = await _getPendingTransactionsForCurrentUser();
    if (businessId == null) return pending.length;
    return pending
        .where(
          (p) => (p['business_id']?.toString() ?? businessId) == businessId,
        )
        .length;
  }

  /// Sinkronkan transaksi tertunda yang dibuat saat offline secara idempoten.
  /// - Mempertahankan waktu asli saat transaksi dibuat (`tanggal`).
  /// - Nomor transaksi final (`TRX-XXXX`) diterbitkan oleh Supabase.
  /// - Aman bila dipanggil bersamaan dari beberapa layar (shared lock).
  Future<int> syncPendingTransactions({bool includeFailed = false}) async {
    if (_activeSyncFuture != null) {
      return await _activeSyncFuture!;
    }
    final future = _performSyncPendingTransactions(
      includeFailed: includeFailed,
    );
    _activeSyncFuture = future;
    try {
      return await future;
    } finally {
      _activeSyncFuture = null;
    }
  }

  Future<int> _performSyncPendingTransactions({
    required bool includeFailed,
  }) async {
    final currentUser = _supabase.auth.currentUser;
    if (currentUser == null) return 0;

    final currentBusinessId = await _authService.getCurrentBusinessId();
    final pending = await _getPendingTransactionsForCurrentUser();
    if (pending.isEmpty) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
      return 0;
    }

    // Urutkan kronologis agar urutan nomor TRX-XXXX mengikuti waktu transaksi asli
    final indexed = List<Map<String, dynamic>>.from(pending);
    indexed.sort((a, b) {
      final da = WibTime.parseUtc(a['tanggal'] ?? a['created_at']);
      final db = WibTime.parseUtc(b['tanggal'] ?? b['created_at']);
      return da.compareTo(db);
    });

    int synced = 0;
    for (final tx in indexed) {
      if (_supabase.auth.currentUser?.id != currentUser.id) break;
      final txBizId = tx['business_id']?.toString();
      if (currentBusinessId != null &&
          txBizId != null &&
          txBizId.isNotEmpty &&
          txBizId != currentBusinessId) {
        continue;
      }

      final txStatus = tx['status']?.toString() ?? 'pending_sync';
      final attempts = (tx['sync_attempts'] as num?)?.toInt() ?? 0;
      final nextRetryRaw = tx['next_retry_at'];
      final nextRetryAt = nextRetryRaw != null
          ? WibTime.parseUtc(nextRetryRaw)
          : null;

      if (!SyncRetryPolicy.shouldAttempt(
        status: txStatus,
        attempts: attempts,
        nextRetryAt: nextRetryAt,
        includeFailed: includeFailed,
        now: WibTime.nowUtc(),
      )) {
        continue;
      }

      final localId = (tx['client_tx_id'] ?? tx['id'] ?? '').toString();
      if (localId.isEmpty) continue;

      try {
        final rawItems = (tx['items'] as List?) ?? const [];
        final items = rawItems
            .map(
              (e) =>
                  TransactionItem.fromMap(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
        final originalTimeUtc = WibTime.parseUtc(
          tx['tanggal'] ?? tx['created_at'],
        );
        final totalVal = (tx['total'] as num?)?.toDouble() ?? 0.0;
        final bayarVal =
            (tx['dibayar'] as num?)?.toDouble() ??
            (tx['bayar'] as num?)?.toDouble() ??
            totalVal;
        final kembalianVal = (tx['kembalian'] as num?)?.toDouble() ?? 0.0;

        final syncedTx = await createTransaction(
          items: items,
          total: totalVal,
          bayar: bayarVal,
          kembalian: kembalianVal,
          metodePembayaran: tx['metode_pembayaran']?.toString() ?? 'Tunai',
          clientTxId: localId,
          transactionTimeUtc: originalTimeUtc,
          allowOfflineFallback: false,
          overrideBusinessId: txBizId,
        );

        await _offlineCache.removePendingTransactionById(localId);
        if (txBizId != null && txBizId.isNotEmpty) {
          await NotificationService().recordSyncSuccess(
            businessId: txBizId,
            clientTxId: localId,
            total: totalVal,
            nomorTransaksi: syncedTx.nomorTransaksi,
          );
        }
        synced++;
      } catch (e) {
        if (isNetworkError(e)) {
          // Masih offline: pertahankan status Menunggu Sinkronisasi dan hentikan loop
          await _offlineCache.updatePendingTransactionById(localId, {
            'status': 'pending_sync',
            'sync_error': null,
            'next_retry_at': null,
          });
          startAutoSyncWatcher();
          break;
        } else {
          // Kesalahan validasi/server (misal stok habis saat sync).
          // Jadwalkan retry dengan exponential backoff, batasi jumlah percobaan.
          final decision = SyncRetryPolicy.onFailure(
            attempts: attempts,
            now: WibTime.nowUtc(),
          );
          await _offlineCache.updatePendingTransactionById(localId, {
            'status': decision.status,
            'sync_attempts': decision.attempts,
            'sync_error': e.toString().replaceFirst('Exception: ', ''),
            'next_retry_at': decision.nextRetryAt?.toIso8601String(),
          });
        }
      }
    }

    final remaining = await _getPendingTransactionsForCurrentUser();
    if (remaining.isEmpty) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
    } else {
      startAutoSyncWatcher();
    }

    if (synced > 0) {
      syncEvents.value++;
    }
    unawaited(NotificationService().refreshUnreadCount());
    return synced;
  }

  Future<TransactionModel> createTransaction({
    required List<TransactionItem> items,
    required double total,
    required double bayar,
    required double kembalian,
    required String metodePembayaran,
    String? clientTxId,
    DateTime? transactionTimeUtc,
    bool allowOfflineFallback = true,
    String? overrideBusinessId,
  }) async {
    String? businessId = overrideBusinessId;
    Map<String, dynamic>? profile;
    if (businessId == null) {
      final meta = await Future.wait<dynamic>([
        _authService.getCurrentBusinessId(),
        _authService.getCurrentUserProfile(),
      ]);
      businessId = meta[0] as String?;
      profile = meta[1] as Map<String, dynamic>?;
    } else {
      profile = await _authService.getCurrentUserProfile();
    }
    final user = _supabase.auth.currentUser;
    final cashierName = profile?['nama']?.toString() ?? 'Kasir';
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Usaha tidak ditemukan');
    }

    final validItems = items
        .where(
          (i) => i.productId != null && i.productId!.isNotEmpty && i.jumlah > 0,
        )
        .toList();
    if (validItems.isEmpty) throw Exception('Item transaksi tidak valid');

    final payloadItems = validItems
        .map((i) => {'product_id': i.productId, 'jumlah': i.jumlah})
        .toList();

    // 1. Coba RPC atomik (dengan nomor_transaksi & idempotensi client_tx_id)
    try {
      final params = <String, dynamic>{
        'p_business_id': businessId,
        'p_items': payloadItems,
        'p_dibayar': bayar,
        'p_metode_pembayaran': metodePembayaran,
        'p_client_tx_id': clientTxId,
        'p_transaction_time': transactionTimeUtc?.toUtc().toIso8601String(),
      };

      dynamic res;
      try {
        res = await _supabase.rpc('checkout_transaction', params: params);
      } on PostgrestException catch (e) {
        if (_isMissingRpcOrColumnError(e)) {
          // Kompatibilitas bila DB masih memakai signature 4 parameter lama
          res = await _supabase.rpc(
            'checkout_transaction',
            params: {
              'p_business_id': businessId,
              'p_items': payloadItems,
              'p_dibayar': bayar,
              'p_metode_pembayaran': metodePembayaran,
            },
          );
        } else {
          rethrow;
        }
      }

      final map = Map<String, dynamic>.from(res as Map);
      final txId = map['id']?.toString() ?? '';
      final rpcNomor = map['nomor_transaksi']?.toString();
      final full = await getTransactionById(txId);
      if (full != null) {
        return full.copyWith(
          cashierName: full.cashierName ?? cashierName,
          nomorTransaksi: full.nomorTransaksi ?? rpcNomor,
          clientTxId: full.clientTxId ?? clientTxId,
        );
      }
      return TransactionModel(
        id: txId,
        businessId: businessId,
        nomorTransaksi: rpcNomor,
        clientTxId: map['client_tx_id']?.toString() ?? clientTxId,
        total: (map['total'] as num?)?.toDouble() ?? total,
        dibayar: (map['dibayar'] as num?)?.toDouble() ?? bayar,
        kembalian: (map['kembalian'] as num?)?.toDouble() ?? kembalian,
        metodePembayaran:
            map['metode_pembayaran']?.toString() ?? metodePembayaran,
        status: map['status']?.toString() ?? 'berhasil',
        createdAt: WibTime.parseUtc(
          map['tanggal'] ?? map['created_at'],
          fallback: transactionTimeUtc ?? WibTime.nowUtc(),
        ),
        items: validItems,
        cashierName: cashierName,
      );
    } on PostgrestException catch (e) {
      if (_isMissingRpcOrColumnError(e)) {
        // Tidak ada jalur insert langsung: transaksi wajib atomik via RPC agar
        // stok, detail, dan nomor transaksi tidak pernah setengah tersimpan.
        throw Exception(
          'Fitur checkout server belum tersedia. Jalankan '
          'seluruh migrasi dalam supabase/migrations/.',
        );
      }
      if (isNetworkError(e) && allowOfflineFallback) {
        return _saveOfflineTransaction(
          items: validItems,
          total: total,
          bayar: bayar,
          kembalian: kembalian,
          metodePembayaran: metodePembayaran,
          businessId: businessId,
          userId: user?.id,
          cashierName: cashierName,
          transactionTimeUtc: transactionTimeUtc,
        );
      }
      throw Exception(e.message);
    } catch (e) {
      if (isNetworkError(e)) {
        if (allowOfflineFallback) {
          return _saveOfflineTransaction(
            items: validItems,
            total: total,
            bayar: bayar,
            kembalian: kembalian,
            metodePembayaran: metodePembayaran,
            businessId: businessId,
            userId: user?.id,
            cashierName: cashierName,
            transactionTimeUtc: transactionTimeUtc,
          );
        }
        rethrow;
      }
      // Error bisnis/server: jangan pernah menulis transaksi lewat jalur
      // non-atomik. Lempar agar UI menampilkan kegagalan yang sebenarnya.
      rethrow;
    }
  }

  Future<TransactionModel> _saveOfflineTransaction({
    required List<TransactionItem> items,
    required double total,
    required double bayar,
    required double kembalian,
    required String metodePembayaran,
    required String businessId,
    required String? userId,
    required String cashierName,
    DateTime? transactionTimeUtc,
  }) async {
    final createdAtUtc = (transactionTimeUtc ?? WibTime.nowUtc()).toUtc();
    final offlineId = await _offlineCache.generateUniqueOfflineId(createdAtUtc);
    final isCash = metodePembayaran.toLowerCase() == 'tunai';
    final actualBayar = isCash ? bayar : total;
    final actualKembalian = isCash
        ? (actualBayar - total < 0 ? 0.0 : actualBayar - total)
        : 0.0;

    final offlineTx = TransactionModel(
      id: offlineId,
      userId: userId,
      businessId: businessId,
      clientTxId: offlineId,
      total: total,
      dibayar: actualBayar,
      kembalian: actualKembalian,
      metodePembayaran: metodePembayaran,
      status: 'pending_sync',
      createdAt: createdAtUtc,
      items: items,
      cashierName: cashierName,
    );

    await _offlineCache.addPendingTransaction(offlineTx.toMap());
    await _offlineCache.decrementCachedProductStock(
      items
          .where((it) => it.productId != null && it.productId!.isNotEmpty)
          .map((it) => {'product_id': it.productId, 'jumlah': it.jumlah})
          .toList(),
    );
    startAutoSyncWatcher();
    unawaited(NotificationService().refreshUnreadCount());

    return offlineTx;
  }

  Future<List<TransactionModel>> getTransactions({
    DateTime? start,
    DateTime? end,
    String? method,
  }) async {
    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null || businessId.isEmpty) {
      // Tanpa tenant aktif tidak ada data yang boleh ditampilkan.
      return [];
    }
    final list = <TransactionModel>[];
    final hasMethodFilter =
        method != null && method.isNotEmpty && method != 'Semua';

    try {
      var q = _supabase
          .from('transactions')
          .select(
            'id,user_id,business_id,nomor_transaksi,client_tx_id,total,dibayar,kembalian,metode_pembayaran,status,tanggal,created_at',
          )
          .eq('business_id', businessId);
      // Filter di server, bukan setelah 300 baris diambil ke perangkat.
      if (start != null) {
        q = q.gte('tanggal', start.toUtc().toIso8601String());
      }
      if (end != null) {
        q = q.lte('tanggal', end.toUtc().toIso8601String());
      }
      if (hasMethodFilter) {
        q = q.eq('metode_pembayaran', method);
      }
      final res = await q.order('tanggal', ascending: false).limit(300);
      for (final row in (res as List)) {
        final m = Map<String, dynamic>.from(row as Map);
        list.add(TransactionModel.fromMap(m));
      }
    } catch (e) {
      // Hanya kegagalan jaringan yang boleh jatuh ke mode offline. Error lain
      // (skema/izin) harus terlihat oleh pemanggil, bukan diam-diam jadi kosong.
      if (!isNetworkError(e)) {
        throw Exception(
          'Gagal memuat transaksi: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }

    // Gabungkan dengan antrian transaksi offline lokal untuk toko yang aktif
    final pending = await _getPendingTransactionsForCurrentUser();
    for (final p in pending) {
      final tx = TransactionModel.fromMap(p);
      if (tx.businessId != null &&
          tx.businessId!.isNotEmpty &&
          tx.businessId != businessId) {
        continue;
      }
      final alreadyOnServer = list.any(
        (existing) =>
            existing.id == tx.id ||
            (tx.clientTxId != null &&
                tx.clientTxId!.isNotEmpty &&
                existing.clientTxId == tx.clientTxId),
      );
      if (!alreadyOnServer) {
        list.add(tx);
      }
    }

    // Urutkan dari yang terbaru
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final startUtc = start?.toUtc();
    final endUtc = end?.toUtc();

    return list.where((tx) {
      if (hasMethodFilter &&
          tx.metodePembayaran.toLowerCase() != method.toLowerCase()) {
        return false;
      }
      if (startUtc != null && tx.createdAt.isBefore(startUtc)) return false;
      if (endUtc != null && tx.createdAt.isAfter(endUtc)) return false;
      return true;
    }).toList();
  }

  Future<TransactionModel?> getTransactionById(String id) async {
    if (id.isEmpty) return null;

    // Cek antrian offline terlebih dahulu untuk ID lokal (OFFLINE-...)
    final pending = await _getPendingTransactionsForCurrentUser();
    for (final p in pending) {
      if (p['id']?.toString() == id || p['client_tx_id']?.toString() == id) {
        return TransactionModel.fromMap(p);
      }
    }

    Map<String, dynamic>? row;
    try {
      row = await _supabase
          .from('transactions')
          .select(
            'id,user_id,business_id,nomor_transaksi,client_tx_id,total,dibayar,kembalian,metode_pembayaran,status,tanggal,created_at',
          )
          .eq('id', id)
          .maybeSingle();
    } on PostgrestException catch (e) {
      if (!_isMissingRpcOrColumnError(e)) rethrow;
      row = await _supabase
          .from('transactions')
          .select('*')
          .eq('id', id)
          .maybeSingle();
    }
    if (row == null) return null;
    final items = await _fetchTransactionDetails(
      id,
      businessId: row['business_id'] as String?,
    );
    return TransactionModel.fromMap(
      Map<String, dynamic>.from(row),
      items: items,
    );
  }

  Future<List<TransactionItem>> _fetchTransactionDetails(
    String txId, {
    required String? businessId,
  }) async {
    final role = await _authService.getCurrentUserRole(businessId: businessId);
    if (role == 'owner') {
      try {
        final details = await _supabase.rpc(
          'owner_transaction_details',
          params: {'p_transaction_id': txId},
        );
        return (details as List)
            .map(
              (row) => TransactionItem.fromMap(Map<String, dynamic>.from(row)),
            )
            .toList();
      } on PostgrestException catch (e) {
        if (!_isMissingRpcOrColumnError(e)) rethrow;
      }
    }

    final details = await _supabase
        .from('transaction_details')
        .select(
          'id,transaction_id,product_id,nama_produk,harga,jumlah,subtotal',
        )
        .eq('transaction_id', txId);
    return details
        .map((row) => TransactionItem.fromMap({...row, 'keuntungan': 0}))
        .toList();
  }

  /// Muat detail item untuk banyak transaksi tanpa N+1 query berurutan.
  /// Owner: panggil `owner_transaction_details` paralel terbatas (6 serentak)
  /// tanpa query ulang tabel `transactions` maupun `role`.
  /// Kasir / fallback DB lama: satu query batch `.inFilter` per 100 ID.
  Future<Map<String, List<TransactionItem>>> getTransactionItemsBatch(
    List<String> txIds, {
    String? businessId,
  }) async {
    final ids = txIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return {};

    final result = <String, List<TransactionItem>>{};
    final role = await _authService.getCurrentUserRole(businessId: businessId);

    if (role == 'owner') {
      var missingRpc = false;
      const concurrency = 6;
      for (var i = 0; i < ids.length; i += concurrency) {
        final end = (i + concurrency < ids.length)
            ? i + concurrency
            : ids.length;
        final chunk = ids.sublist(i, end);
        await Future.wait(
          chunk.map((txId) async {
            if (missingRpc) return;
            try {
              final details = await _supabase.rpc(
                'owner_transaction_details',
                params: {'p_transaction_id': txId},
              );
              result[txId] = (details as List)
                  .map(
                    (row) => TransactionItem.fromMap(
                      Map<String, dynamic>.from(row as Map),
                    ),
                  )
                  .toList();
            } on PostgrestException catch (e) {
              if (_isMissingRpcOrColumnError(e)) {
                missingRpc = true;
              }
            } catch (_) {}
          }),
        );
        if (missingRpc) break;
      }
      if (!missingRpc) return result;
    }

    const batchSize = 100;
    for (var i = 0; i < ids.length; i += batchSize) {
      final end = (i + batchSize < ids.length) ? i + batchSize : ids.length;
      final chunk = ids.sublist(i, end);
      try {
        final details = await _supabase
            .from('transaction_details')
            .select(
              'id,transaction_id,product_id,nama_produk,harga,jumlah,subtotal',
            )
            .inFilter('transaction_id', chunk);
        for (final row in details) {
          final item = TransactionItem.fromMap({...row, 'keuntungan': 0});
          final txId = item.transactionId;
          if (txId != null && txId.isNotEmpty) {
            (result[txId] ??= <TransactionItem>[]).add(item);
          }
        }
      } catch (_) {}
    }
    return result;
  }

  Future<Map<String, dynamic>> getTodayStats({String? businessId}) async {
    final bid = businessId ?? await _authService.getCurrentBusinessId();
    if (bid == null || bid.isEmpty) {
      throw Exception('Toko belum terhubung. Silakan login ulang.');
    }

    // Utamakan agregasi di server agar konsisten WIB dan tidak bergantung zona
    // waktu perangkat.
    try {
      final res = await _supabase.rpc(
        'get_today_stats',
        params: {'p_business_id': bid},
      );
      if (res is Map) {
        return {
          'total_omset': (res['total_omset'] as num?)?.toDouble() ?? 0.0,
          'total_transaksi': (res['total_transaksi'] as num?)?.toInt() ?? 0,
          'total_item_terjual':
              (res['total_item_terjual'] as num?)?.toInt() ?? 0,
        };
      }
    } on PostgrestException catch (e) {
      if (!_isMissingRpcOrColumnError(e)) {
        throw Exception('Gagal memuat statistik: ${e.message}');
      }
      // RPC belum diterapkan: fallback ke query klien di bawah.
    }

    final nowUtc = WibTime.nowUtc();
    final start = WibTime.startOfDayUtc(nowUtc);
    final end = WibTime.endOfDayUtc(nowUtc);
    try {
      final txs = await _supabase
          .from('transactions')
          .select('id,total,status,tanggal')
          .eq('business_id', bid)
          .eq('status', 'berhasil')
          .gte('tanggal', start.toIso8601String())
          .lte('tanggal', end.toIso8601String());
      double omset = 0;
      final ids = <String>[];
      for (final t in (txs as List)) {
        final m = Map<String, dynamic>.from(t as Map);
        omset += (m['total'] as num?)?.toDouble() ?? 0;
        final id = m['id']?.toString();
        if (id != null && id.isNotEmpty) ids.add(id);
      }

      int totalItems = 0;
      if (ids.isNotEmpty) {
        final details = await _supabase
            .from('transaction_details')
            .select('jumlah')
            .inFilter('transaction_id', ids);
        for (final d in (details as List)) {
          totalItems += ((d as Map)['jumlah'] as num?)?.toInt() ?? 0;
        }
      }

      return {
        'total_omset': omset,
        'total_transaksi': txs.length,
        'total_item_terjual': totalItems,
      };
    } catch (e) {
      throw Exception(
        'Gagal memuat statistik: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }
}
