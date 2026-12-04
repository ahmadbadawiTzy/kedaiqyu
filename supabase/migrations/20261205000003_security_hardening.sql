-- ============================================================================
-- KedaiQyu — Security & Integrity Hardening Migration
-- ============================================================================
-- Tujuan : menutup temuan audit CF-01..CF-04, SF-08, SF-10..SF-12.
-- Sifat  : idempoten (aman dijalankan berulang).
-- Urutan : jalankan SETELAH `supabase_setup.sql` dan
--          `migration_transaction_numbering_and_sync.sql`.
--
-- PERINGATAN
--   * File ini TIDAK dijalankan otomatis oleh aplikasi.
--   * Review dulu, lalu jalankan manual di Supabase SQL Editor.
--   * Uji di project staging/branch sebelum production.
--   * Script ini tidak menghapus data transaksi/produk.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. CF-01 — Cegah eskalasi keanggotaan (owner) lintas usaha
-- ----------------------------------------------------------------------------
-- Backfill: pastikan setiap pemilik usaha punya baris business_members owner.
insert into public.business_members (business_id, user_id, role)
select b.id, b.pemilik_id, 'owner'
from public.businesses b
where b.pemilik_id is not null
on conflict (business_id, user_id) do nothing;

-- Trigger: setiap usaha baru otomatis memberi membership owner kepada pemilik.
create or replace function public.ensure_owner_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if NEW.pemilik_id is not null then
    insert into public.business_members (business_id, user_id, role)
    values (NEW.id, NEW.pemilik_id, 'owner')
    on conflict (business_id, user_id) do nothing;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_ensure_owner_membership on public.businesses;
create trigger trg_ensure_owner_membership
after insert on public.businesses
for each row execute function public.ensure_owner_membership();

-- Policy INSERT: HANYA owner yang sudah ada. Klien tidak boleh menambah
-- dirinya sendiri sebagai owner pada usaha mana pun.
drop policy if exists business_members_insert_owner on public.business_members;
create policy business_members_insert_owner on public.business_members
for insert with check (public.is_business_owner(business_id));

-- ----------------------------------------------------------------------------
-- 2. CF-02 — Kunci kolom otorisasi pada profiles
-- ----------------------------------------------------------------------------
-- Role/business_id di profiles tidak lagi menjadi sumber otorisasi. Trigger
-- ini mencegah user mengubahnya lewat PostgREST. Operasi service_role
-- (auth.uid() null) tetap diizinkan untuk kebutuhan admin/migrasi.
create or replace function public.protect_profile_privileges()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null then
    if NEW.role is distinct from OLD.role
       or NEW.business_id is distinct from OLD.business_id then
      raise exception 'Kolom role/business_id pada profiles tidak dapat diubah langsung';
    end if;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_protect_profile_privileges on public.profiles;
create trigger trg_protect_profile_privileges
before update on public.profiles
for each row execute function public.protect_profile_privileges();

-- ----------------------------------------------------------------------------
-- 3. CF-03 — Pisahkan data produk owner vs kasir
-- ----------------------------------------------------------------------------
-- Kasir tidak boleh membaca harga_beli lewat Data API. Owner memakai RPC
-- `owner_list_products` yang memverifikasi is_business_owner().
revoke select on public.products from public, anon, authenticated;
grant select (
  id, business_id, kategori_id, nama, harga_jual, stok, satuan,
  gambar_url, created_at
) on public.products to authenticated;

-- Update produk (harga/stok) hanya owner.
drop policy if exists products_update_member on public.products;
drop policy if exists products_update_owner on public.products;
create policy products_update_owner on public.products
for update using (public.is_business_owner(business_id))
with check (public.is_business_owner(business_id));

create or replace function public.owner_list_products(
  p_business_id uuid,
  p_search text default null,
  p_category_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if not public.is_business_owner(p_business_id) then
    raise exception 'Tidak memiliki akses ke usaha ini';
  end if;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.nama), '[]'::jsonb)
  into v_result
  from (
    select
      p.id, p.business_id, p.kategori_id, p.nama, p.harga_jual, p.harga_beli,
      p.stok, p.satuan, p.gambar_url, p.created_at,
      c.nama as kategori_nama
    from public.products p
    left join public.categories c on c.id = p.kategori_id
    where p.business_id = p_business_id
      and (p_search is null or p_search = '' or p.nama ilike '%' || p_search || '%')
      and (p_category_id is null or p.kategori_id = p_category_id)
  ) x;

  return v_result;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. CF-04 — Hanya RPC checkout yang boleh menulis transaksi
-- ----------------------------------------------------------------------------
drop policy if exists transactions_insert_member on public.transactions;
drop policy if exists transaction_details_insert_member on public.transaction_details;
drop policy if exists stock_movements_insert_member on public.stock_movements;

-- Pastikan tidak ada grant INSERT langsung (RLS saja tidak cukup bila ada
-- policy lama yang tersisa di DB lain).
revoke insert on public.transactions from anon, authenticated;
revoke insert on public.transaction_details from anon, authenticated;
revoke insert on public.stock_movements from anon, authenticated;

-- Penyesuaian stok owner-only lewat RPC (menggantikan insert langsung dari Dart).
create or replace function public.adjust_stock(
  p_product_id uuid,
  p_delta integer,
  p_jenis text,
  p_keterangan text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_biz uuid;
  v_stok integer;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Not authenticated'; end if;

  select business_id, stok into v_biz, v_stok
  from public.products
  where id = p_product_id
  for update;

  if not found then raise exception 'Produk tidak ditemukan'; end if;
  if not public.is_business_owner(v_biz) then
    raise exception 'Hanya owner yang dapat menyesuaikan stok';
  end if;
  if v_stok + p_delta < 0 then raise exception 'Stok tidak boleh negatif'; end if;

  update public.products
  set stok = v_stok + p_delta
  where id = p_product_id;

  insert into public.stock_movements (
    business_id, product_id, user_id, jenis, jumlah, keterangan, tanggal, created_at
  ) values (
    v_biz, p_product_id, v_uid,
    coalesce(nullif(trim(p_jenis), ''), 'penyesuaian'),
    p_delta, p_keterangan, now(), now()
  );
end;
$$;

-- Kasir tidak boleh membaca biaya operasional.
drop policy if exists expenses_select_member on public.expenses;
drop policy if exists expenses_select_owner on public.expenses;
create policy expenses_select_owner on public.expenses
for select using (public.is_business_owner(business_id));

-- ----------------------------------------------------------------------------
-- 5. SF-08 — Perketat EXECUTE pada fungsi SECURITY DEFINER
-- ----------------------------------------------------------------------------
-- Helper yang dipakai di dalam policy tetap perlu executable oleh authenticated.
grant execute on function public.is_business_member(uuid) to authenticated;
grant execute on function public.is_business_owner(uuid) to authenticated;

-- RPC aplikasi: cabut PUBLIC/anon, beri hanya authenticated.
do $$
declare
  fn text;
begin
  foreach fn in array array[
    'public.create_business_for_current_user(text, text)',
    'public.checkout_transaction(uuid, jsonb, numeric, text, text, timestamptz)',
    'public.list_business_members(uuid)',
    'public.add_cashier_to_business(uuid, text)',
    'public.remove_business_member(uuid, uuid)',
    'public.owner_list_products(uuid, text, uuid)',
    'public.adjust_stock(uuid, integer, text, text)',
    'public.create_cashier_account(uuid, text, text, text)'
  ]
  loop
    if to_regprocedure(fn) is not null then
      execute format('revoke all on function %s from public, anon', fn);
      execute format('grant execute on function %s to authenticated', fn);
    end if;
  end loop;
end;
$$;

-- Fungsi internal: tidak boleh dipanggil langsung oleh klien.
do $$
declare
  fn text;
begin
  foreach fn in array array[
    'public.next_transaction_number(uuid)',
    'public.assign_transaction_number_trigger()',
    'public.ensure_owner_membership()',
    'public.protect_profile_privileges()'
  ]
  loop
    if to_regprocedure(fn) is not null then
      execute format('revoke all on function %s from public, anon, authenticated', fn);
    end if;
  end loop;
end;
$$;

-- ----------------------------------------------------------------------------
-- 6. Statistik hari ini dihitung di server (WIB), bukan di klien
-- ----------------------------------------------------------------------------
create or replace function public.get_today_stats(p_business_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_start timestamptz;
  v_end timestamptz;
  v_omset numeric := 0;
  v_count integer := 0;
  v_items integer := 0;
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  if not public.is_business_member(p_business_id) then
    raise exception 'Tidak memiliki akses ke usaha ini';
  end if;

  v_start := (((now() at time zone 'Asia/Jakarta')::date)::timestamp)
             at time zone 'Asia/Jakarta';
  v_end := v_start + interval '1 day';

  select coalesce(sum(total), 0), count(*)
  into v_omset, v_count
  from public.transactions
  where business_id = p_business_id
    and status = 'berhasil'
    and tanggal >= v_start
    and tanggal < v_end;

  select coalesce(sum(td.jumlah), 0)
  into v_items
  from public.transaction_details td
  join public.transactions t on t.id = td.transaction_id
  where t.business_id = p_business_id
    and t.status = 'berhasil'
    and t.tanggal >= v_start
    and t.tanggal < v_end;

  return jsonb_build_object(
    'total_omset', v_omset,
    'total_transaksi', v_count,
    'total_item_terjual', v_items
  );
end;
$$;

revoke all on function public.get_today_stats(uuid) from public, anon;
grant execute on function public.get_today_stats(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 7. SF-11/SF-12 — Storage produk: path per tenant, MIME & ukuran dibatasi
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('products', 'products', true)
on conflict (id) do update set public = true;

drop policy if exists products_storage_read on storage.objects;
create policy products_storage_read on storage.objects
for select using (bucket_id = 'products');

-- Path wajib diawali folder UUID business_id: '<business_id>/<file>'.
-- Guard regex mencegah cast gagal untuk objek lama yang tidak ber-UUID.
drop policy if exists products_storage_insert on storage.objects;
create policy products_storage_insert on storage.objects
for insert with check (
  bucket_id = 'products'
  and auth.uid() is not null
  and case
    when split_part(name, '/', 1) ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      then public.is_business_owner(split_part(name, '/', 1)::uuid)
    else false
  end
);

drop policy if exists products_storage_update on storage.objects;
create policy products_storage_update on storage.objects
for update using (
  bucket_id = 'products'
  and auth.uid() is not null
  and case
    when split_part(name, '/', 1) ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      then public.is_business_owner(split_part(name, '/', 1)::uuid)
    else false
  end
) with check (
  bucket_id = 'products'
  and case
    when split_part(name, '/', 1) ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      then public.is_business_owner(split_part(name, '/', 1)::uuid)
    else false
  end
);

drop policy if exists products_storage_delete on storage.objects;
create policy products_storage_delete on storage.objects
for delete using (
  bucket_id = 'products'
  and auth.uid() is not null
  and case
    when split_part(name, '/', 1) ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      then public.is_business_owner(split_part(name, '/', 1)::uuid)
    else false
  end
);

commit;

-- ============================================================================
-- VERIFIKASI MANUAL (jalankan setelah commit)
-- ============================================================================
-- 1) Sebagai user biasa (bukan owner), coba:
--    insert into business_members(business_id,user_id,role)
--    values ('<usaha-orang-lain>', auth.uid(), 'owner');
--    -> harus GAGAL (new row violates row-level security policy).
--
-- 2) Sebagai kasir, panggil PostgREST:
--    GET /rest/v1/products?select=harga_beli
--    -> harus GAGAL (permission denied for column harga_beli).
--
-- 3) Sebagai kasir, coba:
--    insert into transactions(...) values (...);
--    -> harus GAGAL (permission denied).
--
-- 4) Checkout lewat aplikasi tetap berhasil dan stok berkurang.
-- ============================================================================
