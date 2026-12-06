import '../config/app_config.dart';
import '../models/app_models.dart';
import 'auth_service.dart';

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Layanan cache offline sederhana menggunakan SharedPreferences.
/// Menyimpan data produk, kategori, dan transaksi antrian secara lokal
/// agar aplikasi tetap bisa digunakan saat tidak ada koneksi internet.
///
/// Cache produk/kategori dipisahkan per usaha (`_<businessId>`) supaya data
/// satu tenant tidak pernah tampil pada tenant lain di perangkat yang sama.
class OfflineCacheService {
  static const _keyProducts = 'offline_products';
  static const _keyCategories = 'offline_categories';
  static const _keyPendingTransactions = 'offline_pending_tx';
  static const _keyOfflineTxSeq = 'offline_tx_seq';
  static const _keyLastSync = 'offline_last_sync';
  static const _keyActiveBusiness = 'offline_active_business';

  /// Serialisasi baca-ubah-tulis pada antrian offline agar dua proses yang
  /// berjalan bersamaan tidak saling menimpa (silent duplicate / lost update).
  static Future<void> _pendingLock = Future<void>.value();

  Future<T> _withPendingLock<T>(Future<T> Function() action) async {
    final previous = _pendingLock;
    final gate = Completer<void>();
    _pendingLock = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
    }
  }

  /// Menetapkan usaha aktif. Dipanggil saat login/logout agar cache dan
  /// antrian offline selalu terikat ke tenant yang benar.
  Future<void> setActiveBusiness(String? businessId) async {
    final prefs = await SharedPreferences.getInstance();
    final value = businessId?.trim();
    if (value == null || value.isEmpty) {
      await prefs.remove(_keyActiveBusiness);
    } else {
      await prefs.setString(_keyActiveBusiness, value);
    }
  }

  String _scopedKey(SharedPreferences prefs, String base) {
    final bid = prefs.getString(_keyActiveBusiness);
    return (bid == null || bid.isEmpty) ? base : '${base}_$bid';
  }

  String? _activeBusinessId(SharedPreferences prefs) {
    final bid = prefs.getString(_keyActiveBusiness);
    return (bid == null || bid.isEmpty) ? null : bid;
  }

  /// Membaca nilai ter-scope. Tanpa tenant aktif, cache TIDAK dibaca sama
  /// sekali—lebih aman menampilkan kosong daripada menampilkan data tenant lain.
  Future<String?> _readScoped(SharedPreferences prefs, String base) async {
    final bid = prefs.getString(_keyActiveBusiness);
    if (bid == null || bid.isEmpty) return null;
    return prefs.getString('${base}_$bid');
  }

  // ───────── PRODUCTS ─────────

  /// Simpan daftar produk ke cache lokal
  Future<void> cacheProducts(List<Map<String, dynamic>> products) async {
    final prefs = await SharedPreferences.getInstance();
    final bid = prefs.getString(_keyActiveBusiness);
    if (bid == null || bid.isEmpty) return;
    await prefs.setString(
      _scopedKey(prefs, _keyProducts),
      jsonEncode(products),
    );
    await prefs.setString(
      _scopedKey(prefs, _keyLastSync),
      WibTime.nowUtc().toIso8601String(),
    );
  }

  /// Ambil produk dari cache lokal
  Future<List<Map<String, dynamic>>> getCachedProducts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _readScoped(prefs, _keyProducts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Kurangi stok pada cache lokal saat transaksi offline agar stok lokal tetap akurat.
  /// Saat online kembali, data stok dari server tetap menjadi sumber kebenaran utama.
  Future<void> decrementCachedProductStock(
    List<Map<String, dynamic>> soldItems,
  ) async {
    if (soldItems.isEmpty) return;
    final products = await getCachedProducts();
    if (products.isEmpty) return;

    final qtyByProductId = <String, int>{};
    for (final it in soldItems) {
      final pid = it['product_id']?.toString() ?? '';
      final qty = (it['jumlah'] as num?)?.toInt() ?? 0;
      if (pid.isNotEmpty && qty > 0) {
        qtyByProductId[pid] = (qtyByProductId[pid] ?? 0) + qty;
      }
    }
    if (qtyByProductId.isEmpty) return;

    bool changed = false;
    for (final p in products) {
      final pid = p['id']?.toString() ?? '';
      final delta = qtyByProductId[pid];
      if (delta != null && delta > 0) {
        final current = (p['stok'] as num?)?.toInt() ?? 0;
        final next = current - delta;
        p['stok'] = next < 0 ? 0 : next;
        changed = true;
      }
    }

    if (changed) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _scopedKey(prefs, _keyProducts),
        jsonEncode(products),
      );
    }
  }

  // ───────── CATEGORIES ─────────

  /// Simpan daftar kategori ke cache lokal
  Future<void> cacheCategories(List<Map<String, dynamic>> categories) async {
    final prefs = await SharedPreferences.getInstance();
    final bid = prefs.getString(_keyActiveBusiness);
    if (bid == null || bid.isEmpty) return;
    await prefs.setString(
      _scopedKey(prefs, _keyCategories),
      jsonEncode(categories),
    );
  }

  /// Ambil kategori dari cache lokal
  Future<List<Map<String, dynamic>>> getCachedCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _readScoped(prefs, _keyCategories);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  // ───────── PENDING TRANSACTIONS (ANTRIAN OFFLINE) ─────────

  /// Membuat ID lokal unik yang mudah dikenali sebelum disinkronkan ke server.
  /// Contoh: `OFFLINE-20261202-132950-001`
  Future<String> generateUniqueOfflineId([DateTime? timestampUtc]) async {
    final previous = _pendingLock;
    final gate = Completer<void>();
    _pendingLock = gate.future;
    await previous;
    try {
      final prefs = await SharedPreferences.getInstance();
      final nextSeq = (prefs.getInt(_keyOfflineTxSeq) ?? 0) + 1;
      await prefs.setInt(_keyOfflineTxSeq, nextSeq);
      final stamp = WibTime.formatCompactStamp(
        timestampUtc ?? WibTime.nowUtc(),
      );
      return 'OFFLINE-$stamp-${nextSeq.toString().padLeft(3, '0')}';
    } finally {
      gate.complete();
    }
  }

  /// Membaca seluruh antrian tanpa filter tenant. Dipakai internal untuk
  /// operasi mutasi agar data tenant lain tidak ikut terhapus.
  Future<List<Map<String, dynamic>>> _readAllPending(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(_keyPendingTransactions);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Simpan transaksi yang dibuat saat offline ke antrian lokal (idempoten berdasar id/client_tx_id)
  Future<void> addPendingTransaction(Map<String, dynamic> tx) async {
    await _withPendingLock(() async {
      final prefs = await SharedPreferences.getInstance();
      final list = await _readAllPending(prefs);
      final key = (tx['client_tx_id'] ?? tx['id'] ?? '').toString();
      if (key.isNotEmpty &&
          list.any(
            (e) => (e['client_tx_id'] ?? e['id'] ?? '').toString() == key,
          )) {
        return;
      }
      list.add(tx);
      await prefs.setString(_keyPendingTransactions, jsonEncode(list));
    });
  }

  /// Ambil transaksi tertunda untuk tenant aktif saja.
  Future<List<Map<String, dynamic>>> getPendingTransactions() async {
    final prefs = await SharedPreferences.getInstance();
    final active = _activeBusinessId(prefs);
    // Tanpa tenant aktif, jangan pernah menampilkan antrian (bisa lintas toko).
    if (active == null) return [];
    final list = await _readAllPending(prefs);
    return list.where((e) {
      final bid = e['business_id']?.toString();
      return bid == null || bid.isEmpty || bid == active;
    }).toList();
  }

  /// Perbarui data transaksi offline (misal status `sync_failed` + pesan error)
  Future<void> updatePendingTransactionById(
    String localId,
    Map<String, dynamic> patch,
  ) async {
    await _withPendingLock(() async {
      final prefs = await SharedPreferences.getInstance();
      final list = await _readAllPending(prefs);
      bool updated = false;
      for (int i = 0; i < list.length; i++) {
        final itemKey = (list[i]['client_tx_id'] ?? list[i]['id'] ?? '')
            .toString();
        if (itemKey == localId || list[i]['id']?.toString() == localId) {
          list[i] = {...list[i], ...patch};
          updated = true;
          break;
        }
      }
      if (updated) {
        await prefs.setString(_keyPendingTransactions, jsonEncode(list));
      }
    });
  }

  /// Hapus satu transaksi tertunda berdasarkan ID lokal / `client_tx_id`
  Future<void> removePendingTransactionById(String localId) async {
    await _withPendingLock(() async {
      final prefs = await SharedPreferences.getInstance();
      final list = await _readAllPending(prefs);
      final before = list.length;
      list.removeWhere(
        (e) =>
            (e['client_tx_id'] ?? '').toString() == localId ||
            (e['id'] ?? '').toString() == localId,
      );
      if (list.length != before) {
        await prefs.setString(_keyPendingTransactions, jsonEncode(list));
      }
    });
  }

  /// Hapus semua transaksi tertunda milik tenant aktif (bukan tenant lain).
  Future<void> clearPendingTransactions() async {
    await _withPendingLock(() async {
      final prefs = await SharedPreferences.getInstance();
      final active = _activeBusinessId(prefs);
      final list = await _readAllPending(prefs);
      if (active == null) {
        await prefs.remove(_keyPendingTransactions);
        return;
      }
      final remaining = list.where((e) {
        final bid = e['business_id']?.toString();
        return bid != null && bid.isNotEmpty && bid != active;
      }).toList();
      if (remaining.isEmpty) {
        await prefs.remove(_keyPendingTransactions);
      } else {
        await prefs.setString(_keyPendingTransactions, jsonEncode(remaining));
      }
    });
  }

  /// Jumlah transaksi yang menunggu / gagal di-sync untuk tenant aktif.
  Future<int> pendingCount() async {
    final list = await getPendingTransactions();
    return list.length;
  }

  // ───────── STATUS ─────────

  /// Kapan terakhir kali data di-sync dari server
  Future<DateTime?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _readScoped(prefs, _keyLastSync);
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  /// Bersihkan cache produk/kategori tenant aktif saat logout.
  /// Antrian transaksi offline sengaja TIDAK dihapus agar penjualan yang belum
  /// tersinkron tetap aman dan dapat dikirim saat login kembali.
  Future<void> clearSessionCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_scopedKey(prefs, _keyProducts));
    await prefs.remove(_scopedKey(prefs, _keyCategories));
    await prefs.remove(_scopedKey(prefs, _keyLastSync));
  }

  Future<void> removeAccountData(String userId) async {
    await _withPendingLock(() async {
      final prefs = await SharedPreferences.getInstance();
      final list = await _readAllPending(prefs);
      list.removeWhere((row) => row['user_id'] == userId);
      await prefs.setString(_keyPendingTransactions, jsonEncode(list));
    });
    await clearSessionCache();
  }

  /// Hapus semua cache (termasuk antrian offline). Gunakan hanya untuk reset total.
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyProducts);
    await prefs.remove(_keyCategories);
    await prefs.remove(_keyPendingTransactions);
    await prefs.remove(_keyOfflineTxSeq);
    await prefs.remove(_keyLastSync);
    await prefs.remove(_keyActiveBusiness);
    final keys = prefs.getKeys().toList();
    for (final key in keys) {
      if (key.startsWith('${_keyProducts}_') ||
          key.startsWith('${_keyCategories}_') ||
          key.startsWith('${_keyLastSync}_')) {
        await prefs.remove(key);
      }
    }
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class ExpenseService {
  final _supabase = Supabase.instance.client;
  final _auth = AuthService();

  Future<List<ExpenseModel>> getExpenses({
    DateTime? start,
    DateTime? end,
  }) async {
    final bid = await _auth.getCurrentBusinessId();
    if (bid == null) {
      throw Exception('Toko belum terhubung. Silakan login ulang.');
    }
    try {
      var q = _supabase.from('expenses').select().eq('business_id', bid);
      if (start != null) q = q.gte('tanggal', start.toIso8601String());
      if (end != null) q = q.lte('tanggal', end.toIso8601String());
      final res = await q.order('tanggal', ascending: false);
      return (res as List)
          .map((e) => ExpenseModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } on PostgrestException catch (e) {
      throw Exception('Gagal memuat pengeluaran: ${e.message}');
    } catch (e) {
      throw Exception(
        'Gagal memuat pengeluaran: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<void> add(ExpenseModel expense) async {
    final bid = await _auth.getCurrentBusinessId();
    if (bid == null) {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        throw Exception('Sesi login telah berakhir. Silakan login kembali.');
      }
      final err = _auth.lastEnsureError;
      if (err != null && err.isNotEmpty) {
        throw Exception(
          'Gagal menghubungkan toko ($err). Pastikan migrasi database di supabase/migrations/ sudah diterapkan.',
        );
      }
      throw Exception(
        'Toko belum terhubung ke database. Pastikan migrasi database di supabase/migrations/ sudah diterapkan.',
      );
    }
    final uid = _supabase.auth.currentUser?.id;
    final data = expense
        .copyWithIds(businessId: bid, userId: uid)
        .toInsertMap();
    try {
      await _supabase.from('expenses').insert(data);
    } on PostgrestException catch (e) {
      if (e.message.toLowerCase().contains('user_id')) {
        data.remove('user_id');
        await _supabase.from('expenses').insert(data);
      } else {
        throw Exception(e.message);
      }
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> delete(String id) async {
    await _supabase.from('expenses').delete().eq('id', id);
  }
}

extension on ExpenseModel {
  ExpenseModel copyWithIds({String? businessId, String? userId}) =>
      ExpenseModel(
        id: id,
        businessId: businessId ?? this.businessId,
        userId: userId ?? this.userId,
        namaPengeluaran: namaPengeluaran,
        kategori: kategori,
        jumlah: jumlah,
        keterangan: keterangan,
        tanggal: tanggal,
        createdAt: createdAt,
      );
}
