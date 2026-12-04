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

  Future<bool> signUp({
    required String nama,
    required String email,
    required String password,
    required String namaUsaha,
  }) async {
    try {
      final response = await _supabase.auth.signUp(
        email: email.trim(),
        password: password,
        data: {
          'nama': nama.trim(),
          'business_name': namaUsaha.trim(),
          'role': 'owner',
        },
      );

      if (response.user == null) {
        throw Exception('Pendaftaran gagal.');
      }
      final identities = response.user!.identities;
      if (identities != null && identities.isEmpty) {
        throw Exception('Email sudah terdaftar. Silakan login.');
      }

      // Jika sesi langsung aktif, buat profil + usaha via RPC (aman dari duplikasi)
      if (response.session != null) {
        try {
          await _supabase.rpc(
            'create_business_for_current_user',
            params: {'p_nama_usaha': namaUsaha.trim(), 'p_nama': nama.trim()},
          );
        } catch (_) {
          // fallback minimal: pastikan profil/usaha ada tanpa bergantung RPC
          await _ensureOwnerBootstrapFallback(
            user: response.user!,
            nama: nama.trim(),
            email: email.trim(),
            namaUsaha: namaUsaha.trim(),
          );
        }
      }

      return response.session != null;
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('already') ||
          msg.contains('registered') ||
          msg.contains('exists')) {
        throw Exception('Email sudah terdaftar. Silakan login.');
      }
      if (msg.contains('password')) {
        throw Exception(
          'Password tidak memenuhi syarat keamanan. Gunakan minimal 6 karakter.',
        );
      }
      if (msg.contains('valid email')) {
        throw Exception('Format email tidak valid.');
      }
      throw Exception(e.message);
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
    // Setelah login, jika owner baru dan belum punya usaha (kasus verifikasi email), coba buat
    if (res.user != null) {
      try {
        final meta = res.user!.userMetadata ?? {};
        final role = (meta['role']?.toString() ?? '').toLowerCase();
        final bizName = meta['business_name']?.toString();
        final nama = meta['nama']?.toString();
        if (role == 'owner' && bizName != null && bizName.trim().isNotEmpty) {
          try {
            await _supabase.rpc(
              'create_business_for_current_user',
              params: {'p_nama_usaha': bizName.trim(), 'p_nama': nama},
            );
          } catch (_) {
            await _ensureOwnerBootstrapFallback(
              user: res.user!,
              nama:
                  (nama ??
                          meta['nama'] ??
                          res.user!.email?.split('@').first ??
                          'Pengguna')
                      .toString()
                      .trim(),
              email: res.user!.email ?? email.trim(),
              namaUsaha: bizName.trim(),
            );
          }
        } else {
          await ensureProfile();
        }
      } catch (_) {
        try {
          await ensureProfile();
        } catch (_) {}
      }
    }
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
    final rawRole = (meta['role']?.toString() ?? '').toLowerCase();
    final isCashier = rawRole == 'cashier' || rawRole == 'kasir';
    if (isCashier) return null;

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

      await _supabase.from('business_members').upsert({
        'business_id': newId,
        'user_id': u.id,
        'role': 'owner',
      });

      // profiles.business_id dikunci oleh trigger; membership di atas adalah
      // sumber kebenaran dan sudah cukup untuk getCurrentBusinessId().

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

  Future<void> _ensureOwnerBootstrapFallback({
    required User user,
    required String nama,
    required String email,
    required String namaUsaha,
  }) async {
    await ensureBusinessForUser(user: user, namaUsaha: namaUsaha, nama: nama);
  }

  Future<void> sendPasswordReset(String email) async {
    await _supabase.auth.resetPasswordForEmail(email.trim());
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

    // 3. Fallback profil lama
    try {
      final p = await _supabase
          .from('profiles')
          .select('business_id')
          .eq('id', user.id)
          .maybeSingle();
      if (p != null && p['business_id'] != null) {
        return p['business_id'].toString();
      }
    } catch (_) {}

    // 4. Jika belum ada usaha dan user adalah Owner, buatkan secara otomatis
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
          if (r == 'owner' || r == 'admin' || r == 'pemilik') return 'owner';
          if (r == 'cashier' || r == 'kasir') return 'cashier';
        }
      } catch (_) {}

      // cek apakah pemilik langsung di tabel businesses
      try {
        final b = await _supabase
            .from('businesses')
            .select('id')
            .eq('id', bizId)
            .eq('pemilik_id', user.id)
            .maybeSingle();
        if (b != null) return 'owner';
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

  Future<String> createCashierAccount({
    required String nama,
    required String username,
    required String password,
  }) async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan');
    
    // Normalisasi username: bebas karakter apa saja
    var uname = username.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (uname.isEmpty) uname = 'kasir';

    // Jangan pernah memalsukan password. Validasi apa adanya agar kasir tidak
    // terkunci dari akun yang sebenarnya dibuat dengan password berbeda.
    final effectivePassword = password.trim();
    if (effectivePassword.length < 6) {
      throw Exception('Password kasir minimal 6 karakter.');
    }
    final displayName = nama.trim().isEmpty ? username.trim() : nama.trim();

    // 1. Coba buat via RPC jika ada
    try {
      final resRpc = await _supabase.rpc(
        'create_cashier_account',
        params: {
          'p_business_id': businessId,
          'p_username': uname,
          'p_password': effectivePassword,
          'p_nama': displayName,
        },
      );
      if (resRpc != null) {
        return 'Akun kasir "$username" berhasil dibuat. '
            'Kasir dapat langsung login dengan username "$username" dan password tersebut.';
      }
    } catch (e) {
      // Hanya jatuh ke fallback bila RPC memang belum dipasang. Error izin
      // atau validasi dari server harus dilaporkan apa adanya, bukan ditelan.
      final msg = e.toString().toLowerCase();
      final rpcMissing = msg.contains('does not exist') ||
          msg.contains('could not find the function') ||
          msg.contains('schema cache');
      if (!rpcMissing) {
        throw Exception(
          'Gagal membuat akun kasir: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }

    // 2. Fallback: Menggunakan Supabase Auth Client
    final ownerSession = _supabase.auth.currentSession;
    final ownerUser = _supabase.auth.currentUser;
    final ownerRefresh = ownerSession?.refreshToken;
    final ownerAccess = ownerSession?.accessToken;
    if (ownerSession == null || ownerUser == null || ownerRefresh == null) {
      throw Exception('Sesi owner tidak ditemukan. Silakan login ulang.');
    }

    Future<void> restoreOwnerSession() async {
      try {
        final currentId = _supabase.auth.currentUser?.id;
        if (currentId == ownerUser.id) return;
      } catch (_) {}
      try {
        await _supabase.auth.setSession(ownerRefresh);
      } catch (_) {
        try {
          if (ownerAccess != null) {
            await _supabase.auth.setSession(ownerAccess);
          }
        } catch (_) {}
      }
      try {
        await _supabase.auth.refreshSession();
      } catch (_) {}
    }

    // Email internal deterministik: '<username>@cashier.kedaiqyu.app'.
    // Jangan membuat varian acak—login kasir hanya menurunkan email dari
    // username, sehingga akun bervarian tidak akan pernah bisa login.
    final candEmail = '$uname@cashier.kedaiqyu.app';

    AuthResponse res;
    try {
      res = await _supabase.auth.signUp(
        email: candEmail,
        password: effectivePassword,
        data: {
          'nama': displayName,
          'username': uname,
          'role': 'cashier',
          'business_id': businessId,
        },
      );
    } catch (e) {
      await restoreOwnerSession();
      rethrow;
    }

    await restoreOwnerSession();

    final newUser = res.user;
    final gotSession = res.session != null;
    final identitiesEmpty = newUser?.identities?.isEmpty ?? true;

    if (newUser == null || identitiesEmpty) {
      throw Exception(
        'Username "$uname" sudah digunakan. Gunakan username lain atau '
        'jalankan script "setup_cashier_function.sql" di Supabase.',
      );
    }

    // Tanpa sesi berarti email internal butuh konfirmasi. Akun tidak akan bisa
    // login dan upsert profil/keanggotaan akan diblokir RLS, jadi jangan klaim sukses.
    if (!gotSession) {
      throw Exception(
        'Akun kasir dibuat tetapi belum terkonfirmasi sehingga tidak bisa login. '
        'Aktifkan "Auto Confirm" di Supabase Auth atau jalankan script '
        '"setup_cashier_function.sql" agar kasir dapat langsung login.',
      );
    }

    // Kembali ke sesi owner sebelum menautkan membership. Policy INSERT
    // business_members hanya mengizinkan owner, jadi upsert harus dijalankan
    // sebagai owner—bukan sebagai kasir yang baru dibuat.
    await restoreOwnerSession();

    try {
      await _supabase.from('business_members').upsert({
        'business_id': businessId,
        'user_id': newUser.id,
        'role': 'cashier',
      });
    } on PostgrestException catch (e) {
      throw Exception(
        'Akun kasir dibuat tetapi gagal ditautkan ke toko: ${e.message}. '
        'Jalankan script "setup_cashier_function.sql" di Supabase.',
      );
    } catch (e) {
      throw Exception(
        'Akun kasir dibuat tetapi gagal ditautkan ke toko: '
        '${e.toString().replaceFirst('Exception: ', '')}.',
      );
    }

    // Profil hanya pelengkap tampilan; role/business_id tidak ditulis klien.
    try {
      await _supabase.from('profiles').upsert({
        'id': newUser.id,
        'nama': displayName,
        'email': candEmail,
      });
    } catch (_) {}

    return 'Akun kasir "$username" berhasil dibuat. '
        'Kasir dapat login dengan username "$username" dan password tersebut.';
  }

  Future<void> addCashierByEmail(String email) async {
    final businessId = await _getBusinessId();
    if (businessId == null) throw Exception('Usaha tidak ditemukan');
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) {
      throw Exception('Email kasir tidak valid');
    }
    // Try RPC first
    try {
      await _supabase.rpc(
        'add_cashier_to_business',
        params: {'p_business_id': businessId, 'p_email': trimmed},
      );
      return;
    } catch (e) {
      final msg = e.toString();
      // If RPC missing, try fallback via profiles lookup (may be blocked by RLS)
      if (msg.contains('function') && msg.contains('does not exist')) {
        await _fallbackAddCashier(businessId, trimmed);
        return;
      }
      rethrow;
    }
  }

  Future<void> _fallbackAddCashier(String businessId, String email) async {
    try {
      final profile = await _supabase
          .from('profiles')
          .select('id,nama,email')
          .ilike('email', email)
          .maybeSingle();
      if (profile == null) {
        throw Exception(
          'Akun dengan email tersebut belum ditemukan. Minta kasir mendaftar/login terlebih dahulu, atau terapkan SQL RPC add_cashier_to_business di Supabase.',
        );
      }
      final userId = profile['id'].toString();
      await _supabase.from('business_members').upsert({
        'business_id': businessId,
        'user_id': userId,
        'role': 'cashier',
      });
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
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

