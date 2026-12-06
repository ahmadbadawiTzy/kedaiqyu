import '../config/app_config.dart';
import '../models/app_models.dart';
import '../screens/report_screens.dart';
import '../services/inventory_service.dart';
import '../services/transaction_service.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

class CashierScreen extends StatefulWidget {
  final bool isOwner;
  const CashierScreen({super.key, this.isOwner = false});

  @override
  State<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends State<CashierScreen> {
  final ProductService _productService = ProductService();
  final TextEditingController _searchCtrl = TextEditingController();
  final currencyFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  List<ProductModel> _products = [];
  String? _selectedCategoryId;
  final Map<String, int> _cart = {};
  bool _isLoading = true;
  String? _loadError;
  int _currentPage = 0;
  static const int _pageSize = 12;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _base64Cache.clear();
    super.dispose();
  }

  /// Menunda query ke database sampai pengguna berhenti mengetik (300 ms)
  /// agar tidak membanjiri Supabase dengan satu request per karakter.
  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _fetch();
    });
  }

  Future<void> _fetch() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final prods = await _productService.getProducts(
        search: _searchCtrl.text,
        categoryId: _selectedCategoryId,
      );
      if (!mounted) return;
      setState(() {
        _products = prods;
        _isLoading = false;
        _currentPage = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  ProductModel? _find(String id) {
    try {
      return _products.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  void _addToCart(ProductModel p) {
    if (p.stok <= 0) {
      AppTheme.showSnackBar(
        context,
        const SnackBar(
          content: Text('Stok produk habis!'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final cur = _cart[p.id] ?? 0;
    if (cur >= p.stok) {
      AppTheme.showSnackBar(
        context,
        SnackBar(
          content: Text('Maksimal stok tersedia ${p.stok}'),
          backgroundColor: AppTheme.warning,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() => _cart[p.id] = cur + 1);
  }

  void _removeFromCart(String id) {
    final cur = _cart[id] ?? 0;
    setState(() {
      if (cur <= 1) {
        _cart.remove(id);
      } else {
        _cart[id] = cur - 1;
      }
    });
  }

  void _clearCart() => setState(() => _cart.clear());

  double get _total => _cart.entries.fold(
    0.0,
    (s, e) => s + ((_find(e.key)?.hargaJual ?? 0) * e.value),
  );
  int get _itemCount => _cart.values.fold(0, (s, v) => s + v);

  void _checkout() {
    if (_cart.isEmpty) return;
    final items = <TransactionItem>[];
    for (final e in _cart.entries) {
      final p = _find(e.key);
      if (p == null) continue;
      items.add(
        TransactionItem(
          productId: p.id,
          namaProduk: p.nama,
          harga: p.hargaJual,
          hargaModal: p.hargaBeli,
          keuntungan: (p.hargaJual - p.hargaBeli) * e.value,
          jumlah: e.value,
          subtotal: p.hargaJual * e.value,
        ),
      );
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentScreen(items: items, total: _total),
      ),
    ).then((val) {
      if (val == true) {
        _clearCart();
        _fetch();
      }
    });
  }

  void _showCartSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final entries = _cart.entries.toList();
          return Container(
            height: MediaQuery.of(context).size.height * 0.72,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Flexible(
                              child: Text(
                                'Keranjang Belanja',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3E8FF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_itemCount item',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF7C3AED),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_cart.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            _clearCart();
                            Navigator.pop(ctx);
                          },
                          child: const Text(
                            'Kosongkan',
                            style: TextStyle(color: Color(0xFFEF4444)),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                Expanded(
                  child: entries.isEmpty
                      ? const Center(
                          child: Text(
                            'Keranjang kosong',
                            style: TextStyle(color: Color(0xFF64748B)),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(20),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, i) {
                            final e = entries[i];
                            final p = _find(e.key);
                            if (p == null) return const SizedBox.shrink();
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFF1F5F9),
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildItemThumb(
                                    p.nama,
                                    42,
                                    gambarUrl: p.gambarUrl,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.nama,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: Color(0xFF1E293B),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          currencyFormat.format(p.hargaJual),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF2563EB),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 34,
                                            minHeight: 34,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(
                                            Icons.remove,
                                            size: 16,
                                          ),
                                          onPressed: () {
                                            _removeFromCart(p.id);
                                            setS(() {});
                                            setState(() {});
                                          },
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: Text(
                                            '${e.value}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 34,
                                            minHeight: 34,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(Icons.add, size: 16),
                                          onPressed: () {
                                            _addToCart(p);
                                            setS(() {});
                                            setState(() {});
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Total Pembayaran',
                              style: TextStyle(
                                fontSize: 14,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                currencyFormat.format(_total),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C3AED),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(25),
                            ),
                          ),
                          onPressed: _cart.isEmpty
                              ? null
                              : () {
                                  Navigator.pop(ctx);
                                  _checkout();
                                },
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  'Lanjut ke Pembayaran',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.arrow_forward_rounded, size: 18),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  final Map<String, Uint8List> _base64Cache = {};

  Uint8List? _decodeBase64Cached(String source) {
    final cached = _base64Cache[source];
    if (cached != null) return cached;
    try {
      final bytes = base64Decode(source.split(',').last);
      if (_base64Cache.length >= 50) {
        _base64Cache.remove(_base64Cache.keys.first);
      }
      _base64Cache[source] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildItemThumb(
    String name,
    double size, {
    String? gambarUrl,
    bool fill = false,
  }) {
    Widget imageWidget;
    final decodePx = (fill ? 320 : (size * 2.5)).round().clamp(64, 320);

    if (gambarUrl != null && gambarUrl.isNotEmpty) {
      if (gambarUrl.startsWith('data:image')) {
        final bytes = _decodeBase64Cached(gambarUrl);
        if (bytes != null) {
          imageWidget = Image.memory(
            bytes,
            cacheWidth: decodePx,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                _buildFallbackEmoji(name, size, fill: fill),
          );
          return fill
              ? imageWidget
              : ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: imageWidget,
                  ),
                );
        }
      } else if (gambarUrl.startsWith('http')) {
        imageWidget = Image.network(
          gambarUrl,
          cacheWidth: decodePx,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              _buildFallbackEmoji(name, size, fill: fill),
        );
        return fill
            ? imageWidget
            : ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(width: size, height: size, child: imageWidget),
              );
      }
    }
    return _buildFallbackEmoji(name, size, fill: fill);
  }

  Widget _buildFallbackEmoji(String name, double size, {bool fill = false}) {
    final lower = name.toLowerCase();
    String emoji = '📦';
    Color bg = const Color(0xFFF1F5F9);

    if (lower.contains('beras')) {
      emoji = '🌾';
      bg = const Color(0xFFFEF3C7);
    } else if (lower.contains('minyak')) {
      emoji = '🍾';
      bg = const Color(0xFFFEF9C3);
    } else if (lower.contains('gula') || lower.contains('garam')) {
      emoji = '🧂';
      bg = const Color(0xFFF3E8FF);
    } else if (lower.contains('teh') ||
        lower.contains('kopi') ||
        lower.contains('susu') ||
        lower.contains('air') ||
        lower.contains('minum')) {
      emoji = '🍵';
      bg = const Color(0xFFECFDF5);
    } else if (lower.contains('mie') || lower.contains('indomie')) {
      emoji = '🍜';
      bg = const Color(0xFFFFEDD5);
    } else if (lower.contains('telur')) {
      emoji = '🥚';
      bg = const Color(0xFFFFFBEB);
    }

    final effectiveSize = fill ? 48.0 : size;
    return Container(
      width: fill ? double.infinity : size,
      height: fill ? double.infinity : size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: fill ? null : BorderRadius.circular(16),
      ),
      child: Center(
        child: Text(emoji, style: TextStyle(fontSize: effectiveSize * 0.55)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalPages = (_products.isEmpty
        ? 1
        : (_products.length / _pageSize).ceil());
    final safePage = _currentPage.clamp(0, totalPages - 1);
    final pagedProducts = _products
        .skip(safePage * _pageSize)
        .take(_pageSize)
        .toList();
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            color: const Color(0xFF1E293B),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'Transaksi (POS)',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportScreen()),
              ),
              icon: const Icon(Icons.bar_chart_rounded, size: 22),
              color: const Color(0xFF1E293B),
              tooltip: 'Laporan Penjualan',
            ),
            IconButton(
              onPressed: _fetch,
              icon: const Icon(Icons.refresh_rounded, size: 22),
              color: const Color(0xFF1E293B),
              tooltip: 'Refresh',
            ),
          ],
        ),

        // Floating Bottom Checkout Drawer
        bottomNavigationBar: _cart.isNotEmpty
            ? Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E293B).withValues(alpha: 0.08),
                      blurRadius: 20,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Cart Info Bar (Icon, Item Count, Total)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.shopping_cart_rounded,
                                  color: Color(0xFFD97706),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '$_itemCount Item',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              currencyFormat.format(_total),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Purple Button: Lihat Keranjang ->
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(25),
                          ),
                        ),
                        onPressed: _showCartSheet,
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'Lihat Keranjang',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward_rounded, size: 18),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : null,

        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                // Search Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 46),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      textAlignVertical: TextAlignVertical.center,
                      decoration: InputDecoration(
                        hintText: 'Cari produk...',
                        hintStyle: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 14,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: Color(0xFF94A3B8),
                          size: 22,
                        ),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _fetch();
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                      ),
                      onChanged: _onSearchChanged,
                    ),
                  ),
                ),

                // 2-Column Product Grid
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF2563EB),
                          ),
                        )
                      : _loadError != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: AppTheme.error,
                                  size: 40,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _loadError!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: _fetch,
                                  child: const Text('Coba Lagi'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _products.isEmpty
                      ? const Center(
                          child: Text(
                            'Produk tidak ditemukan.',
                            style: TextStyle(color: Color(0xFF64748B)),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          itemCount: pagedProducts.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 0.86,
                              ),
                          itemBuilder: (_, i) {
                            final p = pagedProducts[i];
                            final qty = _cart[p.id] ?? 0;
                            final out = p.stok <= 0;

                            return InkWell(
                              onTap: out ? null : () => _addToCart(p),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: qty > 0
                                        ? const Color(0xFF7C3AED)
                                        : const Color(0xFFE2E8F0),
                                    width: qty > 0 ? 2.0 : 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF64748B)
                                          .withValues(alpha: 0.06),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Stack(
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // Image fills remaining top area
                                        Expanded(
                                          child: _buildItemThumb(
                                            p.nama,
                                            0,
                                            gambarUrl: p.gambarUrl,
                                            fill: true,
                                          ),
                                        ),
                                        // Text info sizes naturally to avoid vertical overflow
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                          color: Colors.white,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                p.nama,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF1E293B),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                currencyFormat.format(
                                                  p.hargaJual,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF7C3AED),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    // Cart quantity badge
                                    if (qty > 0)
                                      Positioned(
                                        top: 6,
                                        right: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF7C3AED),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Text(
                                            '$qty',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (out)
                                      Positioned.fill(
                                        child: Container(
                                          color: Colors.white.withValues(
                                            alpha: 0.80,
                                          ),
                                          child: const Center(
                                            child: Text(
                                              'Habis',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFFEF4444),
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),

                // Pagination Controls Bar (Item 9)
                if (_products.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      bottom: _cart.isEmpty,
                      child: Row(
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            icon: const Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Sebelumnya',
                              style: TextStyle(fontSize: 12),
                            ),
                            onPressed: safePage > 0
                                ? () => setState(
                                    () => _currentPage = safePage - 1,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Hal ${safePage + 1} / $totalPages (${_products.length} item)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            label: const Text(
                              'Berikutnya',
                              style: TextStyle(fontSize: 12),
                            ),
                            icon: const Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                            ),
                            onPressed: safePage < totalPages - 1
                                ? () => setState(
                                    () => _currentPage = safePage + 1,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class PaymentScreen extends StatefulWidget {
  final List<TransactionItem> items;
  final double total;

  const PaymentScreen({super.key, required this.items, required this.total});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  final TransactionService _txService = TransactionService();
  final TextEditingController _bayarCtrl = TextEditingController();
  final currencyFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  String _selectedMethod = 'Tunai';
  bool _isLoading = false;
  bool _qrisConfirmed = false;
  Uint8List? _qrisProofBytes;
  final List<String> _methods = ['Tunai', 'QRIS'];

  @override
  void initState() {
    super.initState();
    _bayarCtrl.text = widget.total.toStringAsFixed(0);
  }

  @override
  void dispose() {
    _bayarCtrl.dispose();
    super.dispose();
  }

  double get _bayarAmount => double.tryParse(_bayarCtrl.text) ?? 0.0;
  double get _kembalian => _selectedMethod == 'Tunai'
      ? ((_bayarAmount - widget.total) > 0 ? _bayarAmount - widget.total : 0.0)
      : 0.0;
  bool get _isValid => _selectedMethod == 'Tunai'
      ? _bayarAmount >= widget.total
      : (_qrisConfirmed || _qrisProofBytes != null);

  Future<void> _pickProof(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _qrisProofBytes = bytes;
        _qrisConfirmed = true;
      });
    } catch (e) {
      if (!mounted) return;
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text('Gagal mengambil bukti foto: $e'),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  Future<void> _processPayment() async {
    if (_isLoading) return;
    if (!_isValid) {
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text(
            _selectedMethod == 'Tunai'
                ? 'Nominal uang diterima kurang.'
                : 'Konfirmasi pembayaran QRIS terlebih dahulu.',
          ),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }
    setState(() => _isLoading = true);
    try {
      final tx = await _txService.createTransaction(
        items: widget.items,
        total: widget.total,
        bayar: _selectedMethod == 'Tunai' ? _bayarAmount : widget.total,
        kembalian: _kembalian,
        metodePembayaran: _selectedMethod,
      );
      if (!mounted) return;
      if (tx.status == 'pending_sync') {
        AppTheme.showSnackBar(context, 
          const SnackBar(
            content: Text(
              'Mode Offline: Transaksi tersimpan secara lokal dan akan otomatis di-sync saat ada internet.',
            ),
            backgroundColor: Color(0xFFF97316),
            duration: Duration(seconds: 4),
          ),
        );
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ReceiptScreen(transaction: tx)),
      );
    } catch (e) {
      if (!mounted) return;
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text(
            'Transaksi gagal: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
          backgroundColor: AppTheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
          title: const Text(
            'Pembayaran',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: AppTheme.darkNavy,
            ),
          ),
        ),
        bottomNavigationBar: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
            ),
          ),
          child: SafeArea(
            top: false,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _processPayment,
              child: _isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.5,
                      ),
                    )
                  : const Text(
                      'Konfirmasi & Simpan Transaksi',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Total Yang Harus Dibayar',
                          style: TextStyle(color: AppTheme.secondary),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            currencyFormat.format(widget.total),
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${widget.items.length} item',
                          style: const TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Metode Pembayaran',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.darkNavy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (var i = 0; i < _methods.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: SizedBox(
                              width: double.infinity,
                              child: Text(
                                _methods[i],
                                textAlign: TextAlign.center,
                              ),
                            ),
                            selected: _selectedMethod == _methods[i],
                            selectedColor: AppTheme.primary,
                            labelStyle: TextStyle(
                              color: _selectedMethod == _methods[i]
                                  ? Colors.white
                                  : AppTheme.darkNavy,
                              fontWeight: FontWeight.bold,
                            ),
                            onSelected: (v) {
                              if (v) {
                                setState(() => _selectedMethod = _methods[i]);
                              }
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_selectedMethod == 'Tunai') ...[
                    const Text(
                      'Uang Diterima',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.darkNavy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _bayarCtrl,
                      builder: (context, value, _) {
                        return TextField(
                          controller: _bayarCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            prefixText: 'Rp ',
                            hintText: '0',
                            errorText: value.text.isEmpty
                                ? 'Nominal pembayaran wajib diisi dengan angka'
                                : null,
                            helperText:
                                'Hanya bisa memasukkan angka nominal uang',
                            helperStyle: const TextStyle(
                              color: AppTheme.secondary,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final amt in [
                          widget.total.toInt(),
                          10000,
                          20000,
                          50000,
                          100000,
                        ])
                          ActionChip(
                            label: Text(
                              amt == widget.total.toInt()
                                  ? 'Uang Pas'
                                  : currencyFormat.format(amt),
                            ),
                            onPressed: () {
                              _bayarCtrl.text = amt.toString();
                              _bayarCtrl.selection = TextSelection.collapsed(
                                offset: _bayarCtrl.text.length,
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _bayarCtrl,
                      builder: (context, _, _) {
                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: _bayarAmount >= widget.total
                                ? AppTheme.softBlue
                                : AppTheme.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Kembalian',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _bayarAmount < widget.total
                                      ? 'Kurang ${currencyFormat.format(widget.total - _bayarAmount)}'
                                      : currencyFormat.format(_kembalian),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: _bayarAmount < widget.total
                                        ? AppTheme.error
                                        : AppTheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ] else ...[
                    // QRIS Display & Payment Proof Photo Upload (Item 11)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.grey.shade200),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header QRIS: konfirmasi manual, bukan QR statis palsu.
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: const BoxDecoration(
                              color: Color(0xFFDC2626),
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(19),
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'QRIS',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18,
                                    letterSpacing: 2,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'KONFIRMASI MANUAL',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.qr_code_scanner_rounded,
                                  size: 56,
                                  color: Color(0xFFDC2626),
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Pembayaran QRIS',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: AppTheme.darkNavy,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Tampilkan QRIS milik toko Anda dari aplikasi bank/e-wallet merchant. '
                                  'Aplikasi tidak menampilkan QR statis; konfirmasi manual setelah dana diterima.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppTheme.secondary,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    currencyFormat.format(widget.total),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                ),
                                const Divider(height: 28),

                                // Section: Bukti Pembayaran Foto
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Bukti Pembayaran / Foto Struk Transfer:',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.darkNavy,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),

                                if (_qrisProofBytes != null) ...[
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFECFDF5),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: const Color(0xFFA7F3D0),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: Image.memory(
                                            _qrisProofBytes!,
                                            width: 60,
                                            height: 60,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    color: Color(0xFF059669),
                                                    size: 16,
                                                  ),
                                                  SizedBox(width: 4),
                                                  Expanded(
                                                    child: Text(
                                                      'Foto Bukti Berhasil Dilampirkan',
                                                      style: TextStyle(
                                                        color: Color(
                                                          0xFF065F46,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              SizedBox(height: 2),
                                              Text(
                                                'Siap menyelesaikan transaksi',
                                                style: TextStyle(
                                                  color: Color(0xFF047857),
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Hapus / Ganti Foto',
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.red,
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              _qrisProofBytes = null;
                                              _qrisConfirmed = false;
                                            });
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ] else ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _pickProof(ImageSource.camera),
                                          icon: const Icon(
                                            Icons.camera_alt_outlined,
                                            size: 18,
                                          ),
                                          label: const Text(
                                            'Foto Kamera',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 13),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _pickProof(ImageSource.gallery),
                                          icon: const Icon(
                                            Icons.photo_library_outlined,
                                            size: 18,
                                          ),
                                          label: const Text(
                                            'Dari Galeri',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 13),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                ],

                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value:
                                      _qrisConfirmed || _qrisProofBytes != null,
                                  onChanged: (v) => setState(
                                    () => _qrisConfirmed = v ?? false,
                                  ),
                                  title: const Text(
                                    'Pembayaran QRIS telah diverifikasi & diterima',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Rincian Pesanan',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.darkNavy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: widget.items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final it = widget.items[i];
                        return ListTile(
                          title: Text(
                            it.namaProduk,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${currencyFormat.format(it.harga)} x ${it.jumlah}',
                          ),
                          trailing: Text(
                            currencyFormat.format(it.subtotal),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class ReceiptScreen extends StatelessWidget {
  final TransactionModel transaction;
  const ReceiptScreen({super.key, required this.transaction});

  void _printOrShareReceipt(
    BuildContext context,
    NumberFormat fmt,
    String dateStr,
  ) {
    final sb = StringBuffer();
    sb.writeln('================================');
    sb.writeln('           KEDAIQYU             ');
    sb.writeln('   Aplikasi Kasir & Sembako     ');
    sb.writeln('================================');
    sb.writeln('No. Trx : ${transaction.formattedInvoiceNo}');
    sb.writeln('Waktu   : $dateStr');
    sb.writeln('Kasir   : ${transaction.cashierName ?? 'Kasir'}');
    sb.writeln('Metode  : ${transaction.metodePembayaran}');
    sb.writeln('--------------------------------');
    for (final it in transaction.items) {
      sb.writeln(it.namaProduk);
      sb.writeln(
        '  ${it.jumlah} x ${fmt.format(it.harga)} = ${fmt.format(it.subtotal)}',
      );
    }
    sb.writeln('--------------------------------');
    sb.writeln('Total      : ${fmt.format(transaction.total)}');
    sb.writeln('Uang Bayar : ${fmt.format(transaction.dibayar)}');
    sb.writeln('Kembalian  : ${fmt.format(transaction.kembalian)}');
    sb.writeln('================================');
    sb.writeln('  Terima Kasih Atas Kunjungan   ');
    sb.writeln('         Semoga Berkah          ');
    sb.writeln('================================');

    final receiptText = sb.toString();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: const Row(
          children: [
            Icon(Icons.print_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Nota Penjualan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.55,
          ),
          child: Container(
            width: double.maxFinite,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  receiptText,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.3,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: receiptText));
              Navigator.pop(ctx);
              AppTheme.showSnackBar(context, 
                const SnackBar(
                  content: Text(
                    'Nota berhasil disalin ke clipboard! Siap dikirim ke WA / cetak.',
                  ),
                  backgroundColor: AppTheme.success,
                ),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Salin Nota'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: receiptText));
              Navigator.pop(ctx);
              AppTheme.showSnackBar(context, 
                const SnackBar(
                  content: Text(
                    'Cetak langsung belum terhubung ke printer. '
                    'Nota disalin—tempel ke aplikasi printer/WhatsApp untuk mencetak.',
                  ),
                  backgroundColor: AppTheme.primary,
                ),
              );
            },
            icon: const Icon(Icons.print_rounded, size: 18),
            label: const Text('Salin untuk Cetak'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    );
    String formattedDate;
    try {
      formattedDate = DateFormat(
        'dd MMM yyyy, HH:mm',
        'id_ID',
      ).format(transaction.createdAt);
    } catch (_) {
      formattedDate = DateFormat('dd/MM/yyyy HH:mm')
          .format(transaction.createdAt);
    }

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'Transaksi Berhasil',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: AppTheme.darkNavy,
            ),
          ),
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              tooltip: 'Cetak Nota',
              icon: const Icon(Icons.print_rounded),
              onPressed: () =>
                  _printOrShareReceipt(context, currencyFormat, formattedDate),
            ),
          ],
        ),
        bottomNavigationBar: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      side: const BorderSide(color: AppTheme.primary),
                    ),
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/dashboard',
                      (r) => false,
                    ),
                    child: const Text(
                      'Ke Dashboard',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text(
                      'Transaksi Baru',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: Colors.grey.shade200),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: const BoxDecoration(
                          color: AppTheme.softBlue,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_circle,
                          size: 36,
                          color: AppTheme.success,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'KedaiQyu',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.darkNavy,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Kelola usaha jadi lebih mudah.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _meta('No. Transaksi', transaction.formattedInvoiceNo),
                      _meta('Waktu', formattedDate),
                      _meta('Kasir', transaction.cashierName ?? 'Kasir'),
                      _meta('Metode', transaction.metodePembayaran),
                      _meta('Status', transaction.status),
                      const Divider(height: 28),
                      ...transaction.items.map(
                        (item) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.namaProduk,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.darkNavy,
                                      ),
                                    ),
                                    Text(
                                      '${currencyFormat.format(item.harga)} x ${item.jumlah}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                currencyFormat.format(item.subtotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.darkNavy,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 28),
                      _sum(
                        'Total Belanja',
                        currencyFormat.format(transaction.total),
                        bold: true,
                      ),
                      _sum(
                        'Uang Diterima',
                        currencyFormat.format(transaction.dibayar),
                      ),
                      _sum(
                        'Kembalian',
                        currencyFormat.format(transaction.kembalian),
                        highlight: true,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: () => _printOrShareReceipt(
                            context,
                            currencyFormat,
                            formattedDate,
                          ),
                          icon: const Icon(Icons.print_rounded),
                          label: const Text(
                            'Cetak / Bagikan Nota',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Terima kasih atas kunjungan Anda!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.darkNavy,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Struk ini tidak menampilkan informasi modal atau keuntungan.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.secondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _meta(String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            l,
            style: const TextStyle(fontSize: 12, color: AppTheme.secondary),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.darkNavy,
            ),
          ),
        ),
      ],
    ),
  );
  Widget _sum(
    String l,
    String v, {
    bool bold = false,
    bool highlight = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            l,
            style: TextStyle(
              fontWeight: bold || highlight ? FontWeight.bold : FontWeight.w500,
              color: highlight ? AppTheme.primary : AppTheme.darkNavy,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: bold || highlight ? FontWeight.bold : FontWeight.w600,
              color: highlight ? AppTheme.primary : AppTheme.darkNavy,
            ),
          ),
        ),
      ],
    ),
  );
}

// ═════════════════════════════════════════════════════════════════════════════

class TransactionHistoryScreen extends StatefulWidget {
  final bool isOwner;
  const TransactionHistoryScreen({super.key, required this.isOwner});
  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  final _service = TransactionService();
  final _fmt = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );
  static final _dateFmtId = DateFormat('dd MMM yyyy, HH:mm', 'id_ID');
  static final _dateFmtFallback = DateFormat('dd/MM/yyyy HH:mm');

  String _formatDate(DateTime dt) {
    try {
      return _dateFmtId.format(dt);
    } catch (_) {
      return _dateFmtFallback.format(dt);
    }
  }

  List<TransactionModel> _items = [];
  bool _loading = true;
  String? _error;
  String _method = 'Semua';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.getTransactions(
        method: _method == 'Semua' ? null : _method,
      );
      if (!mounted) return;
      setState(() {
        _items = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openDetail(String id) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    TransactionModel? tx;
    String? errorText;
    try {
      tx = await _service.getTransactionById(id);
    } catch (e) {
      errorText = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
    if (!mounted) return;
    if (errorText != null) {
      AppTheme.showSnackBar(context, 
        SnackBar(content: Text('Gagal memuat detail: $errorText')),
      );
      return;
    }
    if (tx == null) return;
    final txData = tx;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, c) => ListView(
          controller: c,
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.paddingOf(ctx).bottom,
          ),
          children: [
            Text(
              'Detail Transaksi',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'No: ${txData.formattedInvoiceNo}',
              style: const TextStyle(
                color: AppTheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text('Waktu: ${_formatDate(txData.createdAt)}'),
            Text(
              'Metode: ${txData.metodePembayaran} • Status: ${txData.status}',
            ),
            const Divider(height: 24),
            ...txData.items.map(
              (i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            i.namaProduk,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${_fmt.format(i.harga)} x ${i.jumlah}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.secondary,
                            ),
                          ),
                          if (widget.isOwner)
                            Text(
                              'Modal: ${_fmt.format(i.hargaModal)} • Laba: ${_fmt.format(i.keuntungan)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.success,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _fmt.format(i.subtotal),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),
            _row('Total', _fmt.format(txData.total), bold: true),
            _row('Dibayar', _fmt.format(txData.dibayar)),
            _row('Kembalian', _fmt.format(txData.kembalian)),
            if (widget.isOwner) ...[
              const SizedBox(height: 8),
              _row('Total Modal', _fmt.format(txData.totalModal)),
              _row(
                'Keuntungan',
                _fmt.format(txData.totalKeuntungan),
                color: AppTheme.success,
                bold: true,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String l, String v, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(l),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text('Riwayat Transaksi'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Text('Metode: '),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _method,
                    items: const [
                      DropdownMenuItem(value: 'Semua', child: Text('Semua')),
                      DropdownMenuItem(value: 'Tunai', child: Text('Tunai')),
                      DropdownMenuItem(value: 'QRIS', child: Text('QRIS')),
                    ],
                    onChanged: (v) {
                      setState(() => _method = v ?? 'Semua');
                      _load();
                    },
                  ),
                  const Spacer(),
                  IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppTheme.error,
                              size: 40,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppTheme.secondary),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _load,
                              child: const Text('Coba Lagi'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                  ? const Center(
                      child: Text(
                        'Belum ada transaksi.',
                        style: TextStyle(color: AppTheme.secondary),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          8,
                          16,
                          16 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final tx = _items[i];
                          return Card(
                            margin: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () => _openDetail(tx.id),
                              leading: const Icon(
                                Icons.receipt_long_outlined,
                                color: AppTheme.primary,
                              ),
                              title: Text(
                                _fmt.format(tx.total),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${_formatDate(tx.createdAt)} • ${tx.metodePembayaran}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Chip(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                labelStyle: const TextStyle(fontSize: 11),
                                label: Text(tx.status),
                                backgroundColor: tx.status == 'berhasil'
                                    ? AppTheme.softBlue
                                    : Colors.orange.shade50,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
