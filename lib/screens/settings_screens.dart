import '../config/app_config.dart';
import '../services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SettingsScreen extends StatefulWidget {
  final bool isOwner;
  const SettingsScreen({super.key, required this.isOwner});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _auth = AuthService();
  Map<String, dynamic>? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final d = await _auth.getCurrentBusinessData();
    if (!mounted) return;
    setState(() {
      _data = d;
      _loading = false;
    });
  }

  Future<void> _changePassword() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Password'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Password baru (min 6 karakter)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(90, 40)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    if (ctrl.text.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password minimal 6 karakter.')),
      );
      return;
    }
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: ctrl.text),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password berhasil diperbarui.'),
          backgroundColor: AppTheme.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal: $e'), backgroundColor: AppTheme.error),
      );
    }
  }

  Future<void> _logout() async {
    await _auth.signOut();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text('Profil & Pengaturan'),
        ),
        body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Informasi Akun',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _row('Nama', _data?['nama_user'] ?? '-'),
                        _row('Email', _data?['email'] ?? '-'),
                        _row(
                          'Peran',
                          (_data?['role'] == 'owner') ? 'Owner' : 'Cashier',
                        ),
                        _row('Usaha', _data?['nama_usaha'] ?? '-'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  tileColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: const Icon(
                    Icons.lock_outline,
                    color: AppTheme.primary,
                  ),
                  title: const Text('Ubah Password'),
                  onTap: _changePassword,
                ),
                const SizedBox(height: 8),
                if (widget.isOwner) ...[
                  ListTile(
                    tileColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const Icon(
                      Icons.people_alt_outlined,
                      color: AppTheme.primary,
                    ),
                    title: const Text('Kelola Akun Kasir'),
                    subtitle: const Text('Tambah atau hapus akses kasir'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CashierManagementScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    tileColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const Icon(
                      Icons.info_outline,
                      color: AppTheme.secondary,
                    ),
                    title: const Text('Informasi Usaha'),
                    subtitle: Text(_data?['nama_usaha'] ?? '-'),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Pengubahan nama usaha dapat ditambahkan melalui pengaturan lanjutan.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 8),
                ListTile(
                  tileColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: const Icon(Icons.logout, color: AppTheme.error),
                  title: const Text(
                    'Logout',
                    style: TextStyle(color: AppTheme.error),
                  ),
                  onTap: _logout,
                ),
              ],
            ),
      ),
    );
  }

  Widget _row(String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(l, style: const TextStyle(color: AppTheme.secondary)),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

// ═════════════════════════════════════════════════════════════════════════════

class CashierManagementScreen extends StatefulWidget {
  const CashierManagementScreen({super.key});

  @override
  State<CashierManagementScreen> createState() =>
      _CashierManagementScreenState();
}

class _CashierManagementScreenState extends State<CashierManagementScreen> {
  final _memberService = MemberService();
  bool _loading = true;
  List<Map<String, dynamic>> _members = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final members = await _memberService.getMembers();
    if (!mounted) return;
    setState(() {
      _members = members;
      _loading = false;
    });
  }

  Future<void> _createCashier() async {
    final namaCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buat Akun Kasir Baru'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Owner membuat akun kasir dengan username dan password. Kasir akan login menggunakan username ini.',
                style: TextStyle(fontSize: 13, color: AppTheme.secondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: namaCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama kasir',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(
                  labelText: 'Username kasir',
                  hintText: 'contoh: kasir1',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password kasir (bebas)',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buat Akun'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final msg = await _memberService.createCashierAccount(
        nama: namaCtrl.text,
        username: userCtrl.text,
        password: passCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppTheme.success),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
      // muat ulang untuk memastikan sesi/tampilan owner tetap konsisten
      await _load();
    }
  }

  Future<void> _remove(Map<String, dynamic> member) async {
    final role = (member['role'] ?? '').toString().toLowerCase();
    if (role == 'owner') return;
    final userId = (member['user_id'] ?? '').toString();
    final name = (member['nama'] ?? member['email'] ?? userId).toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Kasir'),
        content: Text('Hapus akses kasir untuk "$name" dari usaha ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _memberService.removeMember(userId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kasir berhasil dihapus dari usaha.'),
          backgroundColor: AppTheme.success,
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text('Kelola Akun Kasir'),
          actions: [
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createCashier,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Tambah Kasir'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.softBlue,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      'Owner dapat membuat akun kasir baru dengan username & password. '
                      'Kasir login melalui menu Login Kasir. '
                      'Tip: Agar tidak dibatasi pengiriman email oleh Supabase, nonaktifkan opsi "Confirm email" di Supabase Dashboard (Auth > Providers > Email) atau jalankan setup_cashier_function.sql.',
                      style: TextStyle(fontSize: 13, color: AppTheme.darkNavy),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Daftar Anggota Usaha',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.darkNavy,
                      ),
                    ),
                  ),
                  if (_members.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Belum ada anggota terdaftar. Buat akun kasir dari tombol Aksi.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                    ..._members.map((m) {
                      final role = (m['role'] ?? 'cashier')
                          .toString()
                          .toLowerCase();
                      final isOwner = role == 'owner';
                      final nama = (m['nama'] ?? '').toString().trim();
                      final email = (m['email'] ?? '').toString().trim();
                      final userId = (m['user_id'] ?? '-').toString();
                      final title = nama.isNotEmpty
                          ? nama
                          : (email.isNotEmpty ? email : 'Pengguna');
                      final subtitleParts = <String>[
                        if (email.isNotEmpty && email != title) email,
                        userId,
                      ];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isOwner
                                ? AppTheme.primary.withValues(alpha: 0.15)
                                : AppTheme.secondary.withValues(alpha: 0.15),
                            child: Icon(
                              isOwner
                                  ? Icons.admin_panel_settings
                                  : Icons.person,
                              color: isOwner
                                  ? AppTheme.primary
                                  : AppTheme.secondary,
                            ),
                          ),
                          title: Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${isOwner ? 'Owner' : 'Kasir'}\n${subtitleParts.join('\n')}',
                          ),
                          isThreeLine: true,
                          trailing: isOwner
                              ? const Chip(label: Text('Owner'))
                              : IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: AppTheme.error,
                                  ),
                                  tooltip: 'Hapus kasir',
                                  onPressed: () => _remove(m),
                                ),
                        ),
                      );
                    }),
                  const SizedBox(height: 80),
                ],
              ),
            ),
      ),
    );
  }
}

