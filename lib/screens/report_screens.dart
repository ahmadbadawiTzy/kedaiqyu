import '../config/app_config.dart';
import '../models/app_models.dart';
import '../services/auth_service.dart';
import '../services/offline_and_expense_service.dart';
import '../services/transaction_service.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class ReportScreen extends StatefulWidget {
  final int initialTab;
  const ReportScreen({super.key, this.initialTab = 0});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen>
    with SingleTickerProviderStateMixin {
  final TransactionService _tx = TransactionService();
  final ExpenseService _exp = ExpenseService();
  final AuthService _auth = AuthService();
  final NumberFormat _fmt = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  late TabController _tabController;

  String _period = 'hari_ini';
  DateTimeRange? _customRange;
  bool _loading = true;
  String? _errorMessage;
  bool _isOwner = false;

  // Summary Metrics
  double _totalPenjualan = 0;
  double _totalModal = 0;
  double _labaKotor = 0;
  double _totalBiaya = 0;
  double _labaBersih = 0;
  int _jumlahTransaksi = 0;
  int _totalItemTerjual = 0;

  // Data lists
  List<TransactionModel> _txList = [];
  Map<String, int> _topProducts = {};
  List<ExpenseModel> _expenseList = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  (DateTime, DateTime) _range() {
    if (_period == 'custom' && _customRange != null) {
      return (
        WibTime.calendarDateStartUtc(_customRange!.start),
        WibTime.calendarDateEndUtc(_customRange!.end),
      );
    }
    final nowUtc = WibTime.nowUtc();
    final todayStart = WibTime.startOfDayUtc(nowUtc);
    final todayEnd = WibTime.endOfDayUtc(nowUtc);
    switch (_period) {
      case 'kemarin':
        final s = todayStart.subtract(const Duration(days: 1));
        return (s, todayStart.subtract(const Duration(milliseconds: 1)));
      case 'minggu_ini':
        return (todayStart.subtract(const Duration(days: 6)), todayEnd);
      case 'bulan_ini':
        return (WibTime.startOfMonthUtc(nowUtc), todayEnd);
      case 'hari_ini':
      default:
        return (todayStart, todayEnd);
    }
  }

  static final DateFormat _shortDateFmt = DateFormat('d MMM yyyy', 'id_ID');
  static final DateFormat _monthYearFmt = DateFormat('MMMM yyyy', 'id_ID');
  static final DateFormat _dateTimeFmt = DateFormat(
    'dd MMM yyyy, HH:mm',
    'id_ID',
  );

  String get _periodLabel {
    if (_period == 'custom' && _customRange != null) {
      return '${_shortDateFmt.format(_customRange!.start)} - ${_shortDateFmt.format(_customRange!.end)}';
    }
    final now = WibTime.toWib(WibTime.nowUtc());
    switch (_period) {
      case 'kemarin':
        final y = now.subtract(const Duration(days: 1));
        return 'Kemarin (${_shortDateFmt.format(y)})';
      case 'minggu_ini':
        return '7 Hari Terakhir';
      case 'bulan_ini':
        return 'Bulan Ini (${_monthYearFmt.format(now)})';
      default:
        return 'Hari Ini (${_shortDateFmt.format(now)})';
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      // Cek role pengguna: Owner vs Kasir
      final role = await _auth.getCurrentUserRole();
      final isOwner = role == 'owner';

      final (start, end) = _range();

      // Load transaksi dan biaya operasional secara paralel
      // Biaya operasional hanya untuk owner (RLS expenses owner-only).
      // Kasir tetap bisa melihat laporan penjualan tanpa data biaya.
      final results = await Future.wait<dynamic>([
        _tx.getTransactions(start: start, end: end),
        if (isOwner)
          _exp.getExpenses(start: start, end: end)
        else
          Future.value(<ExpenseModel>[]),
      ]);
      final txs = results[0] as List<TransactionModel>;
      final expenses = results[1] as List<ExpenseModel>;

      // Hitung summary dari transaksi yang berhasil
      final successTxs = txs.where((t) => t.status == 'berhasil').toList();
      final missingIds = successTxs
          .where((t) => t.items.isEmpty)
          .map((t) => t.id)
          .toList();
      final itemsByTxId = missingIds.isNotEmpty
          ? await _tx.getTransactionItemsBatch(missingIds)
          : const <String, List<TransactionItem>>{};

      double totalPenjualan = 0;
      double totalModal = 0;
      double labaKotor = 0;
      int totalItemsSold = 0;
      final topProductsMap = <String, int>{};

      final enrichedList = <TransactionModel>[];
      for (final t in successTxs) {
        totalPenjualan += t.total;
        final batchItems = itemsByTxId[t.id];
        final full = (t.items.isEmpty && batchItems != null)
            ? t.copyWith(items: batchItems)
            : t;
        enrichedList.add(full);

        for (final it in full.items) {
          totalItemsSold += it.jumlah;
          if (isOwner) {
            topProductsMap[it.namaProduk] =
                (topProductsMap[it.namaProduk] ?? 0) + it.jumlah;
          }
        }

        if (isOwner) {
          totalModal += full.totalModal;
          final itemProfit = full.totalKeuntungan;
          labaKotor += itemProfit > 0
              ? itemProfit
              : (full.total - full.totalModal);
        }
      }

      double totalBiaya = 0;
      if (isOwner) {
        for (final e in expenses) {
          totalBiaya += e.jumlah;
        }
      }

      final labaBersih = isOwner ? (labaKotor - totalBiaya) : 0.0;

      if (!mounted) return;
      setState(() {
        _isOwner = isOwner;
        _totalPenjualan = totalPenjualan;
        _totalModal = isOwner ? totalModal : 0;
        _labaKotor = isOwner ? labaKotor : 0;
        _totalBiaya = isOwner ? totalBiaya : 0;
        _labaBersih = labaBersih;
        _jumlahTransaksi = successTxs.length;
        _totalItemTerjual = totalItemsSold;
        _txList = enrichedList;
        _topProducts = isOwner ? topProductsMap : const {};
        _expenseList = isOwner ? expenses : const [];
        _loading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _pickCustomDateRange() async {
    final now = WibTime.toWib(WibTime.nowUtc());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: Color(0xFF2563EB),
            onPrimary: Colors.white,
            onSurface: Color(0xFF1E293B),
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _period = 'custom';
        _customRange = picked;
      });
      _load();
    }
  }

  void _showPeriodPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Pilih Periode Laporan',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 12),
                _periodTile(ctx, 'Hari Ini', 'hari_ini'),
                _periodTile(ctx, 'Kemarin', 'kemarin'),
                _periodTile(ctx, '7 Hari Terakhir', 'minggu_ini'),
                _periodTile(ctx, 'Bulan Ini', 'bulan_ini'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.date_range_rounded,
                    color: Color(0xFF2563EB),
                  ),
                  title: const Text(
                    'Pilih Rentang Tanggal Custom...',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  subtitle: _period == 'custom' && _customRange != null
                      ? Text(_periodLabel, style: const TextStyle(fontSize: 12))
                      : const Text('Tentukan tanggal mulai dan selesai'),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF2563EB),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickCustomDateRange();
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodTile(BuildContext ctx, String label, String key) {
    final isSelected = _period == key;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        label,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
          color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF1E293B),
        ),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2563EB))
          : null,
      onTap: () {
        Navigator.pop(ctx);
        setState(() => _period = key);
        _load();
      },
    );
  }

  // ── Tambah biaya operasional (hanya untuk owner) ───────────────────────────
  Future<void> _promptAddExpense() async {
    if (!_isOwner) return;
    final namaCtrl = TextEditingController();
    final jumlahCtrl = TextEditingController();
    final ketCtrl = TextEditingController();
    String kategori = 'Operasional';
    bool isSaving = false;
    String? submitError;

    final categories = [
      'Operasional',
      'Listrik',
      'Transportasi / Kulakan',
      'Plastik / Kantong',
      'Gaji Karyawan',
      'Sewa Tempat',
      'Air & Kebersihan',
      'Lainnya',
    ];

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => ManagedDialogControllers(
        controllers: [namaCtrl, jumlahCtrl, ketCtrl],
        builder: (dlgCtx) => StatefulBuilder(
          builder: (dlgCtx, setS) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.add_circle_outline_rounded, color: Color(0xFFF97316)),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Catat Biaya Operasional',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (submitError != null) ...[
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
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: namaCtrl,
                  enabled: !isSaving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Biaya *',
                    hintText: 'Misal: Listrik, Plastik Kresek, Air',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: kategori,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Kategori Biaya',
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                  items: categories
                      .map(
                        (c) => DropdownMenuItem(
                          value: c,
                          child: Text(
                            c,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: isSaving
                      ? null
                      : (v) => setS(() => kategori = v ?? 'Operasional'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: jumlahCtrl,
                  enabled: !isSaving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Nominal Biaya (Rp) *',
                    prefixText: 'Rp ',
                    prefixIcon: Icon(Icons.payments_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ketCtrl,
                  enabled: !isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Tambahan (opsional)',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dlgCtx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF97316),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      final nama = namaCtrl.text.trim();
                      final jml =
                          double.tryParse(jumlahCtrl.text.trim()) ?? 0.0;
                      if (nama.isEmpty || jml <= 0) {
                        setS(
                          () => submitError =
                              'Nama biaya dan nominal harus diisi dengan benar!',
                        );
                        return;
                      }
                      setS(() {
                        isSaving = true;
                        submitError = null;
                      });
                      try {
                        final finalKet = [
                          if (kategori != 'Operasional')
                            'Kategori: $kategori',
                          if (ketCtrl.text.trim().isNotEmpty)
                            ketCtrl.text.trim(),
                        ].join(' · ');

                        await _exp.add(
                          ExpenseModel(
                            id: '',
                            namaPengeluaran: nama,
                            jumlah: jml,
                            keterangan: finalKet.isEmpty ? null : finalKet,
                            tanggal: WibTime.nowUtc(),
                          ),
                        );
                        if (!dlgCtx.mounted) return;
                        Navigator.pop(dlgCtx, true);
                      } catch (e) {
                        if (!dlgCtx.mounted) return;
                        setS(() {
                          isSaving = false;
                          submitError =
                              'Gagal mencatat biaya: ${e.toString().replaceFirst('Exception: ', '')}';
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
                  : const Text('Simpan Biaya'),
            ),
          ],
        ),
      ),
      ),
    );

    if (ok == true && mounted) {
      AppTheme.showSnackBar(context, 
        const SnackBar(
          content: Text('Biaya operasional berhasil dicatat.'),
          backgroundColor: AppTheme.success,
        ),
      );
      _load();
    }
  }

  Future<void> _deleteExpense(ExpenseModel expense) async {
    if (!_isOwner) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hapus Biaya Operasional?'),
        content: Text(
          'Hapus "${expense.namaPengeluaran}" sebesar ${_fmt.format(expense.jumlah)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _exp.delete(expense.id);
      _load();
    } catch (e) {
      if (!mounted) return;
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text('Gagal hapus: $e'),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            color: const Color(0xFF1E293B),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            _isOwner
                ? 'Laporan Penjualan & Keuangan'
                : 'Ringkasan Penjualan Saya',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 22),
              color: const Color(0xFF1E293B),
              tooltip: 'Refresh Data',
            ),
          ],
          bottom: _isOwner
              ? TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.center,
                  labelColor: const Color(0xFF2563EB),
                  unselectedLabelColor: const Color(0xFF64748B),
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                  indicatorColor: const Color(0xFF2563EB),
                  indicatorWeight: 3,
                  tabs: [
                    const Tab(text: 'Ringkasan Laba'),
                    Tab(text: 'Penjualan ($_jumlahTransaksi)'),
                    Tab(text: 'Biaya Usaha (${_expenseList.length})'),
                  ],
                )
              : null,
        ),
        // FAB Catat Biaya HANYA untuk Owner
        floatingActionButton: _isOwner && !_loading
            ? FloatingActionButton.extended(
                onPressed: _promptAddExpense,
                backgroundColor: const Color(0xFFF97316),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text(
                  'Catat Biaya Usaha',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              )
            : null,
        body: Column(
          children: [
            // ── Sticky Header: Filter Tanggal & Status Role (Statis saat loading) ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                children: [
                  _buildPeriodButton(),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _isOwner
                                ? const Color(0xFFEFF6FF)
                                : const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isOwner
                                  ? const Color(0xFF93C5FD)
                                  : const Color(0xFF86EFAC),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isOwner
                                    ? Icons.admin_panel_settings_rounded
                                    : Icons.person_rounded,
                                size: 13,
                                color: _isOwner
                                    ? const Color(0xFF1D4ED8)
                                    : const Color(0xFF16A34A),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _isOwner
                                      ? 'Akses Owner — Kelola Biaya & Laporan'
                                      : 'Akses Kasir — Ringkasan Penjualan Pribadi',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: _isOwner
                                        ? const Color(0xFF1D4ED8)
                                        : const Color(0xFF16A34A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),

            // ── Content Area ─────────────────────────────────────────────
            Expanded(
              child: _loading
                  ? _buildLoadingContent()
                  : _isOwner
                      ? TabBarView(
                          controller: _tabController,
                          children: [
                            _buildOverviewTab(),
                            _buildSalesTab(),
                            _buildExpensesTab(),
                          ],
                        )
                      : _buildCashierSummaryAndSalesView(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingContent() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Container(
          height: 144,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF1F5F9)),
          ),
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Color(0xFF2563EB)),
                SizedBox(height: 12),
                Text(
                  'Memuat ringkasan data...',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 88,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                height: 88,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Tampilan khusus Kasir: hanya ringkasan penjualan pribadi dan daftar
  /// transaksi miliknya sendiri (tanpa omzet toko, laba, modal/HPP, atau biaya).
  Widget _buildCashierSummaryAndSalesView() {
    final bottomPad = 24.0 + MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF2563EB),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Total Penjualan Saya',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _fmt.format(_totalPenjualan),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Periode: $_periodLabel · Khusus transaksi kasir aktif',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _miniKpiCard(
                  icon: Icons.receipt_long_rounded,
                  color: const Color(0xFF2563EB),
                  bgColor: const Color(0xFFEFF6FF),
                  title: 'Transaksi Saya',
                  value: '$_jumlahTransaksi',
                  subtitle: 'transaksi selesai',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _miniKpiCard(
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFF10B981),
                  bgColor: const Color(0xFFECFDF5),
                  title: 'Item Terjual',
                  value: '$_totalItemTerjual',
                  subtitle: 'total unit barang',
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _sectionHeader(
            'Riwayat Transaksi Saya',
            subtitle: '$_jumlahTransaksi transaksi selesai',
          ),
          const SizedBox(height: 10),
          if (_txList.isEmpty)
            _emptyState(
              icon: Icons.receipt_long_outlined,
              text: 'Belum ada transaksi Anda\npada periode $_periodLabel',
            )
          else
            ..._txList.map(_txItem),
        ],
      ),
    );
  }

  // ── TAB 1: Ringkasan & Laba Bersih ─────────────────────────────────────────
  Widget _buildOverviewTab() {
    final bottomPad = 90.0 + MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF2563EB),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
        children: [
          // KARTU BESAR LABA BERSIH
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _labaBersih >= 0
                    ? [const Color(0xFF2563EB), const Color(0xFF1D4ED8)]
                    : [const Color(0xFFDC2626), const Color(0xFFB91C1C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color:
                      (_labaBersih >= 0
                              ? const Color(0xFF2563EB)
                              : const Color(0xFFDC2626))
                          .withValues(alpha: 0.25),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _labaBersih >= 0
                                  ? Icons.account_balance_wallet_rounded
                                  : Icons.trending_down_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Flexible(
                            child: Text(
                              'Untung / Laba Bersih',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _labaBersih >= 0 ? 'Surplus Untung' : 'Defisit / Rugi',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _fmt.format(_labaBersih),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Rumus: Laba Kotor Penjualan − Total Biaya Operasional',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // 4 Kartu Breakdown Finansial
          _sectionHeader('📊 Rincian Komponen Keuangan'),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: _miniKpiCard(
                  title: 'Total Penjualan',
                  value: _fmt.format(_totalPenjualan),
                  subtitle: '$_jumlahTransaksi transaksi',
                  color: const Color(0xFF10B981),
                  bgColor: const Color(0xFFECFDF5),
                  icon: Icons.payments_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _miniKpiCard(
                  title: 'Total Modal (HPP)',
                  value: _fmt.format(_totalModal),
                  subtitle: 'Harga beli kulakan',
                  color: const Color(0xFF8B5CF6),
                  bgColor: const Color(0xFFF5F3FF),
                  icon: Icons.inventory_2_rounded,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _miniKpiCard(
                  title: 'Laba Kotor',
                  value: _fmt.format(_labaKotor),
                  subtitle: 'Penjualan − Modal',
                  color: const Color(0xFF2563EB),
                  bgColor: const Color(0xFFEFF6FF),
                  icon: Icons.trending_up_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _miniKpiCard(
                  title: 'Biaya Operasional',
                  value: _fmt.format(_totalBiaya),
                  subtitle: '${_expenseList.length} pengeluaran',
                  color: const Color(0xFFF97316),
                  bgColor: const Color(0xFFFFF7ED),
                  icon: Icons.receipt_long_rounded,
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // Produk Terlaris
          if (_topProducts.isNotEmpty) ...[
            _sectionHeader(
              '🏆 Produk Terlaris',
              subtitle: 'Berdasarkan jumlah barang terjual',
            ),
            const SizedBox(height: 10),
            ..._buildTopProducts(),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  // ── TAB 2: Penjualan & Riwayat Transaksi ────────────────────────────────────
  Widget _buildSalesTab() {
    final bottomPad = 90.0 + MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF2563EB),
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
        itemCount: _txList.isEmpty ? 2 : _txList.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: _sectionHeader(
                      'Daftar Transaksi Penjualan',
                      subtitle: '$_jumlahTransaksi transaksi selesai',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Total: ${_fmt.format(_totalPenjualan)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF10B981),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          if (_txList.isEmpty) {
            return _emptyState(
              icon: Icons.receipt_long_outlined,
              text: 'Belum ada transaksi penjualan\npada periode $_periodLabel',
            );
          }
          return _txItem(_txList[index - 1]);
        },
      ),
    );
  }

  // ── TAB 3: Biaya Operasional (Biaya Usaha) ──────────────────────────────────
  Widget _buildExpensesTab() {
    final bottomPad = 90.0 + MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF2563EB),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
        children: [
          // Banner Penjelasan Biaya Operasional
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFED7AA)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: Color(0xFFF97316),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tentang Biaya Operasional Usaha',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isOwner
                            ? 'Biaya operasional (listrik, kantong, gaji, sewa, dll.) langsung memotong Laba Kotor untuk menghitung Laba Bersih riil toko Anda.'
                            : 'Kasir hanya dapat melihat rincian biaya operasional toko. Pencatatan dan perubahan biaya hanya dapat dilakukan oleh Owner.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: _sectionHeader(
                  'Rincian Biaya Usaha',
                  subtitle:
                      '${_expenseList.length} biaya dicatat pada periode ini',
                ),
              ),
              if (_isOwner) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: _promptAddExpense,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Tambah Biaya'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 10),

          // Total Card Biaya
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Total Pengeluaran Operasional',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _fmt.format(_totalBiaya),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFDC2626),
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          if (_expenseList.isEmpty)
            _emptyState(
              icon: Icons.money_off_rounded,
              text:
                  'Belum ada catatan biaya operasional\npada periode $_periodLabel',
            )
          else
            ..._expenseList.map((exp) => _expenseItem(exp)),
        ],
      ),
    );
  }

  // ── Widgets & Components ───────────────────────────────────────────────────

  Widget _buildPeriodButton() {
    return GestureDetector(
      onTap: _showPeriodPicker,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.1),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.calendar_today_rounded,
              size: 16,
              color: Color(0xFF2563EB),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _periodLabel,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, {String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1E293B),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
          ),
        ],
      ],
    );
  }

  Widget _miniKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required Color bgColor,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _expenseItem(ExpenseModel exp) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7ED),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.receipt_long_rounded,
            color: Color(0xFFF97316),
            size: 18,
          ),
        ),
        title: Text(
          exp.namaPengeluaran,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: Color(0xFF1E293B),
          ),
        ),
        subtitle: Text(
          '${_dateTimeFmt.format(exp.tanggal)}${exp.keterangan != null ? " · ${exp.keterangan}" : ""}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '- ${_fmt.format(exp.jumlah)}',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: Color(0xFFDC2626),
              ),
            ),
            if (_isOwner) ...[
              const SizedBox(width: 4),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: Color(0xFFCBD5E1),
                ),
                tooltip: 'Hapus Biaya',
                onPressed: () => _deleteExpense(exp),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTopProducts() {
    final sorted = _topProducts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top5 = sorted.take(5).toList();
    final maxQty = top5.isNotEmpty ? top5.first.value : 1;

    return top5.asMap().entries.map((entry) {
      final i = entry.key;
      final e = entry.value;
      final pct = maxQty == 0 ? 0.0 : e.value / maxQty;
      final colors = [
        const Color(0xFF2563EB),
        const Color(0xFF10B981),
        const Color(0xFFF97316),
        const Color(0xFF8B5CF6),
        const Color(0xFFEC4899),
      ];
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFF1F5F9)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: colors[i % colors.length].withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: colors[i % colors.length],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    e.key,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${e.value} terjual',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct.toDouble(),
                minHeight: 5,
                backgroundColor: const Color(0xFFF1F5F9),
                valueColor: AlwaysStoppedAnimation<Color>(
                  colors[i % colors.length],
                ),
              ),
            ),
          ],
        ),
      );
    }).toList();
  }

  Widget _txItem(TransactionModel t) {
    final isQris = t.metodePembayaran.toLowerCase().contains('qris');
    final isTransfer = t.metodePembayaran.toLowerCase().contains('transfer');
    Color methodColor = const Color(0xFF2563EB);
    if (isQris) methodColor = const Color(0xFFE11D48);
    if (isTransfer) methodColor = const Color(0xFF8B5CF6);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.receipt_rounded,
            color: Color(0xFF2563EB),
            size: 20,
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                t.formattedInvoiceNo,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: Color(0xFF1E293B),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: methodColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                t.metodePembayaran,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: methodColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          '${_dateTimeFmt.format(t.createdAt)}${t.cashierName != null ? " · ${t.cashierName}" : ""}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
        trailing: Text(
          _fmt.format(t.total),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: Color(0xFF10B981),
          ),
        ),
      ),
    );
  }

  Widget _emptyState({required IconData icon, required String text}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 44, color: const Color(0xFFCBD5E1)),
          const SizedBox(height: 10),
          Text(
            text,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
