import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/services/offline_and_expense_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OfflineCacheService cache;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    cache = OfflineCacheService();
  });

  group('OfflineCacheService isolasi tenant', () {
    test('cache produk dipisahkan per business_id', () async {
      await cache.setActiveBusiness('biz-a');
      await cache.cacheProducts([
        {'id': 'p1', 'nama': 'Produk A'},
      ]);

      await cache.setActiveBusiness('biz-b');
      await cache.cacheProducts([
        {'id': 'p2', 'nama': 'Produk B'},
      ]);

      final b = await cache.getCachedProducts();
      expect(b.map((e) => e['id']).toList(), ['p2']);

      await cache.setActiveBusiness('biz-a');
      final a = await cache.getCachedProducts();
      expect(a.map((e) => e['id']).toList(), ['p1']);
    });

    test('cache kategori dipisahkan per business_id', () async {
      await cache.setActiveBusiness('biz-a');
      await cache.cacheCategories([
        {'id': 'c1', 'nama': 'Kategori A'},
      ]);

      await cache.setActiveBusiness('biz-b');
      await cache.cacheCategories([
        {'id': 'c2', 'nama': 'Kategori B'},
      ]);

      expect((await cache.getCachedCategories()).map((e) => e['id']).toList(), [
        'c2',
      ]);

      await cache.setActiveBusiness('biz-a');
      expect((await cache.getCachedCategories()).map((e) => e['id']).toList(), [
        'c1',
      ]);
    });

    test('antrian offline hanya menampilkan transaksi tenant aktif', () async {
      await cache.setActiveBusiness('biz-a');
      await cache.addPendingTransaction({
        'id': 'a1',
        'client_tx_id': 'a1',
        'business_id': 'biz-a',
        'total': 1000,
      });
      await cache.addPendingTransaction({
        'id': 'b1',
        'client_tx_id': 'b1',
        'business_id': 'biz-b',
        'total': 2000,
      });

      final a = await cache.getPendingTransactions();
      expect(a.map((e) => e['id']).toList(), ['a1']);
      expect(await cache.pendingCount(), 1);

      await cache.setActiveBusiness('biz-b');
      final b = await cache.getPendingTransactions();
      expect(b.map((e) => e['id']).toList(), ['b1']);
      expect(await cache.pendingCount(), 1);
    });

    test(
      'clearSessionCache menghapus produk/kategori tetapi menyimpan antrian',
      () async {
        await cache.setActiveBusiness('biz-a');
        await cache.cacheProducts([
          {'id': 'p1'},
        ]);
        await cache.cacheCategories([
          {'id': 'c1'},
        ]);
        await cache.addPendingTransaction({
          'id': 'a1',
          'client_tx_id': 'a1',
          'business_id': 'biz-a',
        });

        await cache.clearSessionCache();

        expect(await cache.getCachedProducts(), isEmpty);
        expect(await cache.getCachedCategories(), isEmpty);
        expect((await cache.getPendingTransactions()).length, 1);
      },
    );

    test('clearAll menghapus seluruh cache termasuk antrian', () async {
      await cache.setActiveBusiness('biz-a');
      await cache.cacheProducts([
        {'id': 'p1'},
      ]);
      await cache.addPendingTransaction({
        'id': 'a1',
        'client_tx_id': 'a1',
        'business_id': 'biz-a',
      });

      await cache.clearAll();

      expect(await cache.getCachedProducts(), isEmpty);
      expect(await cache.getPendingTransactions(), isEmpty);
      expect(await cache.pendingCount(), 0);
    });

    test('tanpa tenant aktif, antrian offline tidak ditampilkan', () async {
      SharedPreferences.setMockInitialValues({
        'offline_pending_tx':
            '[{"id":"a1","client_tx_id":"a1","business_id":"biz-a"}]',
      });
      final fresh = OfflineCacheService();

      expect(await fresh.getPendingTransactions(), isEmpty);
    });

    test('tanpa tenant aktif, cache global lama tidak pernah dibaca', () async {
      SharedPreferences.setMockInitialValues({
        'offline_products': '[{"id":"legacy"}]',
        'offline_categories': '[{"id":"legacy-cat"}]',
      });
      final fresh = OfflineCacheService();

      expect(await fresh.getCachedProducts(), isEmpty);
      expect(await fresh.getCachedCategories(), isEmpty);
    });

    test('cache tidak ditulis bila tenant aktif belum ditetapkan', () async {
      await cache.cacheProducts([
        {'id': 'p1'},
      ]);
      await cache.cacheCategories([
        {'id': 'c1'},
      ]);
      final prefs = await SharedPreferences.getInstance();

      expect(prefs.getString('offline_products'), isNull);
      expect(prefs.getString('offline_categories'), isNull);
    });
  });

  group('OfflineCacheService.generateUniqueOfflineId', () {
    test('menghasilkan ID unik walau dipanggil bersamaan', () async {
      final ids = await Future.wait(
        List.generate(
          50,
          (_) => cache.generateUniqueOfflineId(DateTime.utc(2026, 1, 1, 5)),
        ),
      );
      expect(ids.toSet().length, 50);
      for (final id in ids) {
        expect(id.startsWith('OFFLINE-'), isTrue);
      }
    });

    test('sequence bertambah pada pemanggilan berikutnya', () async {
      final first = await cache.generateUniqueOfflineId(
        DateTime.utc(2026, 1, 1, 5),
      );
      final second = await cache.generateUniqueOfflineId(
        DateTime.utc(2026, 1, 1, 5),
      );
      expect(first, isNot(second));
    });
  });
}
