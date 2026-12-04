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

```
kedaiqyu/
├── lib/              # Kode sumber Flutter
├── test/             # Ujian unit dan widget
├── android/          # Konfigurasi Android
├── ios/              # Konfigurasi iOS
├── macos/            # Konfigurasi macOS
├── linux/            # Konfigurasi Linux
├── windows/          # Konfigurasi Windows
├── web/              # Konfigurasi Web
├── pubspec.yaml      # Manifes proyek Flutter
├── supabase_setup.sql# Skema database Supabase
└── KedaiQyu_PRD.txt  # Dokumen kebutuhan produk
```

## Memulai

### Prasyarat

- Flutter SDK (stabil)
- Android Studio / VS Code
- Akun Supabase (untuk backend)

### Instalasi

1. Clone repositori ini.
2. Jalankan dependensi:

```bash
flutter pub get
```

3. Konfigurasi Supabase di proyek (kredensial URL dan anon key).
4. Jalankan skrip database di Supabase **SQL Editor** secara berurutan:
   - `supabase_setup.sql` (skema dasar + RLS)
   - `migration_transaction_numbering_and_sync.sql` (penomoran transaksi & antrean sync)
   - `migration_security_hardening.sql` (hardening RLS, storage, dan RPC)
   - `setup_cashier_function.sql` (RPC pembuatan akun kasir)
5. Jalankan aplikasi:

```bash
flutter run
```

> **Penting:** transaksi checkout hanya berjalan melalui RPC
> `checkout_transaction`. Tanpa migrasi di atas, aplikasi akan menampilkan
> pesan bahwa backend belum siap, bukan menyimpan transaksi secara lokal
> dengan integritas yang lebih lemah.

## Pengujian

```bash
flutter analyze --no-pub
flutter test --no-pub
```

## Catatan Integrasi

- **QRIS** bersifat konfirmasi manual: aplikasi tidak menampilkan QR statis
  palsu. Tampilkan QRIS merchant dari aplikasi bank/e-wallet, lalu centang
  konfirmasi atau lampirkan bukti pembayaran.
- **Cetak struk** belum terhubung langsung ke printer Bluetooth/USB. Tombol
  "Salin untuk Cetak" menyalin nota ke clipboard untuk ditempel ke aplikasi
  printer atau WhatsApp.

## Lisensi

Proyek ini dikembangkan untuk kebutuhan manajemen toko sembako KedaiQyu.
