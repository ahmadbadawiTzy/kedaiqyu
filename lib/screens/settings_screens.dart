import '../config/app_config.dart';
import '../widgets/app_logo.dart';
import 'account_deletion_screen.dart';
import '../services/auth_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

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

  bool get _isOwner {
    final serverRole = _data?['role']?.toString().toLowerCase();
    if (serverRole != null && serverRole.isNotEmpty) {
      return widget.isOwner && serverRole == 'owner';
    }
    return widget.isOwner;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _auth.getCurrentBusinessData();
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  Future<void> _promptSingleFieldEdit({
    required String title,
    required String label,
    required String initialValue,
    required String emptyError,
    required String successMessage,
    required Future<void> Function(String value) onSave,
  }) async {
    final formKey = GlobalKey<FormState>();
    final ctrl = TextEditingController(text: initialValue);
    bool isSaving = false;
    String? submitError;

    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ManagedDialogControllers(
        controllers: [ctrl],
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: Text(title),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (submitError != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Text(
                        submitError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: ctrl,
                    enabled: !isSaving,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(labelText: label),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) return emptyError;
                      if (trimmed.length < 2) return '$label minimal 2 karakter.';
                      return null;
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setS(() {
                          isSaving = true;
                          submitError = null;
                        });
                        try {
                          await onSave(ctrl.text.trim());
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx, true);
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setS(() {
                            isSaving = false;
                            submitError = e.toString().replaceFirst(
                              'Exception: ',
                              '',
                            );
                          });
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Simpan'),
              ),
            ],
          ),
        ),
      ),
    );

    if (updated == true && mounted) {
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text(successMessage),
          backgroundColor: AppTheme.success,
        ),
      );
      await _load();
    }
  }

  Future<void> _editProfileName() {
    return _promptSingleFieldEdit(
      title: 'Ubah Nama Profil',
      label: 'Nama Lengkap',
      initialValue: (_data?['nama_user'] ?? '').toString(),
      emptyError: 'Nama wajib diisi.',
      successMessage: 'Profil akun berhasil diperbarui.',
      onSave: _auth.updateProfileName,
    );
  }

  Future<void> _editBusinessName() {
    if (!_isOwner) return Future.value();
    return _promptSingleFieldEdit(
      title: 'Ubah Nama Toko',
      label: 'Nama Toko',
      initialValue: (_data?['nama_usaha'] ?? '').toString(),
      emptyError: 'Nama toko wajib diisi.',
      successMessage: 'Nama toko berhasil diperbarui.',
      onSave: _auth.updateBusinessName,
    );
  }

  Future<void> _changePassword() async {
    final formKey = GlobalKey<FormState>();
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool isSaving = false;
    String? submitError;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ManagedDialogControllers(
        controllers: [currentCtrl, newCtrl, confirmCtrl],
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: const Text('Ubah Password'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (submitError != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Text(
                        submitError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: currentCtrl,
                    enabled: !isSaving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password saat ini',
                    ),
                    validator: (value) => value == null || value.isEmpty
                        ? 'Password wajib diisi.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: newCtrl,
                    enabled: !isSaving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password baru',
                    ),
                    validator: (value) => value == null || value.length < 6
                        ? 'Password minimal 6 karakter.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: confirmCtrl,
                    enabled: !isSaving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Konfirmasi password baru',
                    ),
                    validator: (value) => value != newCtrl.text
                        ? 'Konfirmasi password tidak cocok.'
                        : null,
                  ),
                ],
              ),
            ),
            scrollable: true,
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setS(() {
                          isSaving = true;
                          submitError = null;
                        });
                        try {
                          await _auth.changePassword(
                            currentPassword: currentCtrl.text,
                            newPassword: newCtrl.text,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx, true);
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setS(() {
                            isSaving = false;
                            submitError = e.toString().replaceFirst(
                              'Exception: ',
                              '',
                            );
                          });
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Simpan'),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed == true && mounted) {
      AppTheme.showSnackBar(
        context,
        const SnackBar(
          content: Text('Password berhasil diperbarui.'),
          backgroundColor: AppTheme.success,
        ),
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
    final isOwner = _isOwner;
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppLogo(size: 28),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Profil & Pengaturan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      height: 164,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 84,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Profil Akun',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _editProfileName,
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Ubah Nama'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _row('Nama', _data?['nama_user'] ?? '-'),
                            _row('Email', _data?['email'] ?? '-'),
                            _row(
                              'Peran',
                              isOwner ? 'Owner' : 'Kasir',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const Icon(
                          Icons.storefront_outlined,
                          color: AppTheme.primary,
                        ),
                        title: const Text(
                          'Informasi Toko',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          _data?['nama_usaha'] ?? '-',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: isOwner
                            ? const Icon(
                                Icons.edit_outlined,
                                size: 20,
                                color: AppTheme.primary,
                              )
                            : null,
                        onTap: isOwner ? _editBusinessName : null,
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
                    if (isOwner) ...[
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
                    ],
                    ListTile(
                      tileColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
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
      ),
    );
  }

  Widget _row(String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(l, style: const TextStyle(color: AppTheme.secondary)),
        const SizedBox(width: 12),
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
  final _authService = AuthService();
  bool _loading = true;
  String? _storeName;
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
      String? storeName = _storeName;
      try {
        final biz = await _authService.getCurrentBusinessData();
        final rawName = biz['nama_usaha']?.toString().trim();
        if (rawName != null && rawName.isNotEmpty) {
          storeName = rawName;
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _members = results[0];
        _invitations = results[1];
        _storeName = storeName;
      });
    } catch (_) {
      if (mounted) _showInvitationError('Daftar undangan belum bisa dimuat.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showInvitationError(Object error) {
    AppTheme.showSnackBar(context, 
      SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
        backgroundColor: AppTheme.error,
      ),
    );
  }

  Future<void> _showInvitationCode(String username, String code) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => CashierInvitationDialog(
        username: username,
        code: code,
        storeName: _storeName,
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
    final formKey = GlobalKey<FormState>();
    var nama = '';
    var username = '';
    var password = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buat Akun Kasir Baru'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Kasir perlu login lalu memasukkan kode undangan untuk bergabung.',
                  style: TextStyle(fontSize: 13, color: AppTheme.secondary),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  onChanged: (value) => nama = value,
                  decoration: const InputDecoration(
                    labelText: 'Nama kasir',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  onChanged: (value) => username = value,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Username kasir',
                    hintText: 'contoh: kasir.budi',
                    helperText:
                        '3–40 huruf/angka/titik/_/- tanpa spasi atau @',
                    helperMaxLines: 2,
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (value) {
                    final clean = (value ?? '').trim().toLowerCase();
                    if (!RegExp(r'^[a-z0-9._-]{3,40}$').hasMatch(clean)) {
                      return 'Gunakan 3–40 huruf/angka/titik/_/- tanpa spasi atau @.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  onChanged: (value) => password = value,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password kasir (minimal 6 karakter)',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (value) {
                    if ((value ?? '').length < 6) {
                      return 'Password kasir minimal 6 karakter.';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(ctx, true);
              }
            },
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
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              minimumSize: const Size(0, 44),
            ),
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
      AppTheme.showSnackBar(context, 
        const SnackBar(
          content: Text('Kasir berhasil dihapus dari usaha.'),
          backgroundColor: AppTheme.success,
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      AppTheme.showSnackBar(context, 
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
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    88 + MediaQuery.paddingOf(context).bottom,
                  ),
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              '${isOwner ? 'Owner' : 'Kasir'}\n${subtitleParts.join('\n')}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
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
                      const SizedBox(height: 8),
                      ..._invitations.map((invitation) {
                        final status = invitation['status'];
                        final username = invitation['username'] as String;
                        final statusText = switch (status) {
                          'cancelled' => 'Dibatalkan',
                          'expired' => 'Kedaluwarsa',
                          _ => 'Menunggu kasir',
                        };
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text(
                              (invitation['nama'] as String?) ?? username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '$username · $statusText',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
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
                  ],
                ),
              ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

String buildCashierInvitationMessage({
  required String username,
  required String code,
  String? storeName,
}) {
  final store = storeName?.trim();
  final storeLine = (store != null && store.isNotEmpty)
      ? 'Anda diundang sebagai kasir untuk toko "$store" di KedaiQyu.'
      : 'Anda diundang sebagai kasir di aplikasi KedaiQyu.';
  return '$storeLine\n\n'
      'Username: $username\n'
      'Kode Undangan: $code\n\n'
      'Silakan login ke aplikasi KedaiQyu sebagai Kasir lalu masukkan kode undangan di atas. '
      'Kode berlaku 24 jam (1x pakai).';
}

class CashierInvitationDialog extends StatelessWidget {
  final String username;
  final String code;
  final String? storeName;
  final Future<ShareResult> Function(String text)? onShare;

  const CashierInvitationDialog({
    super.key,
    required this.username,
    required this.code,
    this.storeName,
    this.onShare,
  });

  Future<void> _copyCode(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    AppTheme.showSnackBar(context, 
      const SnackBar(
        content: Text('Kode undangan disalin.'),
        backgroundColor: AppTheme.success,
      ),
    );
  }

  Future<void> _shareInvitation(BuildContext context) async {
    final message = buildCashierInvitationMessage(
      username: username,
      code: code,
      storeName: storeName,
    );
    try {
      final result = onShare != null
          ? await onShare!(message)
          : await SharePlus.instance.share(
              ShareParams(text: message, subject: 'Undangan Kasir KedaiQyu'),
            );
      if (result.status == ShareResultStatus.unavailable) {
        if (!context.mounted) return;
        await _fallbackCopyMessage(context, message);
      }
    } catch (_) {
      if (!context.mounted) return;
      await _fallbackCopyMessage(context, message);
    }
  }

  Future<void> _fallbackCopyMessage(
    BuildContext context,
    String message,
  ) async {
    await Clipboard.setData(ClipboardData(text: message));
    if (!context.mounted) return;
    AppTheme.showSnackBar(context, 
      const SnackBar(
        content: Text('Share tidak tersedia. Pesan undangan disalin.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(
        'Kode undangan $username',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(code, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text(
            'Berlaku 24 jam dan bisa dipakai sekali setelah kasir login.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Salin Kode'),
          onPressed: () => _copyCode(context),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.share_outlined, size: 18),
          label: const Text('Bagikan Undangan'),
          onPressed: () => _shareInvitation(context),
        ),
      ],
    );
  }
}
