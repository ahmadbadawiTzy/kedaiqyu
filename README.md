# KedaiQyu

Aplikasi mobile Point of Sale (POS) dan manajemen penjualan toko sembako, dibangun dengan Flutter dan Supabase.

## Tentang KedaiQyu

KedaiQyu membantu pemilik toko sembako mencatat penjualan, mengelola produk dan stok, serta memantau keuntungan usaha secara digital. Setiap produk menyimpan harga modal dan harga jual, sehingga keuntungan dihitung otomatis saat transaksi terjadi.

## Fitur Utama

- **Transaksi kasir (POS)** — pencarian produk, keranjang belanja, pembayaran tunai & konfirmasi QRIS manual, salin/bagikan struk
- **Manajemen produk** — nama, kategori, harga modal, harga jual, stok, satuan, foto produk
- **Perhitungan keuntungan otomatis** — keuntungan per unit, margin, keuntungan per transaksi, laporan harian/mingguan/bulanan
- **Manajemen stok** — barang masuk, keluar, penyesuaian, peringatan stok menipis
- **Riwayat transaksi** — pencarian, filter tanggal, detail transaksi
- **Biaya operasional** — pencatatan pengeluaran usaha untuk perhitungan keuntungan bersih
- **Manajemen kasir** — akun kasir terpisah, pembatasan akses (kasir tidak melihat modal & keuntungan)
- **Laporan keuangan** — omzet, modal terjual, laba kotor, biaya operasional, laba bersih
- **Multi-tenant** — data tiap toko terpisah dan terisolasi

## Teknologi

| Komponen | Teknologi |
|---|---|
| Frontend | Flutter (Dart) |
| Backend | Supabase (PostgreSQL + Auth) |
| Keamanan | Row Level Security (RLS) dan pembatasan role |
| Platform | Android (target utama) |
| Bahasa | Bahasa Indonesia |
| Mata uang | Rupiah (IDR) |
| Zona waktu | Asia/Jakarta (WIB) |

## Struktur Proyek

Android adalah target utama. Konfigurasi iOS dan Web tetap tersedia.

```text
kedaiqyu/
├── .github/workflows/   # CI Flutter dan backup manual
├── android/             # Runner, Gradle, manifest, dan signing Android
├── ios/                 # Runner iOS
├── web/                 # Konfigurasi Web
├── assets/              # Aset aplikasi
├── lib/                 # Kode Flutter
├── test/                # Tes Flutter
├── supabase/            # Konfigurasi, migrasi, seed, dan tes database
├── scripts/             # Tes integrasi lokal dan generator laporan
├── docs/                # Panduan, dokumen produk, dan laporan
├── .env.example         # Contoh konfigurasi lokal
└── pubspec.yaml         # Manifes Flutter
```

## Menjalankan di Android

Siapkan Flutter SDK stabil yang menyediakan Dart sesuai `pubspec.yaml`,
Android SDK, JDK 17, dan emulator atau HP yang terhubung.

1. Jalankan `flutter pub get`.
2. Siapkan proyek Supabase dengan mengikuti [panduan backend](docs/SUPABASE_SETUP.md).
   Semua perubahan skema berasal dari `supabase/migrations/`.
3. Salin `.env.example` ke `.env` dan isi URL serta publishable key proyek.
4. Pilih perangkat dari `flutter devices`, lalu jalankan
   `flutter run -d <device-id> --dart-define-from-file=.env`.

## Pengujian dan build Android

```bash
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
flutter build apk --debug --dart-define-from-file=.env
flutter build apk --profile --dart-define-from-file=.env
flutter build apk --release --dart-define-from-file=.env
flutter build appbundle --release --dart-define-from-file=.env
```

Build release lokal memakai konfigurasi signing yang ada, yaitu debug
key. Distribusi melalui Google Play memerlukan konfigurasi dan kredensial
upload signing yang sesuai. Tes Supabase dijalankan pada proyek lokal.
Lihat [perintah pengujian backend](docs/SUPABASE_SETUP.md#validasi).

Dokumen kebutuhan dan laporan proyek tersimpan di [docs/reports](docs/reports).
Skrip opsional untuk laporan ada di [scripts/reports](scripts/reports)
dan memerlukan paket Python `python-docx`.

## Catatan Integrasi

- **QRIS** bersifat konfirmasi manual: aplikasi tidak menampilkan QR statis
  palsu. Tampilkan QRIS merchant dari aplikasi bank/e-wallet, lalu centang
  konfirmasi atau lampirkan bukti pembayaran.
- **Cetak struk** belum terhubung langsung ke printer Bluetooth/USB. Tombol
  "Salin untuk Cetak" menyalin nota ke clipboard untuk ditempel ke aplikasi
  printer atau WhatsApp.

## Lisensi

Proyek ini dikembangkan untuk kebutuhan manajemen toko sembako KedaiQyu.
