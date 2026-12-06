import '../config/app_config.dart';
import '../widgets/app_logo.dart';
import '../services/auth_service.dart';
import '../services/offline_and_expense_service.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SplashScreen extends StatefulWidget {
  final String? targetRoute;
  const SplashScreen({super.key, this.targetRoute});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  final _auth = AuthService();
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<double> _scaleAnim;

  bool _isCheckingSession = true;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );

    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);

    _scaleAnim = Tween<double>(begin: 0.94, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );

    _animController.forward();
    _checkAuth();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _checkAuth() async {
    await Future.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;

    final session = Supabase.instance.client.auth.currentSession;
    if (session != null) {
      try {
        final businessId = await _auth.getCurrentBusinessId();
        if (!mounted) return;
        if (businessId == null) {
          Navigator.pushReplacementNamed(context, '/join-store');
          return;
        }
        final role = await _auth.getCurrentUserRole(businessId: businessId);
        if (!mounted) return;
        final destination =
            (widget.targetRoute != null &&
                widget.targetRoute != '/' &&
                widget.targetRoute != '/splash' &&
                widget.targetRoute != '/login')
            ? widget.targetRoute!
            : '/dashboard';

        Navigator.pushReplacementNamed(
          context,
          destination,
          arguments: {'role': role},
        );
        return;
      } catch (_) {
        // Sesi tidak valid / expired, tampilkan halaman pengenalan sebelum login
      }
    }

    if (mounted) {
      setState(() {
        _isCheckingSession = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: DefaultTextStyle.merge(
            style: const TextStyle(decoration: TextDecoration.none),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 380;
                final horizontalPadding = isCompact ? 16.0 : 24.0;
                final minContentHeight = (constraints.maxHeight - 40).clamp(
                  0.0,
                  double.infinity,
                );

                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minContentHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: FadeTransition(
                          opacity: _fadeAnim,
                          child: ScaleTransition(
                            scale: _scaleAnim,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildHeader(isCompact),
                                const SizedBox(height: 24),
                                _buildAboutCard(isCompact),
                                const SizedBox(height: 24),
                                _buildActionSection(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isCompact) {
    final logoSize = isCompact ? 80.0 : 92.0;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: const Color(0xFFE2E8F0).withValues(alpha: 0.7),
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: AppLogo(size: logoSize),
        ),
        const SizedBox(height: 16),
        Text(
          'KedaiQyu',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: isCompact ? 28 : 32,
            fontWeight: FontWeight.w800,
            color: AppTheme.darkNavy,
            letterSpacing: -0.6,
            height: 1.15,
            decoration: TextDecoration.none,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Aplikasi Kasir & Manajemen Toko Sembako',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: isCompact ? 13.5 : 14.5,
            color: AppTheme.secondary,
            fontWeight: FontWeight.w500,
            height: 1.4,
            decoration: TextDecoration.none,
          ),
        ),
      ],
    );
  }

  Widget _buildAboutCard(bool isCompact) {
    return Container(
      padding: EdgeInsets.all(isCompact ? 18 : 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE8EEF7), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppTheme.darkNavy.withValues(alpha: 0.045),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'Tentang Aplikasi',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
                letterSpacing: 0.1,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Kelola operasional toko sembako lebih cepat, rapi, dan terpantau dalam satu aplikasi untuk Owner dan Kasir.',
            style: TextStyle(
              fontSize: 13.5,
              color: Color(0xFF475569),
              fontWeight: FontWeight.w400,
              height: 1.5,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 18),
          Divider(height: 1, thickness: 1, color: const Color(0xFFF1F5F9)),
          const SizedBox(height: 18),
          const _FeatureRow(
            icon: Icons.point_of_sale_rounded,
            iconColor: Color(0xFF7C3AED),
            iconBgColor: Color(0xFFF3E8FF),
            title: 'Transaksi Kasir Cepat (POS)',
            description: 'Proses penjualan tunai maupun QRIS, hitung kembalian otomatis, dan cetak struk belanja.',
          ),
          const SizedBox(height: 16),
          const _FeatureRow(
            icon: Icons.inventory_2_rounded,
            iconColor: Color(0xFF2563EB),
            iconBgColor: Color(0xFFEFF6FF),
            title: 'Kelola Produk & Stok Sembako',
            description: 'Atur kategori barang, harga modal, harga jual, dan pantau stok.',
          ),
          const SizedBox(height: 16),
          const _FeatureRow(
            icon: Icons.bar_chart_rounded,
            iconColor: Color(0xFFEA580C),
            iconBgColor: Color(0xFFFFF7ED),
            title: 'Laporan Keuangan & Laba Bersih',
            description: 'Pantau omzet penjualan, biaya operasional toko, dan keuntungan bersih.',
          ),
        ],
      ),
    );
  }

  Widget _buildActionSection() {
    if (_isCheckingSession) {
      return Column(
        children: const [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              color: AppTheme.primary,
              strokeWidth: 2.5,
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Menyiapkan aplikasi...',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppTheme.secondary,
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 52),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          ),
          onPressed: () => Navigator.pushReplacementNamed(context, '/login'),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'Mulai Sekarang',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              SizedBox(width: 8),
              Icon(Icons.arrow_forward_rounded, size: 19),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.secondary,
            minimumSize: const Size(double.infinity, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
          ),
          onPressed: () =>
              Navigator.pushReplacementNamed(context, '/onboarding'),
          child: const Text(
            'Lihat Panduan Fitur Lengkap',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.secondary,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String description;

  const _FeatureRow({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconBgColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.darkNavy,
                  height: 1.3,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.secondary,
                  fontWeight: FontWeight.w400,
                  height: 1.45,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageCtrl = PageController();
  int _currentPage = 0;

  static const _pages = [
    _OnboardPage(
      icon: Icons.storefront_rounded,
      iconColor: Color(0xFF2563EB),
      iconBgColor: Color(0xFFDBEAFE),
      title: 'Selamat Datang di KedaiQyu!',
      subtitle: 'Aplikasi kasir & manajemen toko sembako yang mudah, cepat, dan lengkap.',
    ),
    _OnboardPage(
      icon: Icons.inventory_2_rounded,
      iconColor: Color(0xFF059669),
      iconBgColor: Color(0xFFD1FAE5),
      title: 'Kelola Produk dengan Mudah',
      subtitle: 'Tambah produk, atur stok, harga modal & harga jual. Lengkap dengan foto produk dan kategori.',
    ),
    _OnboardPage(
      icon: Icons.point_of_sale_rounded,
      iconColor: Color(0xFF7C3AED),
      iconBgColor: Color(0xFFEDE9FE),
      title: 'Transaksi Kasir Serba Praktis',
      subtitle: 'Kasir bisa langsung tap produk, isi keranjang, dan cetak struk. Semua tersimpan otomatis.',
    ),
    _OnboardPage(
      icon: Icons.bar_chart_rounded,
      iconColor: Color(0xFFEA580C),
      iconBgColor: Color(0xFFFFEDD5),
      title: 'Laporan Keuangan Setiap Saat',
      subtitle: 'Pantau penjualan, laba bersih, dan pengeluaran toko harian, mingguan, atau bulanan.',
    ),
  ];

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_currentPage < _pages.length - 1) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    } else {
      _finish();
    }
  }

  void _skip() => _finish();

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_done', true);
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, '/login');
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _currentPage == _pages.length - 1;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              // Skip button top-right
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 20, top: 12),
                  child: AnimatedOpacity(
                    opacity: isLast ? 0 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: TextButton(
                      onPressed: isLast ? null : _skip,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF94A3B8),
                      ),
                      child: const Text(
                        'Lewati',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Page content
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  onPageChanged: (i) => setState(() => _currentPage = i),
                  itemCount: _pages.length,
                  itemBuilder: (context, index) {
                    final p = _pages[index];
                    final isCompact = MediaQuery.sizeOf(context).width < 360;
                    return LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 24 : 36,
                          vertical: 16,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 32).clamp(
                              0,
                              double.infinity,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Icon circle
                              Container(
                                width: isCompact ? 116 : 140,
                                height: isCompact ? 116 : 140,
                                decoration: BoxDecoration(
                                  color: p.iconBgColor,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: index == 0
                                      ? AppLogo(size: isCompact ? 80 : 96)
                                      : Icon(
                                          p.icon,
                                          size: isCompact ? 54 : 64,
                                          color: p.iconColor,
                                        ),
                                ),
                              ),
                              SizedBox(height: isCompact ? 28 : 44),

                              // Title
                              Text(
                                p.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1E293B),
                                  height: 1.3,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Subtitle
                              Text(
                                p.subtitle,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  color: Color(0xFF64748B),
                                  height: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Dot indicators
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(_pages.length, (i) {
                    final active = i == _currentPage;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: active ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
              ),

              // Next / Mulai button
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _next,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          isLast ? 'Mulai Sekarang' : 'Selanjutnya',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        isLast
                            ? Icons.check_circle_outline_rounded
                            : Icons.arrow_forward_rounded,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardPage {
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String subtitle;

  const _OnboardPage({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
  });
}

// ═════════════════════════════════════════════════════════════════════════════

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Store Icon Illustration Badge with sparkles
                    Center(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.12),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const AppLogo(size: 96),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // App Title & Tagline
                    const Text(
                      'KedaiQyu',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Aplikasi Kasir & Manajemen Toko Sembako',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Card: Login Owner
                    _RoleCard(
                      iconEmojiOrWidget: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.workspace_premium_rounded,
                          color: Color(0xFFF59E0B),
                          size: 28,
                        ),
                      ),
                      title: 'Login Owner',
                      description: 'Kelola produk, stok, laporan, keuntungan, dan pengaturan usaha.',
                      buttonColor: const Color(0xFFF97316),
                      buttonText: 'Masuk sebagai Owner',
                      onTap: () => Navigator.pushNamed(context, '/login/owner'),
                    ),

                    const SizedBox(height: 18),

                    // Card: Login Kasir
                    _RoleCard(
                      iconEmojiOrWidget: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3E8FF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.point_of_sale_rounded,
                          color: Color(0xFF7C3AED),
                          size: 26,
                        ),
                      ),
                      title: 'Login Kasir',
                      description: 'Fokus transaksi penjualan, cek produk, dan riwayat transaksi.',
                      buttonColor: const Color(0xFF7C3AED),
                      buttonText: 'Masuk sebagai Kasir',
                      onTap: () =>
                          Navigator.pushNamed(context, '/login/cashier'),
                    ),

                    const SizedBox(height: 36),

                    // Bottom Register prompt
                    const Text(
                      'Belum punya akun owner?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          side: const BorderSide(
                            color: Color(0xFF2563EB),
                            width: 1.4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 10,
                          ),
                        ),
                        onPressed: () =>
                            Navigator.pushNamed(context, '/register'),
                        child: const Text(
                          'Daftar Akun Owner',
                          style: TextStyle(
                            color: Color(0xFF2563EB),
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final Widget iconEmojiOrWidget;
  final String title;
  final String description;
  final Color buttonColor;
  final String buttonText;
  final VoidCallback onTap;

  const _RoleCard({
    required this.iconEmojiOrWidget,
    required this.title,
    required this.description,
    required this.buttonColor,
    required this.buttonText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF1F5F9), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF64748B).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              iconEmojiOrWidget,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: buttonColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 46),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    buttonText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class RoleLoginScreen extends StatefulWidget {
  final String expectedRole; // 'owner' | 'cashier'
  const RoleLoginScreen({super.key, required this.expectedRole});

  @override
  State<RoleLoginScreen> createState() => _RoleLoginScreenState();
}

class _RoleLoginScreenState extends State<RoleLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final AuthService _authService = AuthService();

  bool _isLoading = false;
  bool _isPasswordVisible = false;

  bool get _isOwner => widget.expectedRole == 'owner';

  String _resolveLoginIdentifier(String input) {
    final v = input.trim();
    if (_isOwner) return v;
    // Kasir: dukung username (dibuat owner) atau email (akun lama)
    if (v.contains('@')) return v;
    final u = v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '');
    return '$u@cashier.kedaiqyu.app';
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    final raw = _emailController.text.trim();
    final identifier = _resolveLoginIdentifier(raw);
    final password = _passwordController.text;
    setState(() => _isLoading = true);
    try {
      try {
        await _authService.signIn(email: identifier, password: password);
      } on AuthException catch (e) {
        if (_isOwner || raw.contains('@') || e.code != 'invalid_credentials') {
          rethrow;
        }
        final legacy = identifier.replaceFirst(
          '@cashier.kedaiqyu.app',
          '@cashier.kedaiqyu.local',
        );
        await _authService.signIn(email: legacy, password: password);
      }

      final businessId = await _authService.getCurrentBusinessId(
        autoCreateIfOwner: _isOwner,
      );
      if (!_isOwner && businessId == null) {
        if (!mounted) return;
        Navigator.pushNamedAndRemoveUntil(context, '/join-store', (_) => false);
        return;
      }
      final role = businessId == null
          ? 'cashier'
          : await _authService.getCurrentUserRole(businessId: businessId);

      if (!_isOwner && role == 'owner') {
        await _authService.signOut();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Akun ini adalah akun Owner. Silakan masuk melalui halaman Login Owner.',
            ),
            backgroundColor: AppTheme.error,
          ),
        );
        return;
      }

      if (_isOwner && role != 'owner') {
        await _authService.signOut();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Akun ini bukan akun Owner. Silakan masuk melalui halaman Login Kasir atau gunakan akun Owner.',
            ),
            backgroundColor: AppTheme.error,
          ),
        );
        return;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            role == 'owner'
                ? 'Selamat datang, Pemilik Usaha!'
                : 'Selamat datang, Kasir!',
          ),
          backgroundColor: AppTheme.success,
        ),
      );
      Navigator.pushNamedAndRemoveUntil(
        context,
        role == 'owner' ? '/owner-dashboard' : '/cashier-dashboard',
        (route) => false,
        arguments: {'role': role},
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      final msg = (e.message).toLowerCase();
      final code = (e.code ?? '').toLowerCase();
      String errorText = 'Login gagal: ${e.message}';
      if (code == 'invalid_credentials' ||
          msg.contains('invalid login credentials') ||
          msg.contains('invalid credentials') ||
          msg.contains('invalid_grant') ||
          msg.contains('invalid password') ||
          msg.contains('wrong password')) {
        errorText = _isOwner
            ? 'Email atau password salah, atau akun belum terdaftar.'
            : 'Username atau password salah, atau akun kasir belum terdaftar.';
      } else if (msg.contains('email not confirmed')) {
        errorText = 'Akun lama ini belum aktif. Hubungi pengelola KedaiQyu.';
      } else if (msg.contains('user not found')) {
        errorText = 'Akun dengan email ini belum terdaftar.';
      } else if (msg.contains('too many requests') ||
          msg.contains('rate limit') ||
          msg.contains('over_request_rate_limit')) {
        errorText = 'Terlalu banyak percobaan login. Coba lagi beberapa saat.';
      } else if (msg.contains('network') ||
          msg.contains('failed host lookup') ||
          msg.contains('socket') ||
          msg.contains('timed out')) {
        errorText = 'Gagal terhubung ke server. Periksa koneksi internet Anda.';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText), backgroundColor: AppTheme.error),
      );
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString().replaceFirst('Exception: ', '');
      final lower = raw.toLowerCase();
      String errorText = 'Login gagal: $raw';
      if (lower.contains('invalid login credentials') ||
          lower.contains('invalid_credentials') ||
          lower.contains('invalid_grant')) {
        errorText = _isOwner
            ? 'Email atau password salah, atau akun belum terdaftar.'
            : 'Username atau password salah, atau akun kasir belum terdaftar.';
      } else if (lower.contains('failed host lookup') ||
          lower.contains('socketexception') ||
          lower.contains('network')) {
        errorText = 'Gagal terhubung ke server. Periksa koneksi internet Anda.';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText), backgroundColor: AppTheme.error),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _forgotPassword() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lupa Password'),
        content: Text(
          _isOwner
              ? 'Pemulihan otomatis melalui email sementara belum tersedia. Hubungi pengelola KedaiQyu untuk bantuan akun.'
              : 'Pemulihan otomatis melalui email sementara belum tersedia. Hubungi owner usaha untuk bantuan akun kasir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = _isOwner ? 'Login Owner' : 'Login Kasir';
    final subtitle = _isOwner
        ? 'Masuk sebagai pemilik usaha untuk mengelola KedaiQyu.'
        : 'Masuk sebagai kasir untuk melayani transaksi penjualan.';
    final color = _isOwner ? const Color(0xFFF97316) : const Color(0xFF7C3AED);

    final idLabel = _isOwner ? 'Email' : 'Username';
    final idHint = _isOwner ? 'nama@email.com' : 'contoh: kasir1';
    final idIcon = _isOwner ? Icons.email_outlined : Icons.person_outline;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(title),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 360 ? 16 : 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Card(
                  margin: EdgeInsets.zero,
                  elevation: 2,
                  shadowColor: Colors.black12,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(
                      MediaQuery.sizeOf(context).width < 360 ? 20 : 28,
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: Container(
                              width: 76,
                              height: 76,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const AppLogo(size: 56),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.darkNavy,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: _isOwner
                                ? TextInputType.emailAddress
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: idLabel,
                              hintText: idHint,
                              prefixIcon: Icon(idIcon),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return _isOwner
                                    ? 'Email wajib diisi'
                                    : 'Username wajib diisi';
                              }
                              if (_isOwner && !value.contains('@')) {
                                return 'Masukkan format email yang valid';
                              }
                              if (!_isOwner && value.trim().length < 3) {
                                return 'Username minimal 3 karakter';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: !_isPasswordVisible,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isPasswordVisible
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                                onPressed: () => setState(
                                  () =>
                                      _isPasswordVisible = !_isPasswordVisible,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Password wajib diisi';
                              }
                              return null;
                            },
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _forgotPassword,
                              child: const Text('Lupa Password?'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: color,
                            ),
                            onPressed: _isLoading ? null : _login,
                            child: _isLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Text(
                                    _isOwner
                                        ? 'Login sebagai Owner'
                                        : 'Login sebagai Kasir',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: () => Navigator.pushNamedAndRemoveUntil(
                              context,
                              '/login',
                              (r) => false,
                            ),
                            child: const Text('Kembali ke Pilihan Login'),
                          ),
                          if (_isOwner) ...[
                            const Divider(height: 24),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Belum punya akun owner? ',
                                  style: TextStyle(color: AppTheme.secondary),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pushNamed(context, '/register'),
                                  child: const Text('Daftar'),
                                ),
                              ],
                            ),
                          ] else ...[
                            const SizedBox(height: 8),
                            const Text(
                              'Akun kasir dibuat/dikelola oleh Owner sesuai pengaturan usaha.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppTheme.secondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _namaController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _usahaController = TextEditingController();
  final AuthService _authService = AuthService();

  bool _isLoading = false;
  bool _showPassword = false;
  bool _showConfirm = false;

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await _authService.signUp(
        nama: _namaController.text,
        email: _emailController.text,
        password: _passwordController.text,
        namaUsaha: _usahaController.text,
      );
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/dashboard',
        (route) => false,
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      final message = switch (e.code) {
        'user_already_exists' => 'Email sudah terdaftar. Silakan login.',
        'over_request_rate_limit' || 'over_email_send_rate_limit' =>
          'Terlalu banyak permintaan. Coba lagi beberapa saat.',
        _ => 'Pendaftaran gagal: ${e.message}',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppTheme.error),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pendaftaran gagal: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
          backgroundColor: AppTheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _namaController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _usahaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text('Registrasi Pemilik Usaha'),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: AppLogo(size: 65)),
                      const SizedBox(height: 16),
                      const Text(
                        'Buat Akun KedaiQyu',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.darkNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Daftarkan akun dan usaha Anda sebagai Owner.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                      const SizedBox(height: 30),
                      TextFormField(
                        controller: _namaController,
                        decoration: const InputDecoration(
                          labelText: 'Nama lengkap',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Nama wajib diisi'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _usahaController,
                        decoration: const InputDecoration(
                          labelText: 'Nama usaha',
                          prefixIcon: Icon(Icons.store_outlined),
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Nama usaha wajib diisi'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (v) {
                          if (v == null || !v.contains('@')) {
                            return 'Masukkan email yang valid';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: !_showPassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.length < 6) {
                            return 'Password minimal 6 karakter';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirmController,
                        obscureText: !_showConfirm,
                        decoration: InputDecoration(
                          labelText: 'Konfirmasi password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _showConfirm
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _showConfirm = !_showConfirm),
                          ),
                        ),
                        validator: (v) {
                          if (v != _passwordController.text) {
                            return 'Konfirmasi password tidak cocok';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 28),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                        ),
                        onPressed: _isLoading ? null : _register,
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
                                'Daftar Sekarang',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Sudah punya akun? Login'),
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
}

// ═════════════════════════════════════════════════════════════════════════════

class JoinStoreScreen extends StatefulWidget {
  const JoinStoreScreen({super.key});

  @override
  State<JoinStoreScreen> createState() => _JoinStoreScreenState();
}

class _JoinStoreScreenState extends State<JoinStoreScreen> {
  final _auth = AuthService();
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _storeName;
  String? _error;

  Future<void> _submit() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Masukkan kode undangan dari owner.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _auth.checkCashierInvitation(
        code,
        confirm: _storeName != null,
      );
      if (!mounted) return;

      switch (result['status']) {
        case 'preview':
          setState(() => _storeName = result['business_name'] as String);
        case 'joined':
          await OfflineCacheService().setActiveBusiness(
            result['business_id'] as String,
          );
          if (!mounted) return;
          Navigator.pushNamedAndRemoveUntil(
            context,
            '/cashier-dashboard',
            (_) => false,
          );
        default:
          setState(() {
            _storeName = null;
            _error = result['status'] == 'limited'
                ? 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.'
                : 'Kode tidak dapat digunakan. Periksa kode atau minta kode baru ke owner.';
          });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Undangan belum bisa diperiksa. Coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    try {
      await _auth.signOut();
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
    } catch (_) {
      if (mounted) setState(() => _error = 'Belum bisa keluar. Coba lagi.');
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final storeName = _storeName;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppLogo(size: 28),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Gabung Toko',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    storeName == null
                        ? 'Masukkan kode undangan yang diberikan owner toko.'
                        : 'Konfirmasi bahwa kamu bekerja di toko $storeName.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _codeController,
                    enabled: !_loading,
                    maxLength: 32,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Kode undangan',
                      hintText: 'K7MD-4X9T-P6QW',
                      errorText: _error,
                      errorMaxLines: 3,
                    ),
                    onChanged: (_) {
                      if (_storeName != null || _error != null) {
                        setState(() {
                          _storeName = null;
                          _error = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    onPressed: _loading ? null : _submit,
                    child: Text(
                      _loading
                          ? 'Memeriksa…'
                          : storeName == null
                          ? 'Periksa kode'
                          : 'Gabung',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _loading ? null : _logout,
                    child: const Text('Keluar'),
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
