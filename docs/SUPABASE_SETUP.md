# KedaiQyu — Supabase Setup (Ringkas)

## Target (diputuskan)
- Supabase: 1 project cloud `kedaiqyu` (Free, Production). Dev pakai Supabase CLI lokal.
- GitHub: `ahmadbadawiTzy/kedaiqyu` (private), branch `main` + `develop`.
- Firebase: TIDAK digunakan.

## Project Production (sudah diprovisioning)
- Ref: `mvbntwqjvdvzgcblmqug`
- Region: `ap-southeast-1`
- URL: `https://mvbntwqjvdvzgcblmqug.supabase.co`
- API keys: ambil dari Supabase Dashboard / MCP `get_publishable_keys` (jangan commit service-role key).

## Local Dev (Supabase CLI)
Prasyarat: Docker + Supabase CLI.
```bash
# install CLI (lihat docs resmi), lalu:
supabase login
supabase link --project-ref mvbntwqjvdvzgcblmqug
supabase start
supabase db reset   # menerapkan migrations lokal
```

Migrations ada di `supabase/migrations/` (urutan timestamp).

## Flutter config
Jangan hardcode key di source. Gunakan:
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://mvbntwqjvdvzgcblmqug.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable-key>
```

## Autentikasi tanpa SMTP

- Pada 5 Desember 2026, **Confirm email** dimatikan di proyek produksi
  `kedaiqyu`. Endpoint Auth mengembalikan `mailer_autoconfirm: true`,
  `disable_signup: false`, dan Google nonaktif. Konfigurasi lokal menggunakan
  `[auth.email].enable_confirmations = false`.
- Pendaftaran email dan password langsung membuka sesi dan menyiapkan usaha
  pengguna. Email masukan tidak membuktikan kepemilikan alamat. RLS dan RPC
  menentukan hak akses berdasarkan ID pengguna dan `business_members`.
- Migrasi produksi `20261205042622` mencabut penautan staf berdasarkan email
  dan mencadangkan domain internal kasir. Owner tetap dapat membuat akun
  kasir melalui RPC lama yang menulis hash bcrypt ke skema Supabase Auth.
  Pendaftaran publik dan perubahan password memakai Supabase Auth SDK.
- **Lupa Password** menjelaskan bahwa pemulihan email belum tersedia.
  Pengguna yang masih bisa login dapat membuka **Profil & Pengaturan →
  Ubah Password**. Aplikasi memverifikasi password saat ini dengan login
  Supabase, lalu meminta Supabase mengganti password untuk sesi itu.
- Limit dan proteksi Auth Supabase tetap berlaku. Pendaftaran tidak memakai
  kuota pengiriman email, tetapi batas percobaan Auth masih bisa memicu 429.

### Google OAuth

Google tidak aktif di produksi dan alurnya belum diuji. Jika akan diaktifkan,
siapkan kredensial dan callback OAuth pada Google dan Supabase, lalu uji
penautan akun di staging. Supabase dapat menautkan identitas berdasarkan email
yang sama. Sebelum mengaktifkan Google, tentukan bagaimana akun password yang
mendaftar tanpa verifikasi alamat membuktikan kepemilikan emailnya sebelum
identitas Google ditautkan.

### Validasi

Jalankan terhadap proyek Supabase lokal KedaiQyu:

```bash
supabase start
python3 scripts/test_local_auth.py
supabase test db
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
```

Skenario lokal mencakup sesi langsung setelah daftar, pembuatan usaha untuk
akun sendiri, penolakan password salah, pergantian password, pencabutan
refresh token saat logout, pemisahan akses owner dan kasir, serta penolakan
role yang dipalsukan lewat metadata. Produksi diverifikasi melalui konfigurasi
Auth dan katalog database. Pengujian produksi dengan akun baru dan UI pada
perangkat masih perlu dilakukan.

## Kode undangan kasir

Owner membuat akun dan menyalin kode 24 jam dari **Kelola Akun Kasir**.
Kasir masuk dengan akun tersebut, memeriksa nama toko, lalu memilih **Gabung**.
Kode tidak ditampilkan lagi setelah dialog ditutup. Owner bisa membuat kode
pengganti untuk undangan yang belum dipakai. Batas percobaan gagal adalah
lima kali per akun dalam 15 menit.

Rilis APK yang mendukung undangan bersamaan dengan migrasi
`20261205000008_cashier_store_invitations.sql`. Versi lama tidak menampilkan
kode undangan dan perlu diperbarui untuk menambah atau mengaktifkan kasir
baru. Keanggotaan kasir lama tetap aktif. Jalankan `python3 scripts/test_local_auth.py`
dan `supabase test db` untuk memverifikasi RLS, status undangan, masa berlaku,
pembatasan percobaan, dan penukaran serentak.

## Penghapusan akun

- Di Flutter, buka **Profil & Pengaturan → Hapus Akun**. Akun diverifikasi
  ulang dengan password. Permintaan yang tertunda dapat dilanjutkan dengan
  akun yang sama atau diperiksa menggunakan ID permintaan.
- Migrasi penghapusan akun dan Edge Function delete-account telah dipasang
  di produksi. SQL diterapkan lewat Dashboard. Rekonsiliasi riwayat migrasi
  sebelum memakai supabase db push.
- Fungsi memverifikasi password lewat Supabase Auth. Permintaan dari
  Flutter juga harus cocok dengan sesi aktif. Service role hanya tersedia
  di backend, dan RPC penghapusan dibatasi ke service role.
- Storage API menghapus file sebelum akun Auth dihapus. Satu permintaan per
  akun dan lease database mencegah eksekusi paralel. Kegagalan parsial
  meninggalkan status tertunda dan pengguna dapat mencoba lagi. ID status
  dilepas dari ID pengguna setelah permintaan selesai.
- Toko eksklusif ikut dihapus. Toko dan catatan usaha bersama dipertahankan
  dengan melepas tautan ke akun yang dihapus. Jika owner terakhir dihapus,
  toko bersama tidak memiliki owner. Alur pemindahan owner belum tersedia.
  Tetapkan masa retensi yang berlaku untuk catatan usaha, log, dan cadangan
  sebelum menerbitkan deklarasi Data Safety.

### Halaman eksternal

Jalankan `python3 scripts/build_account_deletion_site.py` untuk membuat
halaman gabungan di `build/account-deletion-site/privasi-akun/index.html`.
Logo, gaya, formulir, dan konfigurasi publik sudah disertakan dalam HTML.
Unggah file HTML tersebut ke folder `privasi-akun/` di hosting HTTPS. Gunakan
`/privasi-akun/#privasi` untuk kebijakan privasi dan
`/privasi-akun/#hapus-akun` untuk penghapusan akun di Play Console.

### Uji penghapusan

```bash
node --experimental-transform-types scripts/test_local_account_deletion.mjs
supabase test db
flutter test --no-pub test/app_logo_test.dart test/offline_cache_test.dart
```

Jalankan tes Node di Supabase lokal KedaiQyu dengan Storage aktif. Tes
mengunggah objek nyata dan memastikan Auth user, toko, dan objeknya
terhapus setelah proses yang sempat gagal diulang.

## Aturan penting
- Jangan commit `.env` / service-role key / DB password.
- Jangan jalankan migration ke Production tanpa approval eksplisit.
- Jangan aktifkan billing/upgrade.
- Semua perubahan schema lewat migration.
