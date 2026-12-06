import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/config/app_config.dart';
import 'package:kedaiqyu/models/app_models.dart';
import 'package:kedaiqyu/screens/account_deletion_screen.dart';
import 'package:kedaiqyu/screens/auth_screens.dart';
import 'package:kedaiqyu/screens/transaction_screens.dart';

void main() {
  Future<void> pumpCompact(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
          child: child!,
        ),
        home: screen,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  group('Compact Android 320x640 + 1.3x font scale layout checks', () {
    testWidgets('OnboardingScreen renders without overflow', (tester) async {
      await pumpCompact(tester, const OnboardingScreen());
      expect(find.text('Selanjutnya'), findsOneWidget);
    });

    testWidgets('LoginScreen renders without overflow', (tester) async {
      await pumpCompact(tester, const LoginScreen());
      expect(find.text('Masuk sebagai Owner'), findsOneWidget);
      expect(find.text('Masuk sebagai Kasir'), findsOneWidget);
    });

    testWidgets('AccountDeletionScreen renders without overflow', (
      tester,
    ) async {
      await pumpCompact(tester, const AccountDeletionScreen());
      expect(find.text('Hapus Akun'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Hapus akun permanen'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hapus akun permanen'), findsOneWidget);
    });

    testWidgets('ReceiptScreen & Nota dialog render without overflow', (
      tester,
    ) async {
      final tx = TransactionModel(
        id: 'tx-1',
        nomorTransaksi: 'TRX-0099',
        total: 1250000,
        dibayar: 1300000,
        kembalian: 50000,
        metodePembayaran: 'Tunai',
        status: 'berhasil',
        createdAt: DateTime.utc(2026, 12, 6, 10, 0),
        cashierName: 'Kasir Utama',
        items: [
          TransactionItem(
            productId: 'p1',
            namaProduk: 'Minyak Goreng Bimoli 2 Liter',
            jumlah: 5,
            harga: 38000,
            hargaModal: 34000,
            subtotal: 190000,
          ),
        ],
      );
      await pumpCompact(tester, ReceiptScreen(transaction: tx));
      await tester.tap(find.byTooltip('Cetak Nota'));
      await tester.pumpAndSettle();
      expect(find.text('Nota Penjualan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
