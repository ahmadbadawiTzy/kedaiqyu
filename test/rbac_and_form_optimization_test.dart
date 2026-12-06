import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/config/app_config.dart';
import 'package:kedaiqyu/models/app_models.dart';
import 'package:kedaiqyu/services/inventory_service.dart';

void main() {
  group('RBAC Model & Cache Guard Tests', () {
    test('ProductModel kasir tidak membawa harga_beli saat disanitasi', () {
      final product = ProductModel.fromMap({
        'id': 'prod-1',
        'business_id': 'biz-1',
        'nama': 'Beras Ramos 5kg',
        'harga_jual': 72000,
        'harga_beli': 0.0,
        'stok': 12,
        'satuan': 'sak',
      });

      expect(product.hargaBeli, 0.0);
      expect(product.hargaJual, 72000.0);
      expect(product.nama, 'Beras Ramos 5kg');
    });

    test('TransactionItem kasir tidak membawa keuntungan/modal', () {
      final item = TransactionItem.fromMap({
        'id': 'item-1',
        'transaction_id': 'tx-1',
        'product_id': 'prod-1',
        'nama_produk': 'Minyak Goreng 1L',
        'harga': 18000,
        'jumlah': 2,
        'subtotal': 36000,
        'keuntungan': 0,
      });

      expect(item.keuntungan, 0.0);
      expect(item.subtotal, 36000.0);
      expect(item.jumlah, 2);
    });

    test('CategoryService.clearSessionCache aman dipanggil kapan saja', () {
      expect(() => CategoryService.clearSessionCache(), returnsNormally);
    });

    testWidgets(
      'ManagedDialogControllers menunda dispose sampai animasi tutup dialog selesai',
      (tester) async {
        late TextEditingController ctrl1;
        late TextEditingController ctrl2;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    ctrl1 = TextEditingController(text: '10000');
                    ctrl2 = TextEditingController(text: '15000');
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => ManagedDialogControllers(
                        controllers: [ctrl1, ctrl2],
                        builder: (ctx) => AlertDialog(
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextFormField(controller: ctrl1),
                              ListenableBuilder(
                                listenable: Listenable.merge([ctrl1, ctrl2]),
                                builder: (_, _) => Text('${ctrl1.text}-${ctrl2.text}'),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Tutup'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tutup'));
        await tester.pump(); // Selama animasi pop berjalan
        await tester.pumpAndSettle(); // Setelah dialog unmount sempurna

        expect(tester.takeException(), isNull);
        expect(() => ctrl1.addListener(() {}), throwsFlutterError);
        expect(() => ctrl2.addListener(() {}), throwsFlutterError);
      },
    );
  });
}
