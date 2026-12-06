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
    try {
      final profile = await _supabase
          .from('profiles')
          .select('id, nama, email')
          .eq('id', user.id)
          .maybeSingle();
      if (profile != null) return profile;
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

    // 1. Cek business_members
    try {
      final data = await _supabase
          .from('business_members')
          .select('business_id')
          .eq('user_id', user.id)
          .limit(1)
          .maybeSingle();
      if (data != null && data['business_id'] != null) {
        return data['business_id'].toString();
      }
    } catch (_) {}

    // 2. Cek businesses (pemilik_id)
    try {
      final b = await _supabase
          .from('businesses')
          .select('id')
          .eq('pemilik_id', user.id)
          .limit(1)
          .maybeSingle();
      if (b != null && b['id'] != null) {
        // Membership owner dibuat oleh trigger database (ensure_owner_membership),
        // bukan oleh klien. Klien tidak boleh menulis role sendiri.
        return b['id'].toString();
      }
    } catch (_) {}

    if (autoCreateIfOwner) {
      try {
        final created = await ensureBusinessForUser(user: user);
        if (created != null && created.isNotEmpty) {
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
    final bizId = businessId ?? await getCurrentBusinessId();
    if (bizId != null) {
      try {
        final data = await _supabase
            .from('business_members')
            .select('role')
            .eq('user_id', user.id)
            .eq('business_id', bizId)
            .maybeSingle();
        if (data != null && data['role'] != null) {
          final r = data['role'].toString().toLowerCase();
          if (r == 'owner') return 'owner';
          if (r == 'cashier' || r == 'kasir') return 'cashier';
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
    final profile = await getCurrentUserProfile();
    String? businessId = await getCurrentBusinessId();
    String namaUsaha = 'KedaiQyu';
    String role = 'cashier';

    if (businessId != null) {
      try {
        final biz = await _supabase
            .from('businesses')
            .select('nama_usaha')
            .eq('id', businessId)
            .maybeSingle();
        if (biz != null && biz['nama_usaha'] != null) {
          namaUsaha = biz['nama_usaha'].toString();
        }
      } catch (_) {}
      role = await getCurrentUserRole(businessId: businessId);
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

  Future<Map<String, dynamic>> checkCashierInvitation(
    String code, {
    required bool confirm,
  }) async {
    final result = await _supabase.rpc(
      'redeem_cashier_invitation',
      params: {'p_code': code, 'p_confirm': confirm},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> signOut() async {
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
