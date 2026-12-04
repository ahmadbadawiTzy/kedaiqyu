import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/services/sync_retry_policy.dart';
import 'package:kedaiqyu/services/transaction_service.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1, 12, 0, 0);

  group('SyncRetryPolicy.shouldAttempt', () {
    test('pending_sync tanpa jadwal retry boleh dicoba', () {
      expect(
        SyncRetryPolicy.shouldAttempt(
          status: 'pending_sync',
          attempts: 0,
          includeFailed: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('menunggu backoff tidak boleh dicoba sebelum waktunya', () {
      expect(
        SyncRetryPolicy.shouldAttempt(
          status: 'pending_sync',
          attempts: 1,
          nextRetryAt: now.add(const Duration(minutes: 1)),
          includeFailed: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('retry yang sudah jatuh tempo boleh dicoba', () {
      expect(
        SyncRetryPolicy.shouldAttempt(
          status: 'pending_sync',
          attempts: 1,
          nextRetryAt: now.subtract(const Duration(seconds: 1)),
          includeFailed: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('sync_failed permanen tidak dicoba otomatis', () {
      expect(
        SyncRetryPolicy.shouldAttempt(
          status: 'sync_failed',
          attempts: SyncRetryPolicy.maxAttempts,
          includeFailed: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('retry manual mengabaikan status permanen', () {
      expect(
        SyncRetryPolicy.shouldAttempt(
          status: 'sync_failed',
          attempts: SyncRetryPolicy.maxAttempts,
          includeFailed: true,
          now: now,
        ),
        isTrue,
      );
    });
  });

  group('SyncRetryPolicy.onFailure', () {
    test('percobaan pertama dijadwalkan 60 detik lagi', () {
      final d = SyncRetryPolicy.onFailure(attempts: 0, now: now);
      expect(d.status, 'pending_sync');
      expect(d.attempts, 1);
      expect(d.nextRetryAt, now.add(const Duration(seconds: 60)));
    });

    test('backoff bertambah eksponensial', () {
      final d = SyncRetryPolicy.onFailure(attempts: 3, now: now);
      expect(d.attempts, 4);
      expect(d.nextRetryAt, now.add(const Duration(seconds: 480)));
    });

    test('percobaan kelima menjadi gagal permanen tanpa jadwal', () {
      final d = SyncRetryPolicy.onFailure(attempts: 4, now: now);
      expect(d.status, 'sync_failed');
      expect(d.attempts, SyncRetryPolicy.maxAttempts);
      expect(d.nextRetryAt, isNull);
    });
  });

  group('TransactionService.isNetworkError', () {
    test('mengenali error jaringan umum', () {
      expect(
        TransactionService.isNetworkError(
          Exception('SocketException: Failed host lookup'),
        ),
        isTrue,
      );
      expect(
        TransactionService.isNetworkError(Exception('Connection timed out')),
        isTrue,
      );
    });

    test('tidak menganggap error bisnis sebagai error jaringan', () {
      expect(
        TransactionService.isNetworkError(Exception('Stok tidak cukup')),
        isFalse,
      );
      expect(
        TransactionService.isNetworkError(Exception('Pembayaran kurang')),
        isFalse,
      );
    });
  });
}
