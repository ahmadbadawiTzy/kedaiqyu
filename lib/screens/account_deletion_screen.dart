import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../services/offline_and_expense_service.dart';
import '../widgets/app_logo.dart';

class AccountDeletionScreen extends StatefulWidget {
  const AccountDeletionScreen({super.key});

  @override
  State<AccountDeletionScreen> createState() => _AccountDeletionScreenState();
}

class _AccountDeletionScreenState extends State<AccountDeletionScreen> {
  final _password = TextEditingController();
  bool _confirmed = false;
  bool _busy = false;
  String? _message;
  String? _requestId;

  Future<void> _submit({bool statusOnly = false}) async {
    final auth = Supabase.instance.client.auth;
    final userId = auth.currentUser?.id;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'delete-account',
        body: statusOnly
            ? {'action': 'status', 'request_id': _requestId}
            : {
                'action': 'delete',
                'confirm': _confirmed,
                'password': _password.text,
              },
      );
      if (!mounted) return;
      final data = response.data as Map;
      if (data['status'] == 'completed') {
        var cacheCleared = true;
        if (userId != null && auth.currentUser?.id == userId) {
          try {
            await OfflineCacheService().removeAccountData(userId);
          } catch (_) {
            cacheCleared = false;
          }
          try {
            await auth.signOut();
          } catch (_) {
            // GoTrue clears the local session before calling remote logout.
          }
        }
        if (!mounted) return;
        AppTheme.showSnackBar(context, 
          SnackBar(
            content: Text(
              cacheCleared ? 'Akun KedaiQyu sudah dihapus.' : 'Akun sudah dihapus. Cache perangkat belum dapat dibersihkan.',
            ),
          ),
        );
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        return;
      }
      setState(() {
        _requestId = data['request_id'] as String? ?? _requestId;
        _message = 'Penghapusan belum selesai. Cek status atau kirim ulang untuk melanjutkan.';
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(
        () => _message = switch (error.status) {
          401 => 'Password atau sesi tidak valid.',
          429 => 'Terlalu banyak percobaan. Coba lagi beberapa saat.',
          _ => 'Penghapusan belum dapat diproses. Coba lagi.',
        },
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Penghapusan belum dapat diproses. Coba lagi.',
        );
      }
    } finally {
      if (mounted) {
        _password.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Hapus Akun')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: AppLogo(size: 44),
            ),
            const SizedBox(height: 16),
            const Text(
              'Penghapusan bersifat permanen. Profil, akses toko, foto unggahan, '
              'dan data toko yang hanya kamu kelola akan dihapus. Catatan usaha '
              'bersama dapat dipertahankan tanpa tautan ke akunmu.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Password saat ini'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Saya mengerti dan ingin menghapus akun saya.'),
              value: _confirmed,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _confirmed = value == true),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || !_confirmed || _password.text.isEmpty
                  ? null
                  : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                minimumSize: const Size(double.infinity, 48),
              ),
              child: Text(_busy ? 'Memproses…' : 'Hapus akun permanen'),
            ),
            if (_requestId case final id?) ...[
              const SizedBox(height: 12),
              SelectableText('ID permintaan $id'),
              TextButton(
                onPressed: _busy ? null : () => _submit(statusOnly: true),
                child: const Text('Cek status'),
              ),
            ],
            if (_message case final message?) ...[
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: Text(message)),
            ],
          ],
        ),
      ),
    );
  }
}
