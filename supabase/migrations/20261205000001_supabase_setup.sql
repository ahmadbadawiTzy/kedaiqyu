-- KedaiQyu - Supabase setup/migration (idempotent where possible)
-- Jalankan di Supabase Dashboard -> SQL Editor
-- Script ini melengkapi skema untuk aplikasi KedaiQyu (Owner & Kasir, multi-usaha).

create extension if not exists pgcrypto;

-- =========================
-- Tables
-- =========================
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nama text,
  email text,
  role text,
  created_at timestamptz default now()
);

create table if not exists public.businesses (
  id uuid primary key default gen_random_uuid(),
  nama_usaha text not null,
  pemilik_id uuid references auth.users(id),
  created_at timestamptz default now()
);

create table if not exists public.business_members (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','cashier')),
  created_at timestamptz default now(),
  unique (business_id, user_id)
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  nama text not null,
  created_at timestamptz default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  kategori_id uuid references public.categories(id) on delete set null,
  nama text not null,
  harga_beli numeric not null default 0,
  harga_jual numeric not null default 0,
  stok integer not null default 0,
  satuan text,
  gambar_url text,
  created_at timestamptz default now()
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid references auth.users(id),
  nomor_transaksi text,
  client_tx_id text,
  total numeric not null default 0,
  dibayar numeric,
  kembalian numeric not null default 0,
  metode_pembayaran text not null default 'Tunai',
  status text not null default 'berhasil',
  tanggal timestamptz default now(),
  created_at timestamptz default now()
);

create table if not exists public.transaction_details (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.transactions(id) on delete cascade,
  product_id uuid references public.products(id),
  nama_produk text not null,
  harga numeric not null default 0,
  jumlah integer not null default 0,
  subtotal numeric not null default 0,
  harga_modal numeric not null default 0,
  keuntungan numeric not null default 0,
  created_at timestamptz default now()
);

create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  user_id uuid references auth.users(id),
  jenis text not null,
  jumlah integer not null,
  keterangan text,
  tanggal timestamptz default now(),
  created_at timestamptz default now()
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid references auth.users(id),
  nama_pengeluaran text not null,
  kategori text,
  jumlah numeric not null default 0,
  keterangan text,
  tanggal timestamptz not null default now(),
  created_at timestamptz default now()
);

-- =========================
-- Missing columns (compat)
-- =========================
alter table public.profiles add column if not exists nama text;
alter table public.profiles add column if not exists email text;
alter table public.profiles add column if not exists role text;
alter table public.profiles add column if not exists created_at timestamptz default now();
alter table public.profiles add column if not exists business_id uuid;

alter table public.businesses add column if not exists nama_usaha text;
alter table public.businesses add column if not exists pemilik_id uuid;
alter table public.businesses add column if not exists created_at timestamptz default now();

alter table public.business_members add column if not exists role text;
alter table public.business_members add column if not exists created_at timestamptz default now();

alter table public.categories add column if not exists business_id uuid;
alter table public.categories add column if not exists nama text;
alter table public.categories add column if not exists created_at timestamptz default now();

alter table public.products add column if not exists business_id uuid;
alter table public.products add column if not exists kategori_id uuid;
alter table public.products add column if not exists nama text;
alter table public.products add column if not exists harga_beli numeric not null default 0;
alter table public.products add column if not exists harga_jual numeric not null default 0;
alter table public.products add column if not exists stok integer not null default 0;
alter table public.products add column if not exists satuan text;
alter table public.products add column if not exists gambar_url text;
alter table public.products add column if not exists created_at timestamptz default now();

alter table public.transactions add column if not exists business_id uuid;
alter table public.transactions add column if not exists user_id uuid;
alter table public.transactions add column if not exists nomor_transaksi text;
alter table public.transactions add column if not exists client_tx_id text;
alter table public.transactions add column if not exists total numeric not null default 0;
alter table public.transactions add column if not exists dibayar numeric;
alter table public.transactions add column if not exists kembalian numeric not null default 0;
alter table public.transactions add column if not exists metode_pembayaran text not null default 'Tunai';
alter table public.transactions add column if not exists status text not null default 'berhasil';
alter table public.transactions add column if not exists tanggal timestamptz default now();
alter table public.transactions add column if not exists created_at timestamptz default now();

alter table public.transaction_details add column if not exists transaction_id uuid;
alter table public.transaction_details add column if not exists product_id uuid;
alter table public.transaction_details add column if not exists nama_produk text;
alter table public.transaction_details add column if not exists harga numeric not null default 0;
alter table public.transaction_details add column if not exists jumlah integer not null default 0;
alter table public.transaction_details add column if not exists subtotal numeric not null default 0;
alter table public.transaction_details add column if not exists harga_modal numeric not null default 0;
alter table public.transaction_details add column if not exists keuntungan numeric not null default 0;
alter table public.transaction_details add column if not exists created_at timestamptz default now();

alter table public.stock_movements add column if not exists business_id uuid;
alter table public.stock_movements add column if not exists product_id uuid;
alter table public.stock_movements add column if not exists user_id uuid;
alter table public.stock_movements add column if not exists jenis text;
alter table public.stock_movements add column if not exists jumlah integer;
alter table public.stock_movements add column if not exists keterangan text;
alter table public.stock_movements add column if not exists tanggal timestamptz default now();
alter table public.stock_movements add column if not exists created_at timestamptz default now();

alter table public.expenses add column if not exists business_id uuid;
alter table public.expenses add column if not exists user_id uuid;
alter table public.expenses add column if not exists nama_pengeluaran text;
alter table public.expenses add column if not exists kategori text;
alter table public.expenses add column if not exists jumlah numeric not null default 0;
alter table public.expenses add column if not exists keterangan text;
alter table public.expenses add column if not exists tanggal timestamptz default now();
alter table public.expenses add column if not exists created_at timestamptz default now();

-- =========================
-- Indexes
-- =========================
create index if not exists idx_business_members_user on public.business_members(user_id);
create index if not exists idx_business_members_business on public.business_members(business_id);
create index if not exists idx_categories_business on public.categories(business_id);
create index if not exists idx_products_business on public.products(business_id);
create index if not exists idx_products_kategori on public.products(kategori_id);
create index if not exists idx_transactions_business_tanggal on public.transactions(business_id, tanggal desc);
create unique index if not exists idx_transactions_business_nomor_uniq
  on public.transactions(business_id, nomor_transaksi)
  where nomor_transaksi is not null;
create unique index if not exists idx_transactions_business_client_tx_uniq
  on public.transactions(business_id, client_tx_id)
  where client_tx_id is not null;
create index if not exists idx_transaction_details_tx on public.transaction_details(transaction_id);
create index if not exists idx_stock_movements_business_tanggal on public.stock_movements(business_id, tanggal desc);
create index if not exists idx_expenses_business_tanggal on public.expenses(business_id, tanggal desc);

-- =========================
-- Helper functions
-- =========================
create or replace function public.is_business_member(p_business_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = auth.uid()
  );
$$;

create or replace function public.is_business_owner(p_business_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = auth.uid()
      and bm.role = 'owner'
  );
$$;

-- =========================
-- RLS
-- =========================
alter table public.profiles enable row level security;
alter table public.businesses enable row level security;
alter table public.business_members enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.transactions enable row level security;
alter table public.transaction_details enable row level security;
alter table public.stock_movements enable row level security;
alter table public.expenses enable row level security;

-- Profiles
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
for select using (id = auth.uid() or public.is_business_owner((
  select bm.business_id from public.business_members bm where bm.user_id = profiles.id limit 1
)));

drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
for insert with check (id = auth.uid());

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
for update using (id = auth.uid()) with check (id = auth.uid());

-- Businesses
drop policy if exists businesses_select_member on public.businesses;
create policy businesses_select_member on public.businesses
for select using (public.is_business_member(id) or pemilik_id = auth.uid());

drop policy if exists businesses_insert_owner on public.businesses;
create policy businesses_insert_owner on public.businesses
for insert with check (pemilik_id = auth.uid());

drop policy if exists businesses_update_owner on public.businesses;
create policy businesses_update_owner on public.businesses
for update using (public.is_business_owner(id)) with check (public.is_business_owner(id));

-- Members
drop policy if exists business_members_select_member on public.business_members;
create policy business_members_select_member on public.business_members
for select using (public.is_business_member(business_id) or user_id = auth.uid());

drop policy if exists business_members_insert_owner on public.business_members;
create policy business_members_insert_owner on public.business_members
for insert with check (public.is_business_owner(business_id));

drop policy if exists business_members_update_owner on public.business_members;
create policy business_members_update_owner on public.business_members
for update using (public.is_business_owner(business_id)) with check (public.is_business_owner(business_id));

drop policy if exists business_members_delete_owner on public.business_members;
create policy business_members_delete_owner on public.business_members
for delete using (public.is_business_owner(business_id));

-- Categories
drop policy if exists categories_select_member on public.categories;
create policy categories_select_member on public.categories
for select using (public.is_business_member(business_id));

drop policy if exists categories_insert_owner on public.categories;
create policy categories_insert_owner on public.categories
for insert with check (public.is_business_owner(business_id));

drop policy if exists categories_update_owner on public.categories;
create policy categories_update_owner on public.categories
for update using (public.is_business_owner(business_id)) with check (public.is_business_owner(business_id));

drop policy if exists categories_delete_owner on public.categories;
create policy categories_delete_owner on public.categories
for delete using (public.is_business_owner(business_id));

-- Products
drop policy if exists products_select_member on public.products;
create policy products_select_member on public.products
for select using (public.is_business_member(business_id));

drop policy if exists products_insert_owner on public.products;
create policy products_insert_owner on public.products
for insert with check (public.is_business_owner(business_id));

drop policy if exists products_update_member on public.products;
drop policy if exists products_update_owner on public.products;
create policy products_update_owner on public.products
for update using (public.is_business_owner(business_id)) with check (public.is_business_owner(business_id));

drop policy if exists products_delete_owner on public.products;
create policy products_delete_owner on public.products
for delete using (public.is_business_owner(business_id));

-- Transactions
drop policy if exists transactions_select_member on public.transactions;
create policy transactions_select_member on public.transactions
for select using (public.is_business_member(business_id));

-- Catatan keamanan: tidak ada policy INSERT untuk transaksi.
-- Satu-satunya jalur tulis adalah RPC checkout_transaction() (SECURITY DEFINER).

drop policy if exists transactions_update_owner on public.transactions;
create policy transactions_update_owner on public.transactions
for update using (public.is_business_owner(business_id)) with check (public.is_business_owner(business_id));

-- Transaction details
drop policy if exists transaction_details_select_member on public.transaction_details;
create policy transaction_details_select_member on public.transaction_details
for select using (
  exists (
    select 1 from public.transactions t
    where t.id = transaction_details.transaction_id
      and public.is_business_member(t.business_id)
  )
);

-- Catatan keamanan: detail transaksi hanya ditulis oleh RPC checkout_transaction().

-- Stock movements
drop policy if exists stock_movements_select_member on public.stock_movements;
create policy stock_movements_select_member on public.stock_movements
for select using (public.is_business_member(business_id));

-- Catatan keamanan: stock_movements hanya ditulis oleh RPC checkout_transaction()
-- dan RPC adjust_stock().

-- Expenses
drop policy if exists expenses_select_member on public.expenses;
drop policy if exists expenses_select_owner on public.expenses;
create policy expenses_select_owner on public.expenses
for select using (public.is_business_owner(business_id));

drop policy if exists expenses_insert_owner on public.expenses;
create policy expenses_insert_owner on public.expenses
for insert with check (public.is_business_owner(business_id));

drop policy if exists expenses_update_owner on public.expenses;
create policy expenses_update_owner on public.expenses
for update using (public.is_business_owner(business_id)) with check (public.is_business_owner(business_id));

drop policy if exists expenses_delete_owner on public.expenses;
create policy expenses_delete_owner on public.expenses
for delete using (public.is_business_owner(business_id));

-- =========================
-- Sequential transaction numbering (TRX-0001)
-- =========================
create table if not exists public.business_transaction_counters (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  last_number integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.business_transaction_counters enable row level security;

drop policy if exists btc_select_member on public.business_transaction_counters;
create policy btc_select_member on public.business_transaction_counters
for select using (public.is_business_member(business_id));

create or replace function public.next_transaction_number(p_business_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_seq integer;
  v_candidate text;
begin
  if p_business_id is null then
    raise exception 'business_id tidak boleh null';
  end if;

  loop
    insert into public.business_transaction_counters (business_id, last_number, updated_at)
    values (p_business_id, 1, now())
    on conflict (business_id) do update
      set last_number = public.business_transaction_counters.last_number + 1,
          updated_at = now()
    returning last_number into v_seq;

    v_candidate := 'TRX-' || lpad(v_seq::text, 4, '0');

    exit when not exists (
      select 1
      from public.transactions t
      where t.business_id = p_business_id
        and t.nomor_transaksi = v_candidate
    );
  end loop;

  return v_candidate;
end;
$$;

create or replace function public.assign_transaction_number_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if NEW.nomor_transaksi is null and NEW.business_id is not null then
    NEW.nomor_transaksi := public.next_transaction_number(NEW.business_id);
  end if;
  if NEW.tanggal is null then
    NEW.tanggal := now();
  end if;
  if NEW.created_at is null then
    NEW.created_at := NEW.tanggal;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_assign_transaction_number on public.transactions;
create trigger trg_assign_transaction_number
before insert on public.transactions
for each row
execute function public.assign_transaction_number_trigger();

-- =========================
-- RPCs
-- =========================

-- Buat usaha untuk owner saat registrasi/login bootstrap
create or replace function public.create_business_for_current_user(
  p_nama_usaha text,
  p_nama text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_business_id uuid;
  v_name text;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  -- jika sudah punya usaha, kembalikan yang ada
  select bm.business_id into v_business_id
  from public.business_members bm
  where bm.user_id = v_uid
  order by bm.created_at asc
  limit 1;

  if v_business_id is not null then
    return v_business_id;
  end if;

  v_name := coalesce(nullif(trim(p_nama_usaha), ''), 'KedaiQyu');

  insert into public.businesses (nama_usaha, pemilik_id)
  values (v_name, v_uid)
  returning id into v_business_id;

  insert into public.business_members (business_id, user_id, role)
  values (v_business_id, v_uid, 'owner')
  on conflict (business_id, user_id) do update set role = excluded.role;

  insert into public.profiles (id, nama, email)
  values (
    v_uid,
    coalesce(nullif(trim(p_nama), ''), (select split_part(email,'@',1) from auth.users where id = v_uid)),
    (select email from auth.users where id = v_uid)
  )
  on conflict (id) do update set
    nama = coalesce(excluded.nama, public.profiles.nama),
    email = coalesce(excluded.email, public.profiles.email);

  return v_business_id;
end;
$$;

grant execute on function public.create_business_for_current_user(text, text) to authenticated;

-- Checkout atomik (6 parameter: idempotensi offline + waktu transaksi + nomor urut)
drop function if exists public.checkout_transaction(uuid, jsonb, numeric, text);
drop function if exists public.checkout_transaction(uuid, jsonb, numeric, text, text, timestamptz);

create or replace function public.checkout_transaction(
  p_business_id uuid,
  p_items jsonb,
  p_dibayar numeric,
  p_metode_pembayaran text default 'Tunai',
  p_client_tx_id text default null,
  p_transaction_time timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_tx_id uuid;
  v_nomor text;
  v_existing record;
  v_item jsonb;
  v_pid uuid;
  v_qty int;
  v_product record;
  v_total numeric := 0;
  v_kembalian numeric := 0;
  v_dibayar numeric := 0;
  v_method text := coalesce(nullif(trim(p_metode_pembayaran), ''), 'Tunai');
  v_client_id text := nullif(trim(coalesce(p_client_tx_id, '')), '');
  v_tx_time timestamptz := coalesce(p_transaction_time, now());
begin
  if v_uid is null then raise exception 'Not authenticated'; end if;
  if not public.is_business_member(p_business_id) then
    raise exception 'Tidak memiliki akses ke usaha ini';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Item transaksi kosong';
  end if;

  -- Idempotensi: kunci per (business_id, client_tx_id)
  if v_client_id is not null then
    perform pg_advisory_xact_lock(hashtext(p_business_id::text || ':' || v_client_id));

    select id, nomor_transaksi, client_tx_id, total, dibayar, kembalian,
           metode_pembayaran, status, tanggal, created_at
    into v_existing
    from public.transactions
    where business_id = p_business_id
      and client_tx_id = v_client_id
    limit 1;

    if found then
      return jsonb_build_object(
        'id', v_existing.id,
        'nomor_transaksi', v_existing.nomor_transaksi,
        'client_tx_id', v_existing.client_tx_id,
        'total', v_existing.total,
        'dibayar', v_existing.dibayar,
        'kembalian', v_existing.kembalian,
        'metode_pembayaran', v_existing.metode_pembayaran,
        'status', v_existing.status,
        'tanggal', v_existing.tanggal,
        'created_at', v_existing.created_at,
        'already_synced', true
      );
    end if;
  end if;

  -- hitung total & validasi stok
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_pid := (v_item->>'product_id')::uuid;
    v_qty := coalesce((v_item->>'jumlah')::int, 0);
    if v_qty <= 0 then raise exception 'Jumlah item tidak valid'; end if;

    select id, nama, harga_jual, harga_beli, stok
    into v_product
    from public.products
    where id = v_pid and business_id = p_business_id
    for update;

    if not found then raise exception 'Produk tidak ditemukan'; end if;
    if coalesce(v_product.stok,0) < v_qty then
      raise exception 'Stok produk "%" tidak cukup', v_product.nama;
    end if;
    v_total := v_total + (coalesce(v_product.harga_jual,0) * v_qty);
  end loop;

  if lower(v_method) = 'tunai' then
    v_dibayar := coalesce(p_dibayar, 0);
    if v_dibayar < v_total then raise exception 'Pembayaran kurang'; end if;
    v_kembalian := v_dibayar - v_total;
  else
    v_dibayar := v_total;
    v_kembalian := 0;
  end if;

  -- Terbitkan nomor transaksi atomik untuk toko ini
  v_nomor := public.next_transaction_number(p_business_id);

  insert into public.transactions (
    business_id, user_id, nomor_transaksi, client_tx_id,
    total, dibayar, kembalian, metode_pembayaran, status, tanggal, created_at
  ) values (
    p_business_id, v_uid, v_nomor, v_client_id,
    v_total, v_dibayar, v_kembalian, v_method, 'berhasil', v_tx_time, v_tx_time
  ) returning id into v_tx_id;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_pid := (v_item->>'product_id')::uuid;
    v_qty := coalesce((v_item->>'jumlah')::int, 0);

    select id, nama, harga_jual, harga_beli, stok
    into v_product
    from public.products
    where id = v_pid and business_id = p_business_id
    for update;

    insert into public.transaction_details (
      transaction_id, product_id, nama_produk, harga, jumlah, subtotal, harga_modal, keuntungan
    ) values (
      v_tx_id,
      v_pid,
      v_product.nama,
      coalesce(v_product.harga_jual,0),
      v_qty,
      coalesce(v_product.harga_jual,0) * v_qty,
      coalesce(v_product.harga_beli,0),
      (coalesce(v_product.harga_jual,0) - coalesce(v_product.harga_beli,0)) * v_qty
    );

    update public.products
    set stok = greatest(0, coalesce(stok,0) - v_qty)
    where id = v_pid;

    insert into public.stock_movements (
      business_id, product_id, user_id, jenis, jumlah, keterangan, tanggal, created_at
    ) values (
      p_business_id, v_pid, v_uid, 'penjualan', -v_qty, 'Penjualan transaksi ' || v_nomor, v_tx_time, now()
    );
  end loop;

  return jsonb_build_object(
    'id', v_tx_id,
    'nomor_transaksi', v_nomor,
    'client_tx_id', v_client_id,
    'total', v_total,
    'dibayar', v_dibayar,
    'kembalian', v_kembalian,
    'metode_pembayaran', v_method,
    'status', 'berhasil',
    'tanggal', v_tx_time,
    'created_at', v_tx_time,
    'already_synced', false
  );
end;
$$;

grant execute on function public.checkout_transaction(uuid, jsonb, numeric, text, text, timestamptz) to authenticated;

-- Kelola anggota kasir
create or replace function public.list_business_members(p_business_id uuid)
returns table (
  member_id uuid,
  user_id uuid,
  role text,
  nama text,
  email text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_business_member(p_business_id) then
    raise exception 'Tidak memiliki akses';
  end if;

  return query
  select
    bm.id as member_id,
    bm.user_id,
    bm.role,
    p.nama,
    p.email,
    bm.created_at
  from public.business_members bm
  left join public.profiles p on p.id = bm.user_id
  where bm.business_id = p_business_id
  order by case when bm.role = 'owner' then 0 else 1 end, bm.created_at asc;
end;
$$;

grant execute on function public.list_business_members(uuid) to authenticated;

create or replace function public.add_cashier_to_business(p_business_id uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid;
  v_email text := lower(trim(coalesce(p_email, '')));
begin
  if v_uid is null then raise exception 'Not authenticated'; end if;
  if not public.is_business_owner(p_business_id) then
    raise exception 'Hanya owner yang dapat menambah kasir';
  end if;
  if v_email = '' then raise exception 'Email/username tidak valid'; end if;

  -- cari di profiles.email dulu
  select p.id into v_target
  from public.profiles p
  where lower(p.email) = v_email
  limit 1;

  -- fallback cari di auth.users
  if v_target is null then
    select u.id into v_target
    from auth.users u
    where lower(u.email) = v_email
    limit 1;
  end if;

  if v_target is null then
    raise exception 'Akun tidak ditemukan. Pastikan kasir sudah terdaftar.';
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (p_business_id, v_target, 'cashier')
  on conflict (business_id, user_id) do update set role = excluded.role;

  -- pastikan profile ada
  insert into public.profiles (id, email, nama)
  select u.id, u.email, coalesce(u.raw_user_meta_data->>'nama', split_part(u.email,'@',1))
  from auth.users u where u.id = v_target
  on conflict (id) do update
    set email = coalesce(excluded.email, public.profiles.email),
        nama = coalesce(public.profiles.nama, excluded.nama);
end;
$$;

grant execute on function public.add_cashier_to_business(uuid, text) to authenticated;

create or replace function public.remove_business_member(p_business_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  if not public.is_business_owner(p_business_id) then
    raise exception 'Hanya owner yang dapat menghapus anggota';
  end if;

  select role into v_role
  from public.business_members
  where business_id = p_business_id and user_id = p_user_id;

  if v_role is null then
    raise exception 'Anggota tidak ditemukan';
  end if;
  if v_role = 'owner' then
    raise exception 'Owner tidak dapat dihapus';
  end if;

  delete from public.business_members
  where business_id = p_business_id and user_id = p_user_id;
end;
$$;

grant execute on function public.remove_business_member(uuid, uuid) to authenticated;

-- Selesai
select 'KedaiQyu supabase_setup.sql applied' as status;
