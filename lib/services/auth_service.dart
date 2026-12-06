import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String generateUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant RFC4122
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}

class AuthService {
  final SupabaseClient _supabase = Supabase.instance.client;
  String? _lastEnsureError;
  String? get lastEnsureError => _lastEnsureError;

  static const Duration _cacheTtl = Duration(seconds: 60);
  static String? _cachedUserId;
  static String? _cachedBusinessId;
  static String? _cachedRole;
  static String? _cachedBusinessName;
  static Map<String, dynamic>? _cachedProfile;
  static DateTime? _cacheExpiry;

  /// Bersihkan cache sesi di memori saat akun berubah/logout.
  static void clearSessionCache() {
    _cachedUserId = null;
    _cachedBusinessId = null;
    _cachedRole = null;
    _cachedBusinessName = null;
    _cachedProfile = null;
    _cacheExpiry = null;
  }

  static bool _isCacheValidFor(String userId) {
    final expiry = _cacheExpiry;
    return _cachedUserId == userId &&
        expiry != null &&
        DateTime.now().isBefore(expiry);
  }

  static void _touchCache(String userId) {
    if (_cachedUserId != userId) {
      clearSessionCache();
      _cachedUserId = userId;
    }
    _cacheExpiry = DateTime.now().add(_cacheTtl);
  }

  static String? _normalizeRole(Object? raw) {
    if (raw == null) return null;
    final r = raw.toString().toLowerCase();
    if (r == 'owner') return 'owner';
    if (r == 'cashier' || r == 'kasir') return 'cashier';
    return null;
  }

  User? get currentUser => _supabase.auth.currentUser;

  Future<void> signUp({
    required String nama,
    required String email,
    required String password,
    required String namaUsaha,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail) ||
        cleanEmail.endsWith('@cashier.kedaiqyu.app') ||
        cleanEmail.endsWith('@cashier.kedaiqyu.local')) {
      throw const AuthException('Gunakan alamat email pribadi yang valid.');
    }
    if (password.length < 6) {
      throw const AuthException('Password minimal 6 karakter.');
    }
    if (nama.trim().isEmpty || namaUsaha.trim().isEmpty) {
      throw const AuthException('Nama dan nama usaha wajib diisi.');
    }

    clearSessionCache();
    final response = await _supabase.auth.signUp(
      email: cleanEmail,
      password: password,
      data: {'nama': nama.trim(), 'business_name': namaUsaha.trim()},
    );
    final user = response.user;
    if (user?.identities?.isEmpty == true) {
      throw const AuthException('Email sudah terdaftar. Silakan login.');
    }
    if (response.session == null || user == null) {
      throw const AuthException(
        'Sesi belum tersedia. Hubungi pengelola KedaiQyu.',
      );
    }

    final business = await ensureBusinessForUser(
      user: user,
      nama: nama,
      namaUsaha: namaUsaha,
    );
    if (business == null) {
      await signOut();
      throw const AuthException(
        'Akun berhasil dibuat, tetapi usaha belum siap. Silakan login untuk mencoba lagi.',
      );
    }
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    clearSessionCache();
    final res = await _supabase.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await ensureProfile();
    return res;
  }

  Future<void> ensureProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    try {
      final existing = await _supabase
          .from('profiles')
          .select('id')
          .eq('id', user.id)
          .maybeSingle();
      if (existing == null) {
        final meta = user.userMetadata ?? {};
        // Otorisasi TIDAK ditulis ke profil: role hanya boleh berasal dari
        // business_members yang dikelola server/trigger.
        final payload = <String, dynamic>{
          'id': user.id,
          'nama': meta['nama'] ?? user.email?.split('@').first ?? 'Pengguna',
          'email': user.email,
        };
        try {
          await _supabase.from('profiles').upsert(payload);
        } catch (_) {
          // beberapa skema lama tidak punya kolom email
          payload.remove('email');
          await _supabase.from('profiles').upsert(payload);
        }
      }
    } catch (_) {}
  }

  Future<String?> ensureBusinessForUser({
    User? user,
    String? namaUsaha,
    String? nama,
  }) async {
    final u = user ?? _supabase.auth.currentUser;
    if (u == null) return null;

    final meta = u.userMetadata ?? {};
    final email = u.email?.toLowerCase() ?? '';
    if (email.endsWith('@cashier.kedaiqyu.app') ||
        email.endsWith('@cashier.kedaiqyu.local')) {
      return null;
    }

    final bizName = (namaUsaha != null && namaUsaha.trim().isNotEmpty)
        ? namaUsaha.trim()
        : ((meta['business_name']?.toString() ?? '').trim().isNotEmpty
              ? meta['business_name']!.toString().trim()
              : 'KedaiQyu');
    final displayName = (nama != null && nama.trim().isNotEmpty)
        ? nama.trim()
        : ((meta['nama']?.toString() ?? '').trim().isNotEmpty
              ? meta['nama']!.toString().trim()
              : (u.email?.split('@').first ?? 'Owner'));

    // 1. Pastikan profil ada (role tidak ditulis: otorisasi ada di business_members)
    try {
      await _supabase.from('profiles').upsert({
        'id': u.id,
        'nama': displayName,
        'email': u.email,
      });
    } catch (_) {}

    // 2. Coba RPC jika tersedia
    try {
      final res = await _supabase.rpc(
        'create_business_for_current_user',
        params: {'p_nama_usaha': bizName, 'p_nama': displayName},
      );
      if (res != null && res.toString().isNotEmpty) {
        clearSessionCache();
        return res.toString();
      }
    } catch (_) {}

    // 3. Fallback: buat id eksplisit agar tidak terkena RLS SELECT check
    final newId = generateUuidV4();
    try {
      await _supabase.from('businesses').insert({
        'id': newId,
        'nama_usaha': bizName,
        'pemilik_id': u.id,
      });

      _lastEnsureError = null;
      clearSessionCache();
      return newId;
    } on PostgrestException catch (e) {
      _lastEnsureError = e.message;
      debugPrint('Error inserting business: ${e.message} (code: ${e.code})');
    } catch (e) {
      _lastEnsureError = e.toString();
    }
    return null;
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _supabase.auth.currentUser;
    final email = user?.email;
    if (_supabase.auth.currentSession == null ||
        user == null ||
        email == null) {
      throw const AuthException('Sesi berakhir. Silakan masuk kembali.');
    }
    if (currentPassword.isEmpty || newPassword.length < 6) {
      throw const AuthException(
        'Isi password saat ini dan minimal 6 karakter untuk password baru.',
      );
    }
    final authenticated = await _supabase.auth.signInWithPassword(
      email: email,
      password: currentPassword,
    );
    if (authenticated.user?.id != user.id ||
        authenticated.session == null ||
        _supabase.auth.currentUser?.id != user.id) {
      throw const AuthException('Sesi berubah. Silakan masuk kembali.');
    }
    await _supabase.auth.updateUser(
      UserAttributes(password: newPassword, currentPassword: currentPassword),
    );
  }

  Future<Map<String, dynamic>?> getCurrentUserProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return null;
    if (_isCacheValidFor(user.id) && _cachedProfile != null) {
      return _cachedProfile;
    }
    try {
      final profile = await _supabase
          .from('profiles')
          .select('id, nama, email')
          .eq('id', user.id)
          .maybeSingle();
      if (profile != null) {
        _touchCache(user.id);
        _cachedProfile = profile;
        return profile;
      }
    } catch (_) {}
    final meta = user.userMetadata ?? {};
    return {
      'id': user.id,
      'nama': meta['nama'] ?? user.email?.split('@').first ?? 'Pengguna',
      'email': user.email ?? '-',
    };
  }

  Future<String?> getCurrentBusinessId({bool autoCreateIfOwner = true}) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return null;
    if (_isCacheValidFor(user.id) && _cachedBusinessId != null) {
      return _cachedBusinessId;
    }

    // 1. Cek business_members (sekalian ambil role agar hemat 1 round-trip)
    try {
      final data = await _supabase
          .from('business_members')
          .select('business_id, role')
          .eq('user_id', user.id)
          .limit(1)
          .maybeSingle();
      if (data != null && data['business_id'] != null) {
        final bid = data['business_id'].toString();
        _touchCache(user.id);
        _cachedBusinessId = bid;
        final normalizedRole = _normalizeRole(data['role']);
        if (normalizedRole != null) _cachedRole = normalizedRole;
        return bid;
      }
    } catch (_) {}

    // 2. Cek businesses (pemilik_id)
    try {
      final b = await _supabase
          .from('businesses')
          .select('id, nama_usaha')
          .eq('pemilik_id', user.id)
          .limit(1)
          .maybeSingle();
      if (b != null && b['id'] != null) {
        // Membership owner dibuat oleh trigger database (ensure_owner_membership),
        // bukan oleh klien. Klien tidak boleh menulis role sendiri.
        final bid = b['id'].toString();
        _touchCache(user.id);
        _cachedBusinessId = bid;
        if (b['nama_usaha'] != null) {
          _cachedBusinessName = b['nama_usaha'].toString();
        }
        return bid;
      }
    } catch (_) {}

    if (autoCreateIfOwner) {
      try {
        final created = await ensureBusinessForUser(user: user);
        if (created != null && created.isNotEmpty) {
          _touchCache(user.id);
          _cachedBusinessId = created;
          return created;
        }
      } catch (e) {
        debugPrint('Auto ensure business error: $e');
      }
    }

    return null;
  }

  // Returns 'owner' or 'cashier'
  Future<String> getCurrentUserRole({String? businessId}) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return 'cashier';
    if (_isCacheValidFor(user.id) &&
        _cachedRole != null &&
        (businessId == null || businessId == _cachedBusinessId)) {
      return _cachedRole!;
    }
    final bizId = businessId ?? await getCurrentBusinessId();
    if (_isCacheValidFor(user.id) &&
        _cachedRole != null &&
        bizId == _cachedBusinessId) {
      return _cachedRole!;
    }
    if (bizId != null) {
      try {
        final data = await _supabase
            .from('business_members')
            .select('role')
            .eq('user_id', user.id)
            .eq('business_id', bizId)
            .maybeSingle();
        final normalized = _normalizeRole(data?['role']);
        if (normalized != null) {
          _touchCache(user.id);
          _cachedBusinessId = bizId;
          _cachedRole = normalized;
          return normalized;
        }
      } catch (_) {}
    }

    // Sumber otorisasi hanya business_members / kepemilikan usaha.
    // profiles.role dan metadata klien TIDAK dipakai: keduanya dapat diubah
    // pengguna sendiri sehingga tidak aman untuk menentukan akses.
    return 'cashier';
  }

  Future<Map<String, dynamic>> getCurrentBusinessData() async {
    final user = _supabase.auth.currentUser;
    if (user == null) throw Exception('Pengguna belum login.');
    final results = await Future.wait<dynamic>([
      getCurrentUserProfile(),
      getCurrentBusinessId(),
    ]);
    final profile = results[0] as Map<String, dynamic>?;
    final String? businessId = results[1] as String?;
    String namaUsaha = 'KedaiQyu';
    String role = 'cashier';

    if (businessId != null) {
      if (_isCacheValidFor(user.id) &&
          _cachedBusinessId == businessId &&
          _cachedBusinessName != null) {
        namaUsaha = _cachedBusinessName!;
        role = await getCurrentUserRole(businessId: businessId);
      } else {
        final bizResults = await Future.wait<dynamic>([
          () async {
            try {
              final biz = await _supabase
                  .from('businesses')
                  .select('nama_usaha')
                  .eq('id', businessId)
                  .maybeSingle();
              return biz?['nama_usaha']?.toString();
            } catch (_) {
              return null;
            }
          }(),
          getCurrentUserRole(businessId: businessId),
        ]);
        final fetchedName = bizResults[0] as String?;
        if (fetchedName != null && fetchedName.isNotEmpty) {
          namaUsaha = fetchedName;
          _touchCache(user.id);
          _cachedBusinessName = fetchedName;
        }
        role = bizResults[1] as String;
      }
    } else {
      // fallback metadata
      final metaBiz = user.userMetadata?['business_name']?.toString();
      if (metaBiz != null && metaBiz.trim().isNotEmpty) {
        namaUsaha = metaBiz.trim();
      }
      role = await getCurrentUserRole();
    }

    return {
      'business_id': businessId,
      'nama_usaha': namaUsaha,
      'nama_user':
          profile?['nama'] ?? user.email?.split('@').first ?? 'Pengguna',
      'email': user.email ?? '-',
      'role': role, // owner | cashier
    };
  }

  /// Memperbarui nama profil pengguna yang sedang login (Owner maupun Kasir).
  /// Divalidasi oleh RLS `profiles_update_own` (`id = auth.uid()`).
  Future<void> updateProfileName(String nama) async {
    final user = _supabase.auth.currentUser;
    if (user == null) throw Exception('Sesi login telah berakhir.');
    final cleanName = nama.trim();
    if (cleanName.length < 2) {
      throw Exception('Nama profil minimal 2 karakter.');
    }
    try {
      await _supabase
          .from('profiles')
          .update({'nama': cleanName})
          .eq('id', user.id)
          .select('id')
          .single();
      if (_cachedProfile != null && _cachedUserId == user.id) {
        _cachedProfile = {..._cachedProfile!, 'nama': cleanName};
      } else {
        _cachedProfile = null;
      }
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Memperbarui nama toko (khusus Owner).
  /// Divalidasi oleh RLS `businesses_update_owner` (`is_business_owner(id)`).
  Future<void> updateBusinessName(String namaUsaha) async {
    final user = _supabase.auth.currentUser;
    if (user == null) throw Exception('Sesi login telah berakhir.');
    final cleanName = namaUsaha.trim();
    if (cleanName.length < 2) {
      throw Exception('Nama toko minimal 2 karakter.');
    }
    final businessId = await getCurrentBusinessId(autoCreateIfOwner: false);
    if (businessId == null || businessId.isEmpty) {
      throw Exception('Toko belum terhubung.');
    }
    final role = await getCurrentUserRole(businessId: businessId);
    if (role != 'owner') {
      throw Exception('Hanya Owner yang dapat mengubah nama toko.');
    }
    try {
      await _supabase
          .from('businesses')
          .update({'nama_usaha': cleanName})
          .eq('id', businessId)
          .select('id')
          .single();
      if (_cachedUserId == user.id && _cachedBusinessId == businessId) {
        _cachedBusinessName = cleanName;
      }
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  Future<Map<String, dynamic>> checkCashierInvitation(
    String code, {
    required bool confirm,
  }) async {
    final result = await _supabase.rpc(
      'redeem_cashier_invitation',
      params: {'p_code': code, 'p_confirm': confirm},
    );
    if (confirm) clearSessionCache();
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> signOut() async {
    clearSessionCache();
    await _supabase.auth.signOut();
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class MemberService {
  final SupabaseClient _supabase = Supabase.instance.client;
  final AuthService _authService = AuthService();

  Future<String?> _getBusinessId() async => _authService.getCurrentBusinessId();

  String usernameToInternalEmail(String username) {
    final u = username.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9._-]'),
      '',
    );
    if (u.isEmpty) throw Exception('Username tidak valid');
    return '$u@cashier.kedaiqyu.app';
  }

  Future<List<Map<String, dynamic>>> getMembers() async {
    final businessId = await _getBusinessId();
    if (businessId == null) return [];
    try {
      final res = await _supabase.rpc(
        'list_business_members',
        params: {'p_business_id': businessId},
      );
      return (res as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {}
    try {
      final res = await _supabase
          .from('business_members')
          .select('id,user_id,role,created_at')
          .eq('business_id', businessId)
          .order('created_at');
      return (res as List).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        m['member_id'] = m['id'];
        return m;
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getCashierInvitations() async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan.');
    final rows = await _supabase.rpc(
      'list_cashier_invitations',
      params: {'p_business_id': businessId},
    ) as List;
    return rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<String> createCashierAccount({
    required String nama,
    required String username,
    required String password,
  }) async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan.');
    final cleanUsername = username.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,40}$').hasMatch(cleanUsername)) {
      throw Exception(
        'Username harus berisi 3–40 huruf, angka, titik, garis bawah atau tanda hubung.',
      );
    }
    if (password.length < 6) {
      throw Exception('Password kasir minimal 6 karakter.');
    }
    try {
      final result = await _supabase.rpc(
        'create_cashier_account',
        params: {
          'p_business_id': businessId,
          'p_username': cleanUsername,
          'p_password': password,
          'p_nama': nama.trim().isEmpty ? cleanUsername : nama.trim(),
        },
      ) as Map;
      final code = result['code'] as String?;
      if (code == null) {
        throw Exception('Kode undangan belum tersedia di server.');
      }
      return code;
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  Future<String?> manageCashierInvitation(
    String userId, {
    required bool cancel,
  }) async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan.');
    final result = await _supabase.rpc(
      'manage_cashier_invitation',
      params: {
        'p_business_id': businessId,
        'p_user_id': userId,
        'p_cancel': cancel,
      },
    ) as Map;
    return result['code'] as String?;
  }

  Future<void> removeMember(String userId) async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan');
    try {
      await _supabase.rpc(
        'remove_business_member',
        params: {'p_business_id': businessId, 'p_user_id': userId},
      );
      return;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('function') && msg.contains('does not exist')) {
        // basic fallback delete (owner protected by RLS/policy expectations)
        await _supabase
            .from('business_members')
            .delete()
            .eq('business_id', businessId)
            .eq('user_id', userId)
            .eq('role', 'cashier');
        return;
      }
      rethrow;
    }
  }
}
