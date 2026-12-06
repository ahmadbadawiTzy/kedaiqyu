import 'dart:async';

import '../widgets/app_logo.dart';
import '../config/app_config.dart';
import '../models/app_models.dart';
import '../screens/notifications_screen.dart';
import '../screens/product_screens.dart';
import '../screens/report_screens.dart';
import '../screens/settings_screens.dart';
import '../screens/transaction_screens.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import '../services/offline_and_expense_service.dart';
import '../services/transaction_service.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final AuthService _authService = AuthService();
  String? _role;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_role != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map && args['role'] != null) {
      setState(() => _role = args['role'].toString());
    } else {
      _resolveRole();
    }
  }

  Future<void> _resolveRole() async {
    try {
      final role = await _authService.getCurrentUserRole();
      if (!mounted) return;
      setState(() => _role = role);
    } catch (_) {
      if (!mounted) return;
      setState(() => _role = 'cashier');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_role == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _role == 'owner'
        ? const OwnerDashboardScreen()
        : const CashierDashboardScreen();
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class OwnerDashboardScreen extends StatefulWidget {
  const OwnerDashboardScreen({super.key});

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  final AuthService _authService = AuthService();
  final TransactionService _txService = TransactionService();
  final ExpenseService _expenseService = ExpenseService();

  final currencyFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  int _currentNavIndex = 0;
  late Future<Map<String, dynamic>> _businessFuture;
  Map<String, dynamic> _stats = {
    'total_omset': 0.0,
    'total_transaksi': 0,
    'total_item_terjual': 0,
  };
  double _todayGrossProfit = 0;
  double _todayExpenses = 0;
  List<double> _weeklySales = [0, 0, 0, 0, 0, 0, 0];
  List<String> _weeklyLabels = [];
  String? _statsError;

  @override
  void initState() {
    super.initState();
    if (_authService.currentUser == null) {
      _businessFuture = Future.value({
        'nama_usaha': 'KedaiQyu',
        'nama_user': 'Owner',
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/login');
      });
      return;
    }
    _businessFuture = _authService.getCurrentBusinessData();
    _loadStats();
  }

  Future<void> _refresh() async {
    if (!mounted || _authService.currentUser == null) return;
    setState(() {
      _businessFuture = _authService.getCurrentBusinessData();
    });
    await _loadStats();
  }

  Future<void> _loadStats() async {
    unawaited(NotificationService().refreshUnreadCount());
    try {
      final nowUtc = WibTime.nowUtc();
      final startToday = WibTime.startOfDayUtc(nowUtc);
      final endToday = WibTime.endOfDayUtc(nowUtc);
      final startWeek = startToday.subtract(const Duration(days: 6));

      final results = await Future.wait<dynamic>([
        _txService.getTodayStats(),
        _expenseService.getExpenses(start: startToday, end: endToday),
        _txService.getTransactions(start: startWeek, end: endToday),
      ]);

      final stats = results[0] as Map<String, dynamic>;
      final expenses = results[1] as List<ExpenseModel>;
      final weekTxs = results[2] as List<TransactionModel>;

      final txsToday = weekTxs
          .where(
            (e) =>
                e.status == 'berhasil' &&
                !e.createdAt.isBefore(startToday) &&
                !e.createdAt.isAfter(endToday),
          )
          .toList();

      final missingIds = txsToday
          .where((t) => t.items.isEmpty)
          .map((t) => t.id)
          .toList();
      final itemsByTxId = missingIds.isNotEmpty
          ? await _txService.getTransactionItemsBatch(missingIds)
          : const <String, List<TransactionItem>>{};

      double gross = 0;
      for (final t in txsToday) {
        final items = t.items.isNotEmpty ? t.items : (itemsByTxId[t.id] ?? []);
        for (final it in items) {
          gross += it.keuntungan;
        }
      }

      double expTotal = 0;
      for (final e in expenses) {
        expTotal += e.jumlah;
      }

      // Hitung penjualan 7 hari terakhir berdasarkan batas hari WIB.
      final weekTotals = List<double>.filled(7, 0.0);
      final weekDays = <String>[];

      for (int i = 0; i < 7; i++) {
        final dayStart = startWeek.add(Duration(days: i));
        final dayEnd = dayStart.add(const Duration(days: 1));
        final wibDay = WibTime.toWib(dayStart);
        weekDays.add('${wibDay.day}/${wibDay.month}');
        for (final t in weekTxs) {
          if (t.createdAt.isAfter(dayStart) && t.createdAt.isBefore(dayEnd)) {
            weekTotals[i] += t.total;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _stats = stats;
        _todayGrossProfit = gross;
        _todayExpenses = expTotal;
        _weeklySales = weekTotals;
        _weeklyLabels = weekDays;
        _statsError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statsError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _onBottomNavTapped(int index) {
    if (index == _currentNavIndex) return;
    setState(() => _currentNavIndex = index);

    if (index == 1) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ProductScreen(isOwner: true)),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 2) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CashierScreen()),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 3) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ReportScreen()),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 4) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen(isOwner: true)),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final netProfit = _todayGrossProfit - _todayExpenses;
    final nowWib = WibTime.toWib(WibTime.nowUtc());
    final dateString = DateFormat('d MMM yyyy', 'id_ID').format(nowWib);

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          titleSpacing: 20,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const AppLogo(size: 26),
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'KedaiQyu',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ],
          ),
          actions: const [_NotificationBellButton(isOwner: true)],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _businessFuture,
          builder: (context, snapshot) {
            final data =
                snapshot.data ??
                {'nama_usaha': 'KedaiQyu', 'nama_user': 'Owner'};
            final ownerName = data['nama_user'] ?? 'Owner';

            return RefreshIndicator(
              onRefresh: _refresh,
              color: const Color(0xFF2563EB),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_statsError != null)
                      _StatsErrorBanner(message: _statsError!),
                    // Welcome Banner with cute storefront illustration
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0xFFF1F5F9)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Halo, $ownerName 👋',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Selamat datang di KedaiQyu',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 64,
                            height: 64,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '🏬',
                                  style: TextStyle(fontSize: 34),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // 4 Quick Actions in a Row (Produk, Stok, Transaksi, Laporan)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _QuickActionItem(
                            icon: Icons.inventory_2_rounded,
                            bgColor: const Color(0xFFEFF6FF),
                            iconColor: const Color(0xFF2563EB),
                            label: 'Produk',
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const ProductScreen(isOwner: true),
                              ),
                            ).then((_) => _refresh()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _QuickActionItem(
                            icon: Icons.all_inbox_rounded,
                            bgColor: const Color(0xFFECFDF5),
                            iconColor: const Color(0xFF10B981),
                            label: 'Stok',
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const StockScreen(),
                              ),
                            ).then((_) => _refresh()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _QuickActionItem(
                            icon: Icons.shopping_cart_rounded,
                            bgColor: const Color(0xFFFEE2E2),
                            iconColor: const Color(0xFFEF4444),
                            label: 'Transaksi',
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const CashierScreen(),
                              ),
                            ).then((_) => _refresh()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _QuickActionItem(
                            icon: Icons.bar_chart_rounded,
                            bgColor: const Color(0xFFF3E8FF),
                            iconColor: const Color(0xFF8B5CF6),
                            label: 'Laporan',
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ReportScreen(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 26),

                    // Section "Ringkasan Hari Ini" with Date badge
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Ringkasan Hari Ini',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          dateString,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // 3 Cards: Penjualan, Transaksi, Laba Bersih
                    Row(
                      children: [
                        Expanded(
                          child: _SummaryCard(
                            bgColor: const Color(0xFFF0FDF4),
                            iconBg: const Color(0xFF10B981),
                            icon: Icons.attach_money_rounded,
                            title: 'Penjualan',
                            value: currencyFormat.format(
                              _stats['total_omset'] ?? 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _SummaryCard(
                            bgColor: const Color(0xFFF5F3FF),
                            iconBg: const Color(0xFF8B5CF6),
                            icon: Icons.shopping_cart_rounded,
                            title: 'Transaksi',
                            value: '${_stats['total_transaksi'] ?? 0}',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _SummaryCard(
                            bgColor: const Color(0xFFFFF7ED),
                            iconBg: const Color(0xFFF97316),
                            icon: Icons.trending_up_rounded,
                            title: 'Laba Bersih',
                            value: currencyFormat.format(
                              netProfit > 0 ? netProfit : 0,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 26),

                    // Section "Penjualan 7 Hari Terakhir" Bar Chart
                    const Text(
                      'Penjualan 7 Hari Terakhir',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),

                    const SizedBox(height: 14),

                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 20,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFF1F5F9),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF64748B)
                                .withValues(alpha: 0.04),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: _BarChartWidget(
                        values: _weeklySales,
                        labels: _weeklyLabels.isEmpty
                            ? List<String>.filled(7, '')
                            : _weeklyLabels,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Quick links to other owner features
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const CashierManagementScreen(),
                              ),
                            ),
                            icon: const Icon(
                              Icons.people_alt_outlined,
                              size: 18,
                            ),
                            label: const Text(
                              'Kelola Kasir',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const ReportScreen(initialTab: 2),
                              ),
                            ).then((_) => _refresh()),
                            icon: const Icon(Icons.receipt_outlined, size: 18),
                            label: const Text(
                              'Biaya Usaha',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            );
          },
        ),

        // Bottom Navigation Bar with 5 tabs
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
            ),
          ),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.textScalerOf(context).clamp(
                maxScaleFactor: 1.15,
              ),
            ),
            child: BottomNavigationBar(
              currentIndex: _currentNavIndex,
              onTap: _onBottomNavTapped,
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.white,
              selectedItemColor: const Color(0xFF2563EB),
              unselectedItemColor: const Color(0xFF94A3B8),
              selectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: 11,
              ),
              elevation: 0,
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.home_filled),
                  label: 'Beranda',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.inventory_2_outlined),
                  label: 'Produk',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.shopping_cart_outlined),
                  label: 'Transaksi',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.bar_chart_rounded),
                  label: 'Laporan',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.person_outline_rounded),
                  label: 'Akun',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickActionItem extends StatelessWidget {
  final IconData icon;
  final Color bgColor;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  const _QuickActionItem({
    required this.icon,
    required this.bgColor,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 360;
    final boxSize = isCompact ? 56.0 : 64.0;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          Container(
            width: boxSize,
            height: boxSize,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(isCompact ? 16 : 20),
            ),
            child: Icon(icon, color: iconColor, size: isCompact ? 26 : 30),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final Color bgColor;
  final Color iconBg;
  final IconData icon;
  final String title;
  final String value;

  const _SummaryCard({
    required this.bgColor,
    required this.iconBg,
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 14),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarChartWidget extends StatelessWidget {
  final List<double> values;
  final List<String> labels;

  const _BarChartWidget({required this.values, required this.labels});

  @override
  Widget build(BuildContext context) {
    final maxVal = values.fold<double>(
      1.0,
      (prev, elem) => elem > prev ? elem : prev,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(values.length, (index) {
        final v = values[index];
        final ratio = (v / maxVal).clamp(0.12, 1.0);
        final isLast = index == values.length - 1;
        final label = index < labels.length ? labels[index] : '';

        return Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 100,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 22,
                    height: 90 * ratio,
                    decoration: BoxDecoration(
                      color: isLast
                          ? const Color(0xFF2563EB)
                          : const Color(0xFFBFDBFE),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class CashierDashboardScreen extends StatefulWidget {
  const CashierDashboardScreen({super.key});

  @override
  State<CashierDashboardScreen> createState() => _CashierDashboardScreenState();
}

class _CashierDashboardScreenState extends State<CashierDashboardScreen> {
  final AuthService _authService = AuthService();
  final TransactionService _txService = TransactionService();
  final currencyFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  int _currentNavIndex = 0;
  late Future<Map<String, dynamic>> _businessFuture;
  Map<String, dynamic> _stats = {'total_omset': 0.0, 'total_transaksi': 0};
  String? _statsError;

  @override
  void initState() {
    super.initState();
    if (_authService.currentUser == null) {
      _businessFuture = Future.value({
        'nama_usaha': 'KedaiQyu',
        'nama_user': 'Kasir',
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/login');
      });
      return;
    }
    _businessFuture = _authService.getCurrentBusinessData();
    _loadStats();
  }

  Future<void> _refresh() async {
    if (!mounted || _authService.currentUser == null) return;
    final synced = await _txService.syncPendingTransactions();
    if (synced > 0 && mounted) {
      AppTheme.showSnackBar(context, 
        SnackBar(
          content: Text(
            '$synced transaksi offline berhasil disinkronkan ke server!',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
    if (!mounted || _authService.currentUser == null) return;
    setState(() {
      _businessFuture = _authService.getCurrentBusinessData();
    });
    await _loadStats();
  }

  Future<void> _loadStats() async {
    unawaited(NotificationService().refreshUnreadCount());
    try {
      final stats = await _txService.getTodayStats();
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _statsError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statsError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _onBottomNavTapped(int index) {
    if (index == _currentNavIndex) return;
    setState(() => _currentNavIndex = index);

    if (index == 1) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CashierScreen()),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 2) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const TransactionHistoryScreen(isOwner: false),
        ),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 3) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ReportScreen()),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
    } else if (index == 4) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen(isOwner: false)),
      ).then((_) {
        setState(() => _currentNavIndex = 0);
        _refresh();
      });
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
          titleSpacing: 20,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const AppLogo(size: 26),
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'KedaiQyu',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ],
          ),
          actions: const [_NotificationBellButton(isOwner: false)],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _businessFuture,
          builder: (context, snapshot) {
            final data =
                snapshot.data ??
                {'nama_usaha': 'KedaiQyu', 'nama_user': 'Kasir'};
            final cashierName = data['nama_user'] ?? 'Kasir';
            final isCompact = MediaQuery.sizeOf(context).width < 360;

            return RefreshIndicator(
              onRefresh: _refresh,
              color: const Color(0xFF2563EB),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_statsError != null)
                      _StatsErrorBanner(message: _statsError!),
                    // Welcome Banner with cute cash register graphic
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0xFFF1F5F9)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Halo, $cashierName 👋',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Siap melayani transaksi hari ini?',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 64,
                            height: 64,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE9FE),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '📟',
                                  style: TextStyle(fontSize: 34),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Big Hero Action Card: Transaksi (POS)
                    InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CashierScreen(),
                        ),
                      ).then((_) => _refresh()),
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 22,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2563EB), Color(0xFF3B82F6)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(22),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.28),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Icon(
                                Icons.point_of_sale_rounded,
                                color: Colors.white,
                                size: 30,
                              ),
                            ),
                            const SizedBox(width: 16),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Transaksi (POS)',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Mulai layani pembeli',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.arrow_forward_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 2 Square Action Cards: Cek Produk & Riwayat Transaksi
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Cek Produk
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const ProductScreen(isOwner: false),
                                ),
                              ).then((_) => _refresh()),
                              borderRadius: BorderRadius.circular(22),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 125,
                                ),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFDE68A),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.inventory_2_rounded,
                                        color: Color(0xFFD97706),
                                        size: 26,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Cek Produk',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),

                          // Riwayat Transaksi
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const TransactionHistoryScreen(
                                        isOwner: false,
                                      ),
                                ),
                              ).then((_) => _refresh()),
                              borderRadius: BorderRadius.circular(22),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 125,
                                ),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFCE7F3),
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFBCFE8),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.history_rounded,
                                        color: Color(0xFFDB2777),
                                        size: 26,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Riwayat Transaksi',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Laporan Penjualan & Keuangan untuk Kasir
                    InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ReportScreen()),
                      ).then((_) => _refresh()),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.analytics_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ringkasan Penjualan Saya',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Pantau transaksi & penjualan pribadi Anda',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: Color(0xFF2563EB),
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 26),

                    // Section "Informasi Hari Ini"
                    const Text(
                      'Informasi Hari Ini',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),

                    const SizedBox(height: 14),

                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(isCompact ? 14 : 18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFF1F5F9),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF64748B)
                                .withValues(alpha: 0.04),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            // Total Transaksi
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: isCompact ? 36 : 44,
                                    height: isCompact ? 36 : 44,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.shopping_cart_rounded,
                                      color: const Color(0xFF2563EB),
                                      size: isCompact ? 18 : 22,
                                    ),
                                  ),
                                  SizedBox(width: isCompact ? 8 : 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Text(
                                          'Transaksi Saya',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            '${_stats['total_transaksi'] ?? 0}',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF1E293B),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            Container(
                              width: 1,
                              color: const Color(0xFFF1F5F9),
                              margin: EdgeInsets.symmetric(
                                horizontal: isCompact ? 6 : 8,
                              ),
                            ),

                            // Total Penjualan Pribadi
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: isCompact ? 36 : 44,
                                    height: isCompact ? 36 : 44,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFECFDF5),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.payments_rounded,
                                      color: const Color(0xFF10B981),
                                      size: isCompact ? 18 : 22,
                                    ),
                                  ),
                                  SizedBox(width: isCompact ? 8 : 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Text(
                                          'Penjualan Saya',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            currencyFormat.format(
                                              _stats['total_omset'] ?? 0,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF1E293B),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            );
          },
        ),

        // Bottom Navigation Bar with 5 tabs
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
            ),
          ),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.textScalerOf(context).clamp(
                maxScaleFactor: 1.15,
              ),
            ),
            child: BottomNavigationBar(
              currentIndex: _currentNavIndex,
              onTap: _onBottomNavTapped,
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.white,
              selectedItemColor: const Color(0xFF2563EB),
              unselectedItemColor: const Color(0xFF94A3B8),
              selectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: 11,
              ),
              elevation: 0,
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.home_filled),
                  label: 'Beranda',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.shopping_cart_outlined),
                  label: 'Transaksi',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.history_rounded),
                  label: 'Riwayat',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.bar_chart_rounded),
                  label: 'Laporan',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.person_outline_rounded),
                  label: 'Akun',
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

/// Banner kegagalan memuat statistik. Ditampilkan agar dashboard tidak
/// menyajikan angka nol seolah-olah data valid saat server gagal.
class _StatsErrorBanner extends StatelessWidget {
  final String message;
  const _StatsErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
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
        ],
      ),
    );
  }
}

class _NotificationBellButton extends StatelessWidget {
  final bool isOwner;
  const _NotificationBellButton({required this.isOwner});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationService.unreadCountNotifier,
      builder: (context, unreadCount, _) {
        return Container(
          margin: const EdgeInsets.only(right: 16),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded, size: 22),
                color: const Color(0xFF1E293B),
                tooltip: 'Notifikasi',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => NotificationsScreen(isOwner: isOwner),
                    ),
                  ).then((_) {
                    NotificationService().refreshUnreadCount();
                  });
                },
              ),
              if (unreadCount > 0)
                Positioned(
                  top: 4,
                  right: 4,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 16,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.error,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.2),
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

