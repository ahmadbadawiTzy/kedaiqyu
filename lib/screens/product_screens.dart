import '../config/app_config.dart';
import '../models/app_models.dart';
import '../services/auth_service.dart';
import '../services/inventory_service.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

class ProductScreen extends StatefulWidget {
  final bool isOwner;
  const ProductScreen({super.key, this.isOwner = true});

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  final ProductService _productService = ProductService();
  final CategoryService _categoryService = CategoryService();
  final AuthService _authService = AuthService();
  final TextEditingController _searchController = TextEditingController();
  final currencyFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  List<ProductModel> _products = [];
  List<CategoryModel> _categories = [];
  String? _selectedCategoryId;
  bool _isLoading = true;
  bool _effectiveIsOwner = false;
  String? _loadError;
  int _currentPage = 0;
  static const int _pageSize = 12;
  Timer? _searchDebounce;
  final Map<String, Uint8List> _base64Cache = {};

  @override
  void initState() {
    super.initState();
    _effectiveIsOwner = widget.isOwner;
    _fetch();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _base64Cache.clear();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _fetch(resetPage: true, refreshCategories: false);
    });
  }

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

  Future<void> _fetch({
    bool resetPage = false,
    bool refreshCategories = true,
  }) async {
    setState(() {
      _isLoading = true;
      _loadError = null;
      if (resetPage) _currentPage = 0;
    });
    try {
      final shouldLoadCats = refreshCategories || _categories.isEmpty;
      final results = await Future.wait<dynamic>([
        _authService.getCurrentUserRole(),
        if (shouldLoadCats)
          _categoryService.getCategories()
        else
          Future.value(_categories),
        _productService.getProducts(
          search: _searchController.text,
          categoryId: _selectedCategoryId,
        ),
      ]);
      final role = results[0] as String?;
      final cats = results[1] as List<CategoryModel>;
      final prods = results[2] as List<ProductModel>;
      if (!mounted) return;
      setState(() {
        _effectiveIsOwner = widget.isOwner && (role == null || role == 'owner');
        _categories = cats;
        _products = prods;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _seed100Products() async {
    setState(() => _isLoading = true);
    try {
      final inserted = await _productService.seedDefaultSembakoProducts(
        force: true,
      );
      await _fetch(resetPage: true);
      if (!mounted) return;
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text(
            inserted > 0 ? 'Berhasil menambahkan $inserted produk sembako.' : 'Semua 100 produk sembako sudah tersedia (tidak ada duplikat).',
          ),
          backgroundColor: inserted > 0 ? AppTheme.success : AppTheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text('Gagal mengisi data produk: $e'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<String?> _showSearchableCategoryPicker(
    BuildContext ctx,
    String? currentId,
  ) async {
    final searchCtrl = TextEditingController();
    return showModalBottomSheet<String>(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bCtx) => StatefulBuilder(
        builder: (bCtx, setModalState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = _categories
              .where((c) => c.nama.toLowerCase().contains(q))
              .toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(bCtx).bottom,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(bCtx).height * 0.82,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Pilih Kategori Produk',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(bCtx),
                          ),
                        ],
                      ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Ketik untuk cari kategori...',
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: Color(0xFF64748B),
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.add_rounded, color: Color(0xFF2563EB)),
                  label: const Text(
                    '+ Buat Kategori Baru',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  onPressed: () async {
                    final newCat = await _promptAddCategory(ctx);
                    if (newCat != null) {
                      if (!_categories.any((c) => c.id == newCat.id)) {
                        _categories.add(newCat);
                        _categories.sort((a, b) => a.nama.compareTo(b.nama));
                      }
                      if (bCtx.mounted) Navigator.pop(bCtx, newCat.id);
                    }
                  },
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.label_off_outlined),
                        title: const Text('Tanpa Kategori'),
                        selected: currentId == null || currentId.isEmpty,
                        trailing: (currentId == null || currentId.isEmpty)
                            ? const Icon(Icons.check, color: Color(0xFF2563EB))
                            : null,
                        onTap: () => Navigator.pop(bCtx, ''),
                      ),
                      const Divider(height: 1),
                      ...filtered.map((c) {
                        final isSel = currentId == c.id;
                        return ListTile(
                          leading: const Icon(Icons.category_outlined),
                          title: Text(
                            c.nama,
                            style: TextStyle(
                              fontWeight: isSel
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isSel
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFF1E293B),
                            ),
                          ),
                          selected: isSel,
                          trailing: isSel
                              ? const Icon(
                                  Icons.check,
                                  color: Color(0xFF2563EB),
                                )
                              : null,
                          onTap: () => Navigator.pop(bCtx, c.id),
                        );
                      }),
                      if (filtered.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'Kategori tidak ditemukan.\nSentuh "+ Buat Kategori Baru" di atas.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Color(0xFF94A3B8)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
        },
      ),
    );
  }

  Future<CategoryModel?> _promptAddCategory(BuildContext ctx) async {
    final ctrl = TextEditingController();
    const suggestions = [
      'Minyak',
      'Beras',
      'Gula & Garam',
      'Mie & Makanan Instan',
      'Bumbu Dapur',
      'Telur & Olahan',
      'Minuman',
      'Makanan Ringan / Snack',
      'Kebutuhan Rumah Tangga',
    ];

    return showDialog<CategoryModel>(
      context: ctx,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.category_outlined, color: AppTheme.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tambah Kategori Baru',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ketik kategori baru atau sentuh saran sembako di bawah:',
                  style: TextStyle(fontSize: 12, color: AppTheme.secondary),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: suggestions.map((s) {
                    final isExisting = _categories.any(
                      (c) => c.nama.toLowerCase() == s.toLowerCase(),
                    );
                    return ActionChip(
                      label: Text(s),
                      avatar: isExisting
                          ? const Icon(
                              Icons.check,
                              size: 14,
                              color: AppTheme.success,
                            )
                          : null,
                      backgroundColor: ctrl.text == s
                          ? AppTheme.softBlue
                          : Colors.grey.shade100,
                      onPressed: () {
                        setDlgState(() => ctrl.text = s);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nama Kategori *',
                    hintText: 'Contoh: Minyak, Beras, Minuman',
                    prefixIcon: Icon(Icons.label_outline),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                final text = ctrl.text.trim();
                if (text.isEmpty) return;

                // Cek apakah sudah ada di list
                try {
                  final existing = _categories.firstWhere(
                    (c) => c.nama.toLowerCase() == text.toLowerCase(),
                  );
                  Navigator.pop(dlgCtx, existing);
                  return;
                } catch (_) {}

                try {
                  final created = await _categoryService.add(text);
                  if (dlgCtx.mounted) {
                    Navigator.pop(dlgCtx, created);
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    AppTheme.showSnackBar(ctx, 
                      SnackBar(
                        content: Text(
                          e.toString().replaceFirst('Exception: ', ''),
                        ),
                        backgroundColor: AppTheme.error,
                      ),
                    );
                  }
                }
              },
              child: const Text('Simpan & Pilih'),
            ),
          ],
        ),
      ),
    );
  }

  void _showProductDialog({ProductModel? product}) {
    if (!_effectiveIsOwner) return;
    final isEditing = product != null;
    final namaCtrl = TextEditingController(text: product?.nama ?? '');
    final hargaJualCtrl = TextEditingController(
      text: product != null ? product.hargaJual.toStringAsFixed(0) : '',
    );
    final hargaBeliCtrl = TextEditingController(
      text: product != null ? product.hargaBeli.toStringAsFixed(0) : '',
    );
    final stokCtrl = TextEditingController(
      text: product != null ? product.stok.toString() : '',
    );
    final satuanCtrl = TextEditingController(text: product?.satuan ?? '');
    String? kategoriId = product?.kategoriId;
    String? currentGambarUrl = product?.gambarUrl;
    bool isUploadingImage = false;
    bool isSaving = false;
    String? submitError;
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ManagedDialogControllers(
        controllers: [
          namaCtrl,
          hargaJualCtrl,
          hargaBeliCtrl,
          stokCtrl,
          satuanCtrl,
        ],
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) {
          Future<void> pickImage(ImageSource source) async {
            try {
              final picker = ImagePicker();
              final file = await picker.pickImage(
                source: source,
                maxWidth: 800,
                maxHeight: 800,
                imageQuality: 80,
              );
              if (file == null) return;
              setS(() => isUploadingImage = true);
              final uploadedUrl = await _productService.uploadProductImage(
                file,
              );
              if (!ctx.mounted) return;
              setS(() {
                currentGambarUrl = uploadedUrl;
                isUploadingImage = false;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setS(() => isUploadingImage = false);
              AppTheme.showSnackBar(ctx, 
                SnackBar(content: Text('Gagal memilih foto: $e')),
              );
            }
          }

          Future<void> promptUrl() async {
            final urlCtrl = TextEditingController(text: currentGambarUrl ?? '');
            final res = await showDialog<String>(
              context: ctx,
              builder: (c) => ManagedDialogControllers(
                controllers: [urlCtrl],
                builder: (c) => AlertDialog(
                  title: const Text('Link URL Foto Produk'),
                  content: TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      hintText: 'https://example.com/foto-produk.jpg',
                      labelText: 'URL Foto',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Batal'),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(c, urlCtrl.text.trim()),
                      child: const Text('Gunakan'),
                    ),
                  ],
                ),
              ),
            );
            if (res != null && ctx.mounted) {
              setS(() => currentGambarUrl = res.isEmpty ? null : res);
            }
          }

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              isEditing ? 'Edit Produk' : 'Tambah Produk',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.darkNavy,
              ),
            ),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Product Photo Picker Header
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 96,
                            height: 96,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                                width: 1.2,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: isUploadingImage
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Color(0xFF2563EB),
                                    ),
                                  )
                                : currentGambarUrl != null &&
                                      currentGambarUrl!.isNotEmpty
                                ? Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      _buildImageFromUrlOrBase64(
                                        currentGambarUrl!,
                                        96,
                                      ),
                                      Positioned(
                                        top: 4,
                                        right: 4,
                                        child: InkWell(
                                          onTap: () => setS(
                                            () => currentGambarUrl = null,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: const BoxDecoration(
                                              color: Colors.black54,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.close_rounded,
                                              size: 14,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : const Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.add_a_photo_outlined,
                                        size: 32,
                                        color: Color(0xFF64748B),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        'Foto Produk',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 4,
                            children: [
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: isUploadingImage
                                    ? null
                                    : () => pickImage(ImageSource.camera),
                                icon: const Icon(
                                  Icons.camera_alt_rounded,
                                  size: 15,
                                ),
                                label: const Text(
                                  'Kamera',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: isUploadingImage
                                    ? null
                                    : () => pickImage(ImageSource.gallery),
                                icon: const Icon(
                                  Icons.photo_library_rounded,
                                  size: 15,
                                ),
                                label: const Text(
                                  'Galeri',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: isUploadingImage ? null : promptUrl,
                                icon: const Icon(Icons.link_rounded, size: 15),
                                label: const Text(
                                  'URL',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: namaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Produk *',
                        prefixIcon: Icon(Icons.inventory_2_outlined),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Nama wajib diisi'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () async {
                        final chosen = await _showSearchableCategoryPicker(
                          ctx,
                          kategoriId,
                        );
                        if (chosen != null) {
                          setS(
                            () => kategoriId = chosen.isEmpty ? null : chosen,
                          );
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Kategori (Sentuh untuk Cari)',
                          prefixIcon: Icon(Icons.category_outlined),
                          suffixIcon: Icon(
                            Icons.search_rounded,
                            color: AppTheme.primary,
                          ),
                        ),
                        child: Text(
                          kategoriId == null || (kategoriId?.isEmpty ?? true)
                              ? 'Tanpa kategori'
                              : (_categories
                                        .where((c) => c.id == kategoriId)
                                        .isEmpty
                                    ? 'Tanpa kategori'
                                    : _categories
                                          .firstWhere((c) => c.id == kategoriId)
                                          .nama),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: kategoriId != null
                                ? FontWeight.w700
                                : FontWeight.normal,
                            color: kategoriId != null
                                ? const Color(0xFF1E293B)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: hargaBeliCtrl,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Harga Modal *',
                        prefixText: 'Rp ',
                        prefixIcon: Icon(Icons.shopping_bag_outlined),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Harga modal wajib diisi';
                        }
                        if (double.tryParse(v) == null || double.parse(v) < 0) {
                          return 'Tidak valid';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: hargaJualCtrl,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Harga Jual *',
                        prefixText: 'Rp ',
                        prefixIcon: Icon(Icons.sell_outlined),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Harga jual wajib diisi';
                        }
                        if (double.tryParse(v) == null || double.parse(v) < 0) {
                          return 'Tidak valid';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: stokCtrl,
                            enabled: !isSaving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Stok *',
                              prefixIcon: Icon(Icons.numbers_rounded),
                              prefixIconConstraints: BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Wajib';
                              }
                              if (int.tryParse(v) == null || int.parse(v) < 0) {
                                return 'Tidak valid';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: satuanCtrl,
                            enabled: !isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Satuan',
                              hintText: 'pcs/kg/liter',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        hargaJualCtrl,
                        hargaBeliCtrl,
                      ]),
                      builder: (context, _) {
                        final hj = double.tryParse(hargaJualCtrl.text) ?? 0;
                        final hb = double.tryParse(hargaBeliCtrl.text) ?? 0;
                        final profit = hj - hb;
                        final margin = hj <= 0 ? 0.0 : (profit / hj) * 100;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: profit >= 0
                                ? AppTheme.softBlue
                                : AppTheme.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Estimasi Keuntungan per Unit',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Modal: ${currencyFormat.format(hb)}  •  Jual: ${currencyFormat.format(hj)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              Text(
                                'Keuntungan: ${currencyFormat.format(profit)}  •  Margin: ${margin.toStringAsFixed(2)}%',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: profit >= 0
                                      ? AppTheme.success
                                      : AppTheme.error,
                                ),
                              ),
                              if (hj < hb && hj > 0)
                                const Padding(
                                  padding: EdgeInsets.only(top: 4),
                                  child: Text(
                                    'Peringatan: harga jual lebih rendah dari modal.',
                                    style: TextStyle(
                                      color: AppTheme.error,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (submitError != null) ...[
                      const SizedBox(height: 12),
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
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(100, 42),
                ),
                onPressed: isSaving || isUploadingImage
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final hjv = double.parse(hargaJualCtrl.text);
                        final hbv = double.parse(hargaBeliCtrl.text);
                        if (hjv < hbv) {
                          final cont = await showDialog<bool>(
                            context: ctx,
                            builder: (c) => AlertDialog(
                              title: const Text('Peringatan'),
                              content: const Text(
                                'Harga jual lebih rendah dari modal. Tetap simpan?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('Batal'),
                                ),
                                ElevatedButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('Simpan'),
                                ),
                              ],
                            ),
                          );
                          if (cont != true) return;
                          if (!ctx.mounted) return;
                        }
                        setS(() {
                          isSaving = true;
                          submitError = null;
                        });
                        try {
                          final model = ProductModel(
                            id: product?.id ?? '',
                            nama: namaCtrl.text.trim(),
                            kategoriId: kategoriId,
                            hargaJual: hjv,
                            hargaBeli: hbv,
                            stok: int.parse(stokCtrl.text),
                            satuan: satuanCtrl.text.trim().isEmpty
                                ? null
                                : satuanCtrl.text.trim(),
                            gambarUrl: currentGambarUrl,
                          );
                          if (isEditing) {
                            await _productService.updateProduct(model);
                          } else {
                            await _productService.addProduct(model);
                          }
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (!mounted) return;
                          AppTheme.showSnackBar(context, 
                            SnackBar(
                              content: Text(
                                isEditing
                                    ? 'Produk berhasil diperbarui.'
                                    : 'Produk berhasil ditambahkan.',
                              ),
                              backgroundColor: AppTheme.success,
                            ),
                          );
                          _fetch();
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
                    : Text(isEditing ? 'Simpan' : 'Tambah'),
              ),
            ],
          );
        },
      ),
      ),
    );
  }

  void _confirmDelete(ProductModel product) {
    if (!_effectiveIsOwner) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Produk'),
        content: Text('Hapus "${product.nama}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              minimumSize: const Size(80, 40),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _productService.deleteProduct(product.id);
                if (!mounted) return;
                AppTheme.showSnackBar(context, 
                  const SnackBar(
                    content: Text('Produk berhasil dihapus.'),
                    backgroundColor: AppTheme.success,
                  ),
                );
                _fetch();
              } catch (e) {
                if (!mounted) return;
                AppTheme.showSnackBar(context, 
                  SnackBar(
                    content: Text(e.toString().replaceFirst('Exception: ', '')),
                    backgroundColor: AppTheme.error,
                  ),
                );
              }
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  Widget _buildImageFromUrlOrBase64(String source, double size) {
    final decodePx = (size * 2.5).round().clamp(64, 320);
    if (source.startsWith('data:image')) {
      final bytes = _decodeBase64Cached(source);
      if (bytes != null) {
        return Image.memory(
          bytes,
          width: size,
          height: size,
          cacheWidth: decodePx,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_rounded),
        );
      }
    } else if (source.startsWith('http')) {
      return Image.network(
        source,
        width: size,
        height: size,
        cacheWidth: decodePx,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_rounded),
      );
    }
    return const Icon(Icons.inventory_2_outlined);
  }

  Widget _buildProductThumb(ProductModel p) {
    if (p.gambarUrl != null && p.gambarUrl!.isNotEmpty) {
      if (p.gambarUrl!.startsWith('data:image')) {
        final bytes = _decodeBase64Cached(p.gambarUrl!);
        if (bytes != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(
              bytes,
              width: 56,
              height: 56,
              cacheWidth: 168,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildFallbackThumb(p.nama),
            ),
          );
        }
      } else if (p.gambarUrl!.startsWith('http')) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.network(
            p.gambarUrl!,
            width: 56,
            height: 56,
            cacheWidth: 168,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _buildFallbackThumb(p.nama),
          ),
        );
      }
    }
    return _buildFallbackThumb(p.nama);
  }

  Widget _buildFallbackThumb(String name) {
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

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(child: Text(emoji, style: const TextStyle(fontSize: 26))),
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
            'Produk',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: _fetch,
              icon: const Icon(Icons.refresh_rounded, size: 22),
              color: const Color(0xFF1E293B),
            ),
            if (_effectiveIsOwner)
              PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_vert_rounded,
                  size: 22,
                  color: Color(0xFF1E293B),
                ),
                onSelected: (val) {
                  if (val == 'seed_100') {
                    _seed100Products();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'seed_100',
                    child: Row(
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 20,
                          color: AppTheme.primary,
                        ),
                        SizedBox(width: 8),
                        Text('Isi 100 Produk Sembako'),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
        bottomNavigationBar: _effectiveIsOwner
            ? SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
                    ),
                  ),
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                      onPressed: () => _showProductDialog(),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_rounded, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Tambah Produk',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : null,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                // Search Bar & Filter
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 46),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: TextField(
                            controller: _searchController,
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
                              suffixIcon: _searchController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: () {
                                        _searchController.clear();
                                        _fetch(
                                          resetPage: true,
                                          refreshCategories: false,
                                        );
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
                      const SizedBox(width: 10),
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(23),
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.filter_list_rounded, size: 22),
                          color: const Color(0xFF64748B),
                          tooltip: 'Reset filter',
                          onPressed: () {
                            final hasFilter =
                                _selectedCategoryId != null ||
                                _searchController.text.trim().isNotEmpty;
                            if (!hasFilter) {
                              AppTheme.showSnackBar(context, 
                                const SnackBar(
                                  content: Text(
                                    'Pilih kategori di bawah untuk memfilter produk.',
                                  ),
                                ),
                              );
                              return;
                            }
                            setState(() {
                              _selectedCategoryId = null;
                              _searchController.clear();
                            });
                            _fetch(resetPage: true, refreshCategories: false);
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                // Horizontal Category Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      _buildCategoryPill(
                        label: 'Semua',
                        isSelected: _selectedCategoryId == null,
                        onTap: () {
                          setState(() => _selectedCategoryId = null);
                          _fetch(resetPage: true, refreshCategories: false);
                        },
                      ),
                      ..._categories.map((c) {
                        return _buildCategoryPill(
                          label: c.nama,
                          isSelected: _selectedCategoryId == c.id,
                          onTap: () {
                            setState(() => _selectedCategoryId = c.id);
                            _fetch(resetPage: true, refreshCategories: false);
                          },
                        );
                      }),
                      if (_categories.isEmpty) ...[
                        _buildCategoryPill(
                          label: 'Sembako',
                          isSelected: false,
                          onTap: () {},
                        ),
                        _buildCategoryPill(
                          label: 'Minuman',
                          isSelected: false,
                          onTap: () {},
                        ),
                        _buildCategoryPill(
                          label: 'Lainnya',
                          isSelected: false,
                          onTap: () {},
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                if (_loadError != null)
                  _LoadErrorBanner(
                    message: _loadError!,
                    onRetry: () => _fetch(resetPage: true),
                  ),

                // Product List Items
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF2563EB),
                          ),
                        )
                      : (_loadError == null && _products.isEmpty)
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 16,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text(
                                  '📦',
                                  style: TextStyle(fontSize: 44),
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Belum ada produk.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Sentuh tombol di bawah untuk menambah produk baru.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                if (_effectiveIsOwner) ...[
                                  const SizedBox(height: 16),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF2563EB),
                                      minimumSize: const Size(160, 42),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                    onPressed: () => _showProductDialog(),
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('Tambah Sekarang'),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(200, 42),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                    onPressed: _seed100Products,
                                    icon: const Icon(
                                      Icons.playlist_add_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Isi 100 Produk Sembako'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _fetch,
                          color: const Color(0xFF2563EB),
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            itemCount: pagedProducts.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final p = pagedProducts[index];
                              final categoryName = p.kategoriNama ?? 'Sembako';

                              return InkWell(
                                onTap: _effectiveIsOwner
                                    ? () => _showProductDialog(product: p)
                                    : null,
                                borderRadius: BorderRadius.circular(18),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: const Color(0xFFF1F5F9),
                                      width: 1.4,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF64748B)
                                            .withValues(alpha: 0.04),
                                        blurRadius: 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      _buildProductThumb(p),
                                      const SizedBox(width: 14),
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
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF1E293B),
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              categoryName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              currencyFormat.format(
                                                p.hargaJual,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF1E293B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      // Green Pill Badge: Stok: XX
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.stok > 5
                                              ? const Color(0xFFECFDF5)
                                              : const Color(0xFFFEF2F2),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Text(
                                          'Stok: ${p.stok}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.stok > 5
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFEF4444),
                                          ),
                                        ),
                                      ),
                                      if (_effectiveIsOwner)
                                        PopupMenuButton<String>(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 36,
                                          ),
                                          icon: const Icon(
                                            Icons.more_vert_rounded,
                                            color: Color(0xFF94A3B8),
                                            size: 20,
                                          ),
                                          onSelected: (val) {
                                            if (val == 'edit') {
                                              _showProductDialog(product: p);
                                            } else if (val == 'delete') {
                                              _confirmDelete(p);
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            const PopupMenuItem(
                                              value: 'edit',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.edit_outlined,
                                                    size: 18,
                                                  ),
                                                  SizedBox(width: 8),
                                                  Text('Ubah'),
                                                ],
                                              ),
                                            ),
                                            const PopupMenuItem(
                                              value: 'delete',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.delete_outline,
                                                    size: 18,
                                                    color: Colors.red,
                                                  ),
                                                  SizedBox(width: 8),
                                                  Text(
                                                    'Hapus',
                                                    style: TextStyle(
                                                      color: Colors.red,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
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
                      bottom: !_effectiveIsOwner,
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
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Hal ${safePage + 1} / $totalPages',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                Text(
                                  '(${_products.length} produk)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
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

  Widget _buildCategoryPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF2563EB)
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? Colors.white : const Color(0xFF64748B),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  final _service = ProductService();
  final _catService = CategoryService();
  final _authService = AuthService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<ProductModel> _products = [];
  List<CategoryModel> _categories = [];
  String? _selectedCategoryId;
  bool _loading = true;
  bool _isOwner = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      _authService.getCurrentUserRole(),
      _service.getProducts(),
      _catService.getCategories(),
    ]);
    if (!mounted) return;
    final role = results[0] as String?;
    setState(() {
      _isOwner = role == null || role == 'owner';
      _products = results[1] as List<ProductModel>;
      _categories = results[2] as List<CategoryModel>;
      _loading = false;
    });
  }

  List<ProductModel> get _filteredProducts {
    final query = _searchCtrl.text.trim().toLowerCase();
    return _products.where((p) {
      final matchesSearch =
          query.isEmpty ||
          p.nama.toLowerCase().contains(query) ||
          (p.satuan != null && p.satuan!.toLowerCase().contains(query)) ||
          (p.kategoriNama != null &&
              p.kategoriNama!.toLowerCase().contains(query));
      final matchesCategory =
          _selectedCategoryId == null || p.kategoriId == _selectedCategoryId;
      return matchesSearch && matchesCategory;
    }).toList();
  }

  Future<void> _adjust(ProductModel p) async {
    if (!_isOwner) return;
    final qtyCtrl = TextEditingController();
    String jenis = 'masuk';
    final ketCtrl = TextEditingController();
    bool isSaving = false;
    String? submitError;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ManagedDialogControllers(
        controllers: [qtyCtrl, ketCtrl],
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
          title: Text('Penyesuaian Stok: ${p.nama}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Stok saat ini: ${p.stok} ${p.satuan ?? ''}'),
                if (submitError != null) ...[
                  const SizedBox(height: 10),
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
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: jenis,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                      value: 'masuk',
                      child: Text(
                        'Barang Masuk (+)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'keluar',
                      child: Text(
                        'Barang Keluar (-)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'penyesuaian',
                      child: Text(
                        'Penyesuaian (set delta +/-)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: isSaving
                      ? null
                      : (v) => setS(() => jenis = v ?? 'masuk'),
                  decoration: const InputDecoration(labelText: 'Jenis'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: qtyCtrl,
                  enabled: !isSaving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Jumlah'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ketCtrl,
                  enabled: !isSaving,
                  decoration: const InputDecoration(labelText: 'Keterangan'),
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
              style: ElevatedButton.styleFrom(minimumSize: const Size(90, 40)),
              onPressed: isSaving
                  ? null
                  : () async {
                      final qty = int.tryParse(qtyCtrl.text) ?? 0;
                      if (qty == 0) {
                        setS(
                          () => submitError = 'Jumlah harus lebih dari 0.',
                        );
                        return;
                      }
                      int delta = qty;
                      if (jenis == 'keluar') delta = -qty.abs();
                      if (jenis == 'masuk') delta = qty.abs();
                      setS(() {
                        isSaving = true;
                        submitError = null;
                      });
                      try {
                        await _service.adjustStock(
                          productId: p.id,
                          delta: delta,
                          jenis: jenis,
                          keterangan: ketCtrl.text.trim().isEmpty
                              ? null
                              : ketCtrl.text.trim(),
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

    if (ok == true && mounted) {
      AppTheme.showSnackBar(context, 
        const SnackBar(
          content: Text('Stok berhasil diperbarui.'),
          backgroundColor: AppTheme.success,
        ),
      );
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredProducts;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Manajemen Stok'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              )
            : Column(
                children: [
                  // Search Input Field
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        textAlignVertical: TextAlignVertical.center,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Cari nama produk / barcode stok...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF64748B),
                          ),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Category Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: _selectedCategoryId == null,
                            label: const Text('Semua Kategori'),
                            onSelected: (v) =>
                                setState(() => _selectedCategoryId = null),
                            selectedColor: const Color(0xFFDBEAFE),
                            checkmarkColor: const Color(0xFF2563EB),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _selectedCategoryId == null
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFF1E293B),
                            ),
                          ),
                        ),
                        ..._categories.map((c) {
                          final isSel = _selectedCategoryId == c.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              selected: isSel,
                              label: Text(c.nama),
                              onSelected: (v) => setState(
                                () => _selectedCategoryId = isSel ? null : c.id,
                              ),
                              selectedColor: const Color(0xFFDBEAFE),
                              checkmarkColor: const Color(0xFF2563EB),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isSel
                                    ? const Color(0xFF2563EB)
                                    : const Color(0xFF1E293B),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Products Count Info
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'Menampilkan ${list.length} produk',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Total produk: ${_products.length}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // List
                  Expanded(
                    child: list.isEmpty
                        ? const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.inventory_2_outlined,
                                  size: 48,
                                  color: Color(0xFF94A3B8),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'Produk tidak ditemukan.',
                                  style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                16,
                                16,
                                16 + MediaQuery.paddingOf(context).bottom,
                              ),
                              itemCount: list.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final p = list[i];
                                final low = p.stok <= 5;
                                return Card(
                                  margin: EdgeInsets.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  elevation: 0.5,
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    leading: CircleAvatar(
                                      backgroundColor: low
                                          ? const Color(0xFFFEF3C7)
                                          : const Color(0xFFEFF6FF),
                                      child: Icon(
                                        Icons.inventory_2_outlined,
                                        color: low
                                            ? const Color(0xFFD97706)
                                            : const Color(0xFF2563EB),
                                        size: 20,
                                      ),
                                    ),
                                    title: Text(
                                      p.nama,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Stok: ${p.stok} ${p.satuan ?? ''} ${p.kategoriNama != null ? '• ${p.kategoriNama}' : ''}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        if (low) ...[
                                          const SizedBox(height: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: const Text(
                                              'Menipis',
                                              style: TextStyle(
                                                color: Color(0xFFB45309),
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    trailing: _isOwner
                                        ? ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF2563EB,
                                              ),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 6,
                                                  ),
                                              minimumSize: const Size(0, 36),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              elevation: 0,
                                            ),
                                            onPressed: () => _adjust(p),
                                            child: const Text(
                                              'Sesuaikan',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          )
                                        : null,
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

/// Banner kegagalan memuat produk/kategori. Ditampilkan agar layar tidak
/// terlihat kosong seolah-olah toko belum punya produk saat server gagal.
class _LoadErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _LoadErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF991B1B),
                height: 1.35,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Coba Lagi')),
        ],
      ),
    );
  }
}
