import '../config/app_config.dart';
import '../data/default_sembako_products.dart';
import '../models/app_models.dart';
import '../services/auth_service.dart';
import '../services/offline_and_expense_service.dart';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CategoryService {
  final _supabase = Supabase.instance.client;
  final _auth = AuthService();
  final _cache = OfflineCacheService();

  static const Duration _memoryCacheTtl = Duration(minutes: 2);
  static String? _cachedBusinessId;
  static List<CategoryModel>? _cachedCategories;
  static DateTime? _cacheExpiry;

  static void clearSessionCache() {
    _cachedBusinessId = null;
    _cachedCategories = null;
    _cacheExpiry = null;
  }

  static const List<String> defaultSembakoCategories = [
    'Minyak',
    'Beras',
    'Gula & Garam',
    'Mie & Makanan Instan',
    'Bumbu Dapur',
    'Telur & Olahan',
    'Minuman',
    'Makanan Ringan / Snack',
    'Kebutuhan Rumah Tangga',
  ];

  Future<List<CategoryModel>> getCategories({
    bool autoSeed = true,
    bool forceRefresh = false,
  }) async {
    final bid = await _auth.getCurrentBusinessId();
    if (bid == null) return [];

    if (!forceRefresh &&
        _cachedBusinessId == bid &&
        _cachedCategories != null &&
        _cacheExpiry != null &&
        DateTime.now().isBefore(_cacheExpiry!)) {
      return List<CategoryModel>.from(_cachedCategories!);
    }

    try {
      final res = await _supabase
          .from('categories')
          .select()
          .eq('business_id', bid)
          .order('nama');

      final list = (res as List)
          .map(
            (e) => CategoryModel.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList();

      if (list.isEmpty && autoSeed) {
        return await seedDefaultCategories();
      }

      _cachedBusinessId = bid;
      _cachedCategories = List<CategoryModel>.from(list);
      _cacheExpiry = DateTime.now().add(_memoryCacheTtl);

      // ✅ Simpan ke cache lokal untuk offline
      await _cache.cacheCategories(
        list
            .map((c) => {'id': c.id, 'nama': c.nama, 'business_id': bid})
            .toList(),
      );

      return list;
    } catch (_) {
      // ✅ OFFLINE FALLBACK
      final cached = await _cache.getCachedCategories();
      if (cached.isNotEmpty) {
        return cached.map((e) => CategoryModel.fromMap(e)).toList();
      }
      return [];
    }
  }

  Future<List<CategoryModel>> seedDefaultCategories() async {
    final bid = await _auth.getCurrentBusinessId();
    if (bid == null) return [];
    try {
      final rows = defaultSembakoCategories
          .map((name) => {'business_id': bid, 'nama': name})
          .toList();
      final res = await _supabase
          .from('categories')
          .insert(rows)
          .select()
          .order('nama');
      clearSessionCache();
      return (res as List)
          .map(
            (e) => CategoryModel.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<CategoryModel> add(String nama) async {
    final name = nama.trim();
    if (name.isEmpty) throw Exception('Nama kategori tidak boleh kosong');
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
    try {
      final res = await _supabase
          .from('categories')
          .insert({'business_id': bid, 'nama': name})
          .select()
          .single();
      clearSessionCache();
      return CategoryModel.fromMap(Map<String, dynamic>.from(res as Map));
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> update(String id, String nama) async {
    try {
      await _supabase
          .from('categories')
          .update({'nama': nama.trim()})
          .eq('id', id);
      clearSessionCache();
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> delete(String id) async {
    await _supabase.from('categories').delete().eq('id', id);
    clearSessionCache();
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class ProductService {
  final SupabaseClient _supabase = Supabase.instance.client;
  final AuthService _authService = AuthService();
  final OfflineCacheService _cache = OfflineCacheService();

  static final Map<String, Future<int>> _activeSeeds = {};

  /// Menyaring daftar produk sembako bawaan agar tidak terjadi duplikasi
  /// terhadap nama produk yang sudah ada di toko (case-insensitive).
  @visibleForTesting
  static List<DefaultSembakoProductItem> filterMissingDefaultProducts(
    Iterable<String> existingNames,
  ) {
    final seen = existingNames
        .map((n) => n.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toSet();
    final missing = <DefaultSembakoProductItem>[];
    for (final item in kDefaultSembakoProducts) {
      final normalized = item.nama.trim().toLowerCase();
      if (normalized.isEmpty || seen.contains(normalized)) continue;
      seen.add(normalized);
      missing.add(item);
    }
    return missing;
  }

  /// Mengisi 100 data produk sembako realistis ke database secara idempoten.
  /// - Jika [force] false, hanya dijalankan otomatis satu kali per usaha.
  /// - Selalu memeriksa nama kategori & nama produk yang sudah ada di database
  ///   sehingga produk tidak akan pernah dimasukkan dua kali.
  Future<int> seedDefaultSembakoProducts({bool force = false}) async {
    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null || businessId.isEmpty) return 0;

    final existingFuture = _activeSeeds[businessId];
    if (existingFuture != null) {
      return await existingFuture;
    }

    final future = _performSeedDefaultSembakoProducts(businessId, force: force);
    _activeSeeds[businessId] = future;
    try {
      return await future;
    } finally {
      _activeSeeds.remove(businessId);
    }
  }

  Future<int> _performSeedDefaultSembakoProducts(
    String businessId, {
    required bool force,
  }) async {
    final prefKey = 'seeded_sembako_100_$businessId';
    final prefs = await SharedPreferences.getInstance();
    if (!force && prefs.getBool(prefKey) == true) {
      return 0;
    }

    // Hanya owner yang diizinkan menambah kategori & produk (sesuai RLS)
    final role = await _authService.getCurrentUserRole();
    if (role != 'owner') return 0;

    try {
      // 1. Ambil produk yang sudah ada untuk mencegah duplikasi
      final existingProdRes = await _supabase
          .from('products')
          .select('id, nama')
          .eq('business_id', businessId);
      final existingProdRows = (existingProdRes as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final existingNames = existingProdRows
          .map((r) => (r['nama'] ?? '').toString().trim().toLowerCase())
          .where((n) => n.isNotEmpty)
          .toList();

      final missingProducts = filterMissingDefaultProducts(existingNames);
      if (missingProducts.isEmpty) {
        await prefs.setBool(prefKey, true);
        return 0;
      }

      // 2. Pastikan seluruh kategori yang dibutuhkan tersedia tanpa duplikasi
      final catRes = await _supabase
          .from('categories')
          .select('id, nama')
          .eq('business_id', businessId);
      final catMap = <String, String>{};
      for (final row in (catRes as List)) {
        final m = Map<String, dynamic>.from(row as Map);
        final id = m['id']?.toString() ?? '';
        final nama = (m['nama'] ?? '').toString().trim().toLowerCase();
        if (id.isNotEmpty && nama.isNotEmpty) {
          catMap[nama] = id;
        }
      }

      final requiredCategories = <String>{
        ...CategoryService.defaultSembakoCategories,
        ...missingProducts.map((p) => p.kategori),
      };
      final missingCategoryRows = <Map<String, dynamic>>[];
      for (final catName in requiredCategories) {
        final key = catName.trim().toLowerCase();
        if (key.isNotEmpty && !catMap.containsKey(key)) {
          missingCategoryRows.add({
            'business_id': businessId,
            'nama': catName.trim(),
          });
        }
      }

      if (missingCategoryRows.isNotEmpty) {
        final insertedCats = await _supabase
            .from('categories')
            .insert(missingCategoryRows)
            .select('id, nama');
        for (final row in (insertedCats as List)) {
          final m = Map<String, dynamic>.from(row as Map);
          final id = m['id']?.toString() ?? '';
          final nama = (m['nama'] ?? '').toString().trim().toLowerCase();
          if (id.isNotEmpty && nama.isNotEmpty) {
            catMap[nama] = id;
          }
        }
      }

      // 3. Susun payload dan simpan per batch (50 item) agar stabil
      final payloads = missingProducts.map((item) {
        final catId = catMap[item.kategori.trim().toLowerCase()];
        return <String, dynamic>{
          'business_id': businessId,
          'kategori_id': catId,
          'nama': item.nama.trim(),
          'harga_beli': item.hargaBeli,
          'harga_jual': item.hargaJual,
          'stok': item.stok,
          'satuan': item.satuan,
        };
      }).toList();

      const batchSize = 50;
      for (var i = 0; i < payloads.length; i += batchSize) {
        final end = (i + batchSize < payloads.length)
            ? i + batchSize
            : payloads.length;
        await _supabase.from('products').insert(payloads.sublist(i, end));
      }

      await prefs.setBool(prefKey, true);
      return payloads.length;
    } catch (_) {
      return 0;
    }
  }

  bool _isMissingFunction(PostgrestException e) {
    final code = (e.code ?? '').toUpperCase();
    final msg = e.message.toLowerCase();
    return code == 'PGRST202' ||
        code == '42883' ||
        msg.contains('could not find the function') ||
        msg.contains('does not exist');
  }

  /// Menghapus kolom biaya dari data yang dikirim ke kasir.
  Map<String, dynamic> _sanitizeForRole(
    Map<String, dynamic> row,
    bool isOwner,
  ) {
    if (isOwner) return row;
    final copy = Map<String, dynamic>.from(row);
    copy['harga_beli'] = 0.0;
    return copy;
  }

  Future<String> uploadProductImage(XFile file) async {
    final bytes = await file.readAsBytes();
    final ext = file.name.contains('.')
        ? file.name.split('.').last.toLowerCase()
        : 'jpg';
    const allowed = {'jpg', 'jpeg', 'png', 'webp'};
    if (!allowed.contains(ext)) {
      throw Exception(
        'Format gambar tidak didukung. Gunakan JPG, PNG, atau WEBP.',
      );
    }

    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Toko belum terhubung. Silakan login ulang.');
    }

    // Path selalu diawali business_id agar policy storage dapat memverifikasi tenant.
    final fileName = '$businessId/${generateUuidV4()}.$ext';
    final mime = ext == 'png'
        ? 'image/png'
        : (ext == 'webp' ? 'image/webp' : 'image/jpeg');

    try {
      await _supabase.storage
          .from('products')
          .uploadBinary(
            fileName,
            bytes,
            fileOptions: FileOptions(contentType: mime, upsert: true),
          );
      return _supabase.storage.from('products').getPublicUrl(fileName);
    } on StorageException catch (e) {
      throw Exception(
        'Gagal mengunggah foto produk: ${e.message}. '
        'Pastikan bucket "products" sudah dibuat (lihat 20261205000003_security_hardening.sql).',
      );
    }
  }

  Future<List<ProductModel>> getProducts({
    String? search,
    String? categoryId,
  }) async {
    final isUnfiltered =
        (search == null || search.trim().isEmpty) &&
        (categoryId == null || categoryId.isEmpty);

    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null || businessId.isEmpty) {
      // Tanpa tenant aktif, jangan pernah membaca produk: mencegah data satu
      // usaha tampil pada pengguna lain.
      return [];
    }
    final role = await _authService.getCurrentUserRole(businessId: businessId);
    final isOwner = role == 'owner';
    final trimmedSearch = (search != null && search.trim().isNotEmpty)
        ? search.trim()
        : null;
    final effectiveCategoryId =
        (categoryId != null && categoryId.isNotEmpty && categoryId != 'none')
        ? categoryId
        : null;

    // Owner: pakai RPC yang menyertakan harga_beli. Kasir tidak boleh menerima
    // kolom biaya (lihat column grants di 20261205000003_security_hardening.sql).
    if (isOwner) {
      try {
        final res = await _supabase.rpc(
          'owner_list_products',
          params: {
            'p_business_id': businessId,
            'p_search': trimmedSearch,
            'p_category_id': effectiveCategoryId,
          },
        );
        var rawList = (res as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (categoryId == 'none') {
          rawList = rawList.where((e) => e['kategori_id'] == null).toList();
        }
        if (isUnfiltered) {
          await _cache.cacheProducts(rawList);
        }
        return rawList.map((e) => ProductModel.fromMap(e)).toList();
      } on PostgrestException catch (e) {
        if (!_isMissingFunction(e)) {
          throw Exception('Gagal memuat produk: ${e.message}');
        }
        // RPC belum diterapkan (DB lama): lanjut ke query langsung.
      } catch (_) {
        // Jaringan bermasalah: lanjut ke query langsung / cache.
      }
    }

    final columns = isOwner
        ? 'id,business_id,kategori_id,nama,harga_jual,harga_beli,stok,satuan,gambar_url,created_at,categories(nama)'
        : 'id,business_id,kategori_id,nama,harga_jual,stok,satuan,gambar_url,created_at,categories(nama)';

    try {
      dynamic query = _supabase
          .from('products')
          .select(columns)
          .eq('business_id', businessId);
      if (categoryId != null && categoryId.isNotEmpty) {
        if (categoryId == 'none') {
          query = query.filter('kategori_id', 'is', null);
        } else {
          query = query.eq('kategori_id', categoryId);
        }
      }
      if (trimmedSearch != null) {
        query = query.ilike('nama', '%$trimmedSearch%');
      }
      final res = await query.order('nama');
      final rawList = (res as List)
          .map(
            (e) =>
                _sanitizeForRole(Map<String, dynamic>.from(e as Map), isOwner),
          )
          .toList();

      if (isUnfiltered) {
        await _cache.cacheProducts(rawList);
      }
      return rawList.map((e) => ProductModel.fromMap(e)).toList();
    } catch (_) {
      // Fallback tanpa join, tetap ter-scope ke tenant.
      try {
        final fallbackColumns = isOwner
            ? 'id,business_id,kategori_id,nama,harga_jual,harga_beli,stok,satuan,gambar_url,created_at'
            : 'id,business_id,kategori_id,nama,harga_jual,stok,satuan,gambar_url,created_at';
        dynamic q = _supabase
            .from('products')
            .select(fallbackColumns)
            .eq('business_id', businessId);
        if (categoryId != null && categoryId.isNotEmpty) {
          if (categoryId == 'none') {
            q = q.filter('kategori_id', 'is', null);
          } else {
            q = q.eq('kategori_id', categoryId);
          }
        }
        if (trimmedSearch != null) {
          q = q.ilike('nama', '%$trimmedSearch%');
        }
        final res = await q.order('nama');
        final rawList = (res as List)
            .map(
              (e) => _sanitizeForRole(
                Map<String, dynamic>.from(e as Map),
                isOwner,
              ),
            )
            .toList();
        if (isUnfiltered) {
          await _cache.cacheProducts(rawList);
        }
        return rawList.map((e) => ProductModel.fromMap(e)).toList();
      } catch (_) {
        // OFFLINE FALLBACK: cache lokal tenant aktif.
        final cached = await _cache.getCachedProducts();
        if (cached.isEmpty) return [];
        var results = cached
            .map((e) => ProductModel.fromMap(_sanitizeForRole(e, isOwner)))
            .toList();

        if (trimmedSearch != null) {
          final q = trimmedSearch.toLowerCase();
          results = results
              .where((p) => p.nama.toLowerCase().contains(q))
              .toList();
        }
        if (categoryId != null && categoryId.isNotEmpty) {
          if (categoryId == 'none') {
            results = results.where((p) => p.kategoriId == null).toList();
          } else {
            results = results.where((p) => p.kategoriId == categoryId).toList();
          }
        }
        return results;
      }
    }
  }

  Future<void> addProduct(ProductModel product) async {
    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null) {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        throw Exception('Sesi login telah berakhir. Silakan login kembali.');
      }
      final err = _authService.lastEnsureError;
      if (err != null && err.isNotEmpty) {
        throw Exception(
          'Gagal menghubungkan toko ($err). Pastikan migrasi database di supabase/migrations/ sudah diterapkan.',
        );
      }
      throw Exception(
        'Toko belum terhubung ke database. Pastikan migrasi database di supabase/migrations/ sudah diterapkan.',
      );
    }
    final userId = _supabase.auth.currentUser?.id;
    final data = product.copyWith(businessId: businessId).toInsertMap();
    if (userId != null) data['user_id'] = userId;
    try {
      await _supabase.from('products').insert(data);
    } on PostgrestException catch (e) {
      if (e.message.toLowerCase().contains('user_id')) {
        data.remove('user_id');
        await _supabase.from('products').insert(data);
      } else {
        throw Exception(e.message);
      }
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> updateProduct(ProductModel product) async {
    final data = <String, dynamic>{
      'nama': product.nama.trim(),
      'kategori_id': product.kategoriId,
      'harga_jual': product.hargaJual,
      'harga_beli': product.hargaBeli,
      'stok': product.stok,
      'satuan': product.satuan,
      'gambar_url': product.gambarUrl,
    };
    try {
      await _supabase.from('products').update(data).eq('id', product.id);
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> deleteProduct(String id) async {
    await _supabase.from('products').delete().eq('id', id);
  }

  Future<void> adjustStock({
    required String productId,
    required int delta, // positive add, negative remove
    required String jenis,
    String? keterangan,
  }) async {
    // Jalur utama: RPC atomik yang memverifikasi owner + mencatat pergerakan stok.
    try {
      await _supabase.rpc(
        'adjust_stock',
        params: {
          'p_product_id': productId,
          'p_delta': delta,
          'p_jenis': jenis,
          'p_keterangan': keterangan,
        },
      );
      return;
    } on PostgrestException catch (e) {
      if (!_isMissingFunction(e)) {
        throw Exception(e.message);
      }
      // RPC belum diterapkan (DB lama): gunakan fallback di bawah.
    }

    final businessId = await _authService.getCurrentBusinessId();
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Toko belum terhubung. Silakan login ulang.');
    }
    final user = _supabase.auth.currentUser;

    final prod = await _supabase
        .from('products')
        .select('stok')
        .eq('id', productId)
        .eq('business_id', businessId)
        .maybeSingle();
    if (prod == null) throw Exception('Produk tidak ditemukan');
    final current = (prod['stok'] as num?)?.toInt() ?? 0;
    final newStock = current + delta;
    if (newStock < 0) throw Exception('Stok tidak boleh negatif');

    await _supabase
        .from('products')
        .update({'stok': newStock})
        .eq('id', productId)
        .eq('business_id', businessId);
    try {
      await _supabase.from('stock_movements').insert({
        'business_id': businessId,
        'product_id': productId,
        'user_id': user?.id,
        'jenis': jenis,
        'jumlah': delta,
        'keterangan': keterangan,
        'tanggal': WibTime.nowUtc().toIso8601String(),
      });
    } on PostgrestException catch (e) {
      // Setelah hardening, direct insert stock_movements ditolak. RPC di atas
      // seharusnya sudah menangani; jangan sembunyikan kegagalan audit trail.
      throw Exception('Gagal mencatat pergerakan stok: ${e.message}');
    }
  }
}
