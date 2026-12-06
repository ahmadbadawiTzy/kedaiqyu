import '../config/app_config.dart';
import '../widgets/app_logo.dart';
import 'account_deletion_screen.dart';
import '../services/auth_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    final formKey = GlobalKey<FormState>();
    var currentPassword = '';
    var newPassword = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Password'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password saat ini',
                ),
                onChanged: (value) => currentPassword = value,
                validator: (value) => value == null || value.isEmpty
                    ? 'Password wajib diisi.'
                    : null,
              ),
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password baru'),
                onChanged: (value) => newPassword = value,
                validator: (value) => value == null || value.length < 6
                    ? 'Password minimal 6 karakter.'
                    : null,
              ),
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Konfirmasi password baru',
                ),
                validator: (value) => value != newPassword
                    ? 'Konfirmasi password tidak cocok.'
                    : null,
              ),
            ],
          ),
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await _auth.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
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
          title: const Row(
            children: [
              AppLogo(size: 28),
              SizedBox(width: 8),
              Text('Profil & Pengaturan'),
            ],
          ),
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
                    leading: const Icon(
                      Icons.person_remove_outlined,
                      color: AppTheme.error,
                    ),
                    title: const Text('Hapus Akun'),
                    subtitle: const Text('Akun dan data pribadi'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const AccountDeletionScreen(),
                      ),
                    ),
                  ),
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
  List<Map<String, dynamic>> _invitations = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _memberService.getMembers(),
        _memberService.getCashierInvitations(),
      ]);
      if (!mounted) return;
      setState(() {
        _members = results[0];
        _invitations = results[1];
      });
    } catch (_) {
      if (mounted) _showInvitationError('Daftar undangan belum bisa dimuat.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showInvitationError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
        backgroundColor: AppTheme.error,
      ),
    );
  }

  Future<void> _showInvitationCode(String username, String code) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Kode undangan $username'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(code, style: Theme.of(ctx).textTheme.headlineSmall),
            const SizedBox(height: 12),
            const Text(
              'Berlaku 24 jam dan bisa dipakai sekali setelah kasir login.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Salin kode'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx)
                  .showSnackBar(const SnackBar(content: Text('Kode disalin.')));
            },
          ),
        ],
      ),
    );
  }

  Future<void> _manageInvitation(
    Map<String, dynamic> invitation,
    String action,
  ) async {
    final cancel = action == 'cancel';
    final username = invitation['username'] as String;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          cancel
              ? 'Batalkan undangan $username?'
              : 'Buat kode baru untuk $username?',
        ),
        content: const Text('Kode sebelumnya tidak bisa digunakan lagi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(cancel ? 'Batalkan undangan' : 'Buat kode baru'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      final code = await _memberService.manageCashierInvitation(
        invitation['user_id'] as String,
        cancel: cancel,
      );
      if (!mounted) return;
      if (code != null) await _showInvitationCode(username, code);
    } catch (error) {
      if (mounted) _showInvitationError(error);
    }
    if (mounted) await _load();
  }

  Future<void> _createCashier() async {
    var nama = '';
    var username = '';
    var password = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buat Akun Kasir Baru'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Kasir perlu login lalu memasukkan kode undangan untuk bergabung.',
                style: TextStyle(fontSize: 13, color: AppTheme.secondary),
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (value) => nama = value,
                decoration: const InputDecoration(
                  labelText: 'Nama kasir',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (value) => username = value,
                decoration: const InputDecoration(
                  labelText: 'Username kasir',
                  hintText: 'contoh: kasir1',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (value) => password = value,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password kasir (minimal 6 karakter)',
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
    if (ok != true || !mounted) return;
    try {
      final code = await _memberService.createCashierAccount(
        nama: nama,
        username: username,
        password: password,
      );
      if (mounted) {
        await _showInvitationCode(username.trim().toLowerCase(), code);
      }
    } catch (error) {
      if (mounted) _showInvitationError(error);
    }
    if (mounted) await _load();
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
                        'Bagikan kode undangan ke kasir setelah membuat akunnya. '
                        'Akses toko aktif setelah kasir menggunakan kode.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.darkNavy,
                        ),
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
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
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
                    if (_invitations.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Undangan Kasir',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      ..._invitations.map((invitation) {
                        final status = invitation['status'];
                        final username = invitation['username'] as String;
                        final statusText = switch (status) {
                          'cancelled' => 'Dibatalkan',
                          'expired' => 'Kedaluwarsa',
                          _ => 'Menunggu kasir',
                        };
                        return Card(
                          child: ListTile(
                            title: Text(
                              (invitation['nama'] as String?) ?? username,
                            ),
                            subtitle: Text('$username · $statusText'),
                            trailing: PopupMenuButton<String>(
                              tooltip: 'Kelola undangan',
                              onSelected: (action) =>
                                  _manageInvitation(invitation, action),
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'rotate',
                                  child: Text('Buat kode baru'),
                                ),
                                if (status == 'pending')
                                  const PopupMenuItem(
                                    value: 'cancel',
                                    child: Text('Batalkan undangan'),
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 80),
                  ],
                ),
              ),
      ),
    );
  }
}
