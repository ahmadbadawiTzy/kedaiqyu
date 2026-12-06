import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  // Wajib diisi lewat --dart-define (jangan hardcode credential di source).
  // Contoh:
  //   flutter run \
  //     --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  //     --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable-key>
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static Future<void> initialize() async {
    if (supabaseUrl.isEmpty || publishableKey.isEmpty) {
      throw StateError(
        'SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY belum di-set. '
        'Jalankan dengan --dart-define=SUPABASE_URL=... '
        '--dart-define=SUPABASE_PUBLISHABLE_KEY=...',
      );
    }
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: publishableKey,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

class AppTheme {
  // Brand & Action Colors
  static const Color primary = Color(0xFF2563EB); // Royal Blue
  static const Color primaryDark = Color(0xFF1D4ED8);
  static const Color secondary = Color(0xFF64748B);
  static const Color softBlue = Color(0xFFEFF6FF);
  static const Color background = Color(0xFFF8FAFC);
  static const Color darkNavy = Color(0xFF1E293B);
  static const Color white = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE2E8F0);

  // Vibrant Accents from Mockup
  static const Color ownerOrange = Color(0xFFF97316);
  static const Color softOrange = Color(0xFFFFF7ED);
  static const Color cashierPurple = Color(0xFF7C3AED);
  static const Color softPurple = Color(0xFFF5F3FF);
  static const Color green = Color(0xFF10B981);
  static const Color softGreen = Color(0xFFECFDF5);
  static const Color yellow = Color(0xFFF59E0B);
  static const Color softYellow = Color(0xFFFEF3C7);
  static const Color pink = Color(0xFFEC4899);
  static const Color softPink = Color(0xFFFCE7F3);

  // Status Colors
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);

  /// Menampilkan SnackBar tanpa menumpuk antrian alert sebelumnya.
  static void showSnackBar(BuildContext context, SnackBar snackBar) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(snackBar);
  }

  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
      surface: white,
      primary: primary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: white,
      foregroundColor: darkNavy,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: darkNavy,
      ),
    ),
    cardTheme: CardThemeData(
      color: white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFF1F5F9), width: 1.2),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF1F5F9),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: primary, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: white,
        minimumSize: const Size(double.infinity, 50),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

// ═════════════════════════════════════════════════════════════════════════════

/// Widget pembungkus background khas KedaiQyu yang menampilkan kanvas putih kebiruan
/// lembut (soft blue) dengan ornamen lingkaran pastel (biru, cream, lavender,
/// dan sedikit orange) ber-opacity rendah di sudut-sudut layar.
class AppBackground extends StatelessWidget {
  final Widget child;
  final bool showTopBlobs;
  final bool showBottomBlobs;

  const AppBackground({
    super.key,
    required this.child,
    this.showTopBlobs = true,
    this.showBottomBlobs = true,
  });

  static const Widget _topBlobs = RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        // Soft pastel blue circle di kiri atas
        Positioned(
          top: -60,
          left: -55,
          child: IgnorePointer(
            child: SizedBox(
              width: 230,
              height: 230,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x7ADBEAFE),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
        // Soft pastel cream circle di kanan atas
        Positioned(
          top: 30,
          right: -45,
          child: IgnorePointer(
            child: SizedBox(
              width: 150,
              height: 150,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x8CFEF3C7),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
        // Aksen lembut lavender di kanan atas-tengah
        Positioned(
          top: 135,
          right: -28,
          child: IgnorePointer(
            child: SizedBox(
              width: 76,
              height: 76,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x73EDE9FE),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  static const Widget _bottomBlobs = RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        // Soft pastel lavender / cream circle di kiri bawah
        Positioned(
          bottom: -65,
          left: -45,
          child: IgnorePointer(
            child: SizedBox(
              width: 190,
              height: 190,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x73EDE9FE),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
        // Sedikit aksen soft peach / orange lembut di kiri bawah-tengah
        Positioned(
          bottom: 70,
          left: -26,
          child: IgnorePointer(
            child: SizedBox(
              width: 72,
              height: 72,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x80FFEDD5),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
        // Soft pastel blue circle di kanan bawah
        Positioned(
          bottom: -60,
          right: -35,
          child: IgnorePointer(
            child: SizedBox(
              width: 200,
              height: 200,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0x73DBEAFE),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFF4F8FF), // Putih kebiruan sangat muda (soft blue tint)
            Color(0xFFFAFBFD), // Transisi lembut ke putih bersih
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showTopBlobs) _topBlobs,
          if (showBottomBlobs) _bottomBlobs,
          child,
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════

/// Utilitas zona waktu Indonesia Barat (WIB / Asia/Jakarta, UTC+7).
///
/// Seluruh timestamp disimpan di database sebagai UTC [TIMESTAMPTZ] dan
/// dikonversi ke WIB saat ditampilkan di antarmuka aplikasi.
class WibTime {
  WibTime._();

  static const Duration wibOffset = Duration(hours: 7);

  static const List<String> _bulanIndonesia = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  static const List<String> _bulanSingkat = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agt',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  /// Mengembalikan waktu saat ini dalam UTC.
  static DateTime nowUtc() => DateTime.now().toUtc();

  /// Mengembalikan komponen tanggal & jam saat ini dalam zona waktu WIB (UTC+7).
  static DateTime nowWib() => toWib(nowUtc());

  /// Mengonversi [DateTime] apa pun ke waktu dinding (wall-clock) WIB (Asia/Jakarta, UTC+7)
  /// yang tidak bergantung pada zona waktu sistem perangkat.
  static DateTime toWib(DateTime dt) {
    final shifted = dt.toUtc().add(wibOffset);
    return DateTime.utc(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  /// Mem-parsing string/nilai timestamp dari database atau cache lokal menjadi UTC [DateTime].
  static DateTime parseUtc(dynamic raw, {DateTime? fallback}) {
    if (raw is DateTime) return raw.toUtc();
    if (raw != null) {
      final text = raw.toString().trim();
      if (text.isNotEmpty) {
        final parsed = DateTime.tryParse(text);
        if (parsed != null) return parsed.toUtc();
      }
    }
    return (fallback ?? DateTime.now()).toUtc();
  }

  /// Awal hari (00:00:00.000 WIB) dalam UTC untuk query/filter database.
  static DateTime startOfDayUtc(DateTime anyDt) {
    final w = toWib(anyDt);
    return DateTime.utc(w.year, w.month, w.day).subtract(wibOffset);
  }

  /// Akhir hari (23:59:59.999 WIB) dalam UTC untuk query/filter database.
  static DateTime endOfDayUtc(DateTime anyDt) {
    return startOfDayUtc(anyDt)
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
  }

  /// Awal bulan pada zona WIB dalam UTC.
  static DateTime startOfMonthUtc(DateTime anyDt) {
    final w = toWib(anyDt);
    return DateTime.utc(w.year, w.month, 1).subtract(wibOffset);
  }

  /// Mengubah tanggal pilihan kalender lokal (year, month, day) menjadi awal hari WIB dalam UTC.
  static DateTime calendarDateStartUtc(DateTime calendarDate) {
    return DateTime.utc(
      calendarDate.year,
      calendarDate.month,
      calendarDate.day,
    ).subtract(wibOffset);
  }

  /// Mengubah tanggal pilihan kalender lokal (year, month, day) menjadi akhir hari WIB dalam UTC.
  static DateTime calendarDateEndUtc(DateTime calendarDate) {
    return calendarDateStartUtc(calendarDate)
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
  }

  /// Format tanggal lengkap sesuai standar: `02 Desember 2026`.
  static String formatDate(DateTime dt) {
    final w = toWib(dt);
    final dd = w.day.toString().padLeft(2, '0');
    final bulan = _bulanIndonesia[w.month - 1];
    return '$dd $bulan ${w.year}';
  }

  /// Format tanggal singkat: `02 Des 2026`.
  static String formatShortDate(DateTime dt) {
    final w = toWib(dt);
    final dd = w.day.toString().padLeft(2, '0');
    final bulan = _bulanSingkat[w.month - 1];
    return '$dd $bulan ${w.year}';
  }

  /// Format jam sesuai standar: `13:29 WIB`.
  static String formatTime(DateTime dt) {
    final w = toWib(dt);
    final hh = w.hour.toString().padLeft(2, '0');
    final mm = w.minute.toString().padLeft(2, '0');
    return '$hh:$mm WIB';
  }

  /// Format tanggal & jam lengkap: `02 Desember 2026, 13:29 WIB`.
  static String formatDateTime(DateTime dt) {
    return '${formatDate(dt)}, ${formatTime(dt)}';
  }

  /// Format bulan & tahun: `Desember 2026`.
  static String formatMonthYear(DateTime dt) {
    final w = toWib(dt);
    return '${_bulanIndonesia[w.month - 1]} ${w.year}';
  }

  /// Format compact untuk ID lokal sementara: `20261202-132950`.
  static String formatCompactStamp(DateTime dt) {
    final w = toWib(dt);
    final date =
        '${w.year}${w.month.toString().padLeft(2, '0')}${w.day.toString().padLeft(2, '0')}';
    final time =
        '${w.hour.toString().padLeft(2, '0')}${w.minute.toString().padLeft(2, '0')}${w.second.toString().padLeft(2, '0')}';
    return '$date-$time';
  }
}

/// Membungkus konten dialog agar seluruh [ChangeNotifier] (seperti
/// [TextEditingController]) baru di-dispose setelah route dialog selesai
/// di-unmount oleh Flutter, mencegah error "used after being disposed"
/// selama animasi penutupan dialog.
class ManagedDialogControllers extends StatefulWidget {
  final List<ChangeNotifier> controllers;
  final WidgetBuilder builder;

  const ManagedDialogControllers({
    super.key,
    required this.controllers,
    required this.builder,
  });

  @override
  State<ManagedDialogControllers> createState() =>
      _ManagedDialogControllersState();
}

class _ManagedDialogControllersState extends State<ManagedDialogControllers> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

