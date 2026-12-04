import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/data/default_sembako_products.dart';
import 'package:kedaiqyu/services/inventory_service.dart';

void main() {
  group('Default 100 Sembako Products Catalog', () {
    test('contains exactly 100 unique realistic sembako products', () {
      expect(kDefaultSembakoProducts.length, 100);

      final seenNames = <String>{};
      for (final item in kDefaultSembakoProducts) {
        final normalized = item.nama.trim().toLowerCase();
        expect(normalized.isNotEmpty, isTrue);
        expect(
          seenNames.add(normalized),
          isTrue,
          reason: 'Duplicate product name found: ${item.nama}',
        );
        expect(
          CategoryService.defaultSembakoCategories,
          contains(item.kategori),
          reason: 'Invalid category ${item.kategori} for ${item.nama}',
        );
        expect(item.hargaBeli, greaterThan(0));
        expect(
          item.hargaJual,
          greaterThan(item.hargaBeli),
          reason: '${item.nama} hargaJual must exceed hargaBeli',
        );
        expect(item.stok, greaterThan(0));
        expect(item.satuan.trim().isNotEmpty, isTrue);
      }
    });

    test('filterMissingDefaultProducts prevents duplicate insertion', () {
      final firstPass = ProductService.filterMissingDefaultProducts(const []);
      expect(firstPass.length, 100);

      // Simulasi semua nama sudah ada (dengan variasi spasi dan huruf besar/kecil)
      final existing = firstPass.map((p) => '  ${p.nama.toUpperCase()}  ');
      final secondPass = ProductService.filterMissingDefaultProducts(existing);
      expect(secondPass, isEmpty);

      // Simulasi baru ada 2 produk yang sudah masuk sebelumnya
      final partial = ProductService.filterMissingDefaultProducts([
        'minyakita pouch 1 liter',
        'INDOMIE GORENG ORIGINAL',
      ]);
      expect(partial.length, 98);
      expect(
        partial.any((p) => p.nama == 'Minyakita Pouch 1 Liter'),
        isFalse,
      );
      expect(
        partial.any((p) => p.nama == 'Indomie Goreng Original'),
        isFalse,
      );
    });
  });
}
