import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/config/app_config.dart';
import 'package:kedaiqyu/models/app_models.dart';

void main() {
  group('WibTime (UTC+7)', () {
    test('toWib menggeser UTC ke wall-clock WIB', () {
      final utc = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final wib = WibTime.toWib(utc);
      expect(wib.year, 2026);
      expect(wib.month, 1);
      expect(wib.day, 1);
      expect(wib.hour, 7);
    });

    test('formatDate & formatTime menghasilkan format Indonesia', () {
      final utc = DateTime.utc(2026, 12, 2, 6, 29, 0); // 13:29 WIB
      expect(WibTime.formatDate(utc), '02 Desember 2026');
      expect(WibTime.formatShortDate(utc), '02 Des 2026');
      expect(WibTime.formatTime(utc), '13:29 WIB');
    });

    test('startOfDayUtc & endOfDayUtc membatasi satu hari WIB', () {
      // 01 Jan 2026 03:00 UTC == 01 Jan 2026 10:00 WIB
      final any = DateTime.utc(2026, 1, 1, 3, 0, 0);
      final start = WibTime.startOfDayUtc(any);
      final end = WibTime.endOfDayUtc(any);
      // Awal hari WIB = 31 Des 2025 17:00 UTC
      expect(start, DateTime.utc(2025, 12, 31, 17, 0, 0));
      expect(end.difference(start).inMilliseconds, 86399999);
    });

    test('parseUtc menerima string ISO dan fallback', () {
      expect(
        WibTime.parseUtc('2026-01-01T00:00:00Z'),
        DateTime.utc(2026, 1, 1),
      );
      final fallback = DateTime.utc(2020, 5, 5);
      expect(WibTime.parseUtc(null, fallback: fallback), fallback);
    });
  });

  group('TransactionModel.formattedInvoiceNo', () {
    TransactionModel build({
      String? nomor,
      String? clientTxId,
      String id = '',
    }) {
      return TransactionModel(
        id: id,
        nomorTransaksi: nomor,
        clientTxId: clientTxId,
        total: 1000,
        dibayar: 1000,
        kembalian: 0,
        metodePembayaran: 'Tunai',
        createdAt: DateTime.utc(2026, 1, 1),
      );
    }

    test('memprioritaskan nomor_transaksi dari server', () {
      expect(
        build(nomor: 'TRX-0007', clientTxId: 'x', id: 'abc').formattedInvoiceNo,
        'TRX-0007',
      );
    });

    test('memakai client_tx_id bila nomor server kosong', () {
      expect(
        build(clientTxId: 'OFFLINE-1', id: 'abc').formattedInvoiceNo,
        'OFFLINE-1',
      );
    });

    test('memakai id offline bila ada', () {
      expect(
        build(id: 'OFFLINE-20260101-0001').formattedInvoiceNo,
        'OFFLINE-20260101-0001',
      );
    });

    test('fallback membentuk TRX-<shortcode>', () {
      expect(build(id: 'abcdef12-3456').formattedInvoiceNo, 'TRX-ABCD');
    });
  });
}
