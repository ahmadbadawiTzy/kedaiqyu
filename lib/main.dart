import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'screens/auth_screens.dart';
import 'screens/dashboard_screens.dart';
import 'screens/product_screens.dart';
import 'screens/report_screens.dart';
import 'screens/settings_screens.dart';
import 'screens/transaction_screens.dart';
import 'services/auth_service.dart';
import 'services/inventory_service.dart';
import 'services/notification_service.dart';
import 'services/offline_and_expense_service.dart';
import 'services/transaction_service.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Future.wait([
    initializeDateFormatting('id_ID', null),
    SupabaseConfig.initialize(),
  ]);

  runApp(const KedaiQyuApp());
}

class KedaiQyuApp extends StatefulWidget {
  const KedaiQyuApp({super.key});

  @override
  State<KedaiQyuApp> createState() => _KedaiQyuAppState();
}

class _KedaiQyuAppState extends State<KedaiQyuApp> {
  StreamSubscription<AuthState>? authSubscription;
  final OfflineCacheService _offlineCache = OfflineCacheService();

  @override
  void initState() {
    super.initState();

    _syncCacheScope();

    authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      data,
    ) {
      if (data.event == AuthChangeEvent.signedOut) {
        _handleSignedOut();
      } else if (data.event == AuthChangeEvent.signedIn) {
        _handleSignedIn();
      } else if (data.event == AuthChangeEvent.tokenRefreshed) {
        _syncCacheScope();
      }
    });
  }

  Future<void> _handleSignedIn() async {
    // Cegah cache tenant sebelumnya terbaca oleh akun baru.
    AuthService.clearSessionCache();
    CategoryService.clearSessionCache();
    NotificationService.clearSessionCache();
    try {
      await _offlineCache.clearSessionCache();
    } catch (_) {}
    await _syncCacheScope();
  }

  Future<void> _syncCacheScope() async {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) {
        await _offlineCache.setActiveBusiness(null);
        return;
      }
      final businessId = await AuthService().getCurrentBusinessId(
        autoCreateIfOwner: false,
      );
      await _offlineCache.setActiveBusiness(businessId);
    } catch (_) {
      // Gagal sementara (jaringan/RLS): nonaktifkan cache daripada memakai
      // cakupan tenant lama. Cache produk akan terisi lagi saat berhasil.
      try {
        await _offlineCache.setActiveBusiness(null);
      } catch (_) {}
    }
  }

  Future<void> _handleSignedOut() async {
    AuthService.clearSessionCache();
    CategoryService.clearSessionCache();
    NotificationService.clearSessionCache();
    TransactionService.stopAutoSyncWatcher();
    try {
      await _offlineCache.clearSessionCache();
      await _offlineCache.setActiveBusiness(null);
    } catch (_) {
      // Sign-out tetap dilanjutkan; cache akan dibersihkan pada login berikut.
    }
  }

  @override
  void dispose() {
    authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'KedaiQyu',
      theme: AppTheme.lightTheme,
      initialRoute: '/splash',
      onGenerateInitialRoutes: (initialRoute) {
        return [
          MaterialPageRoute(
            builder: (context) => SplashScreen(
              targetRoute: (initialRoute != '/' && initialRoute != '/splash')
                  ? initialRoute
                  : null,
            ),
            settings: const RouteSettings(name: '/splash'),
          ),
        ];
      },
      routes: {
        '/': (context) => const SplashScreen(),
        '/splash': (context) => const SplashScreen(),
        '/onboarding': (context) => const OnboardingScreen(),
        '/login': (context) => const LoginScreen(),
        '/login/owner': (context) =>
            const RoleLoginScreen(expectedRole: 'owner'),
        '/login/cashier': (context) =>
            const RoleLoginScreen(expectedRole: 'cashier'),
        '/register': (context) => const RegisterScreen(),
        '/dashboard': (context) => const DashboardScreen(),
        '/owner-dashboard': (context) => const OwnerDashboardScreen(),
        '/join-store': (context) => const JoinStoreScreen(),
        '/cashier-dashboard': (context) => const CashierDashboardScreen(),
        '/cashier-management': (context) => const CashierManagementScreen(),
        '/products': (context) => const ProductScreen(),
        '/cashier': (context) => const CashierScreen(),
        '/reports': (context) => const ReportScreen(),
        '/report': (context) => const ReportScreen(),
      },
    );
  }
}
