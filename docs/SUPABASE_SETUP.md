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

## Aturan penting
- Jangan commit `.env` / service-role key / DB password.
- Jangan jalankan migration ke Production tanpa approval eksplisit.
- Jangan aktifkan billing/upgrade.
- Semua perubahan schema lewat migration.
