import 'dart:math';

/// Keputusan apakah satu transaksi offline boleh dicoba sinkron sekarang.
class SyncRetryDecision {
  final String status;
  final int attempts;
  final DateTime? nextRetryAt;

  const SyncRetryDecision({
    required this.status,
    required this.attempts,
    required this.nextRetryAt,
  });
}

/// Kebijakan retry murni (tanpa I/O) untuk antrian transaksi offline.
///
/// - Transaksi yang gagal karena validasi/server dijadwalkan ulang dengan
///   exponential backoff (60s, 120s, 240s, 480s).
/// - Setelah [maxAttempts] percobaan, transaksi berstatus `sync_failed`
///   permanen dan hanya dicoba lagi saat pengguna meminta manual.
class SyncRetryPolicy {
  SyncRetryPolicy._();

  static const int maxAttempts = 5;
  static const int baseDelaySeconds = 60;
  static const int maxDelaySeconds = 3600;

  static bool shouldAttempt({
    required String status,
    required int attempts,
    DateTime? nextRetryAt,
    required bool includeFailed,
    DateTime? now,
  }) {
    if (includeFailed) return true;
    if (status == 'sync_failed' && attempts >= maxAttempts) return false;
    final current = (now ?? DateTime.now()).toUtc();
    if (nextRetryAt != null && nextRetryAt.isAfter(current)) return false;
    return true;
  }

  static SyncRetryDecision onFailure({
    required int attempts,
    DateTime? now,
  }) {
    final nextAttempts = attempts + 1;
    final permanent = nextAttempts >= maxAttempts;
    final current = (now ?? DateTime.now()).toUtc();
    final backoff = min(
      baseDelaySeconds * (1 << (nextAttempts - 1)),
      maxDelaySeconds,
    );
    return SyncRetryDecision(
      status: permanent ? 'sync_failed' : 'pending_sync',
      attempts: nextAttempts,
      nextRetryAt: permanent
          ? null
          : current.add(Duration(seconds: backoff)),
    );
  }
}
