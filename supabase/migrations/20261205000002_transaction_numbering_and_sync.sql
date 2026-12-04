-- KedaiQyu Migration: Atomic Sequential Transaction Numbering (TRX-0001),
-- Real-Time UTC TIMESTAMPTZ, and Idempotent Offline Sync
-- Jalankan script ini di Supabase Dashboard -> SQL Editor.
-- Aman dijalankan ulang (idempoten) dan TIDAK menghapus atau mereset transaksi lama.

-- 1. Tambah kolom nomor_transaksi dan client_tx_id pada tabel transactions
alter table public.transactions add column if not exists nomor_transaksi text;
alter table public.transactions add column if not exists client_tx_id text;

-- 2. Tabel counter atomik per business_id (menghindari COUNT(*) + 1)
create table if not exists public.business_transaction_counters (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  last_number integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.business_transaction_counters enable row level security;

drop policy if exists btc_select_member on public.business_transaction_counters;
create policy btc_select_member on public.business_transaction_counters
for select using (public.is_business_member(business_id));

-- 3. Backfill transaksi lama yang belum memiliki nomor_transaksi secara berurutan per toko
do $$
declare
  v_biz record;
  v_tx record;
  v_seq integer;
begin
  for v_biz in
    select distinct business_id
    from public.transactions
    where business_id is not null
  loop
    -- Cari nomor urut tertinggi yang sudah ada pada toko ini
    select coalesce(max(
      case
        when nomor_transaksi ~ '^TRX-[0-9]+$'
        then substring(nomor_transaksi from 5)::integer
        else 0
      end
    ), 0)
    into v_seq
    from public.transactions
    where business_id = v_biz.business_id;

    -- Berikan nomor berurutan pada transaksi lama yang nomor_transaksi-nya masih NULL
    for v_tx in
      select id
      from public.transactions
      where business_id = v_biz.business_id
        and nomor_transaksi is null
      order by coalesce(tanggal, created_at, now()) asc, id asc
    loop
      v_seq := v_seq + 1;
      update public.transactions
      set nomor_transaksi = 'TRX-' || lpad(v_seq::text, 4, '0')
      where id = v_tx.id;
    end loop;

    -- Sinkronkan counter toko dengan nomor tertinggi
    insert into public.business_transaction_counters (business_id, last_number, updated_at)
    values (v_biz.business_id, v_seq, now())
    on conflict (business_id) do update
      set last_number = greatest(public.business_transaction_counters.last_number, excluded.last_number),
          updated_at = now();
  end loop;
end;
$$;

-- 4. Index unik per toko untuk mencegah nomor ganda & duplikasi sinkronisasi offline
create unique index if not exists idx_transactions_business_nomor_uniq
  on public.transactions(business_id, nomor_transaksi)
  where nomor_transaksi is not null;

create unique index if not exists idx_transactions_business_client_tx_uniq
  on public.transactions(business_id, client_tx_id)
  where client_tx_id is not null;

-- 5. Fungsi atomik penerbit nomor transaksi berurutan per business_id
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

    -- Pastikan belum terpakai oleh data historis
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

-- 6. Trigger otomatis bila insert ke transactions dilakukan langsung tanpa RPC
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

-- 7. RPC checkout_transaction atomik dengan penomoran berurutan, UTC timestamp,
-- dan idempotensi client_tx_id untuk sinkronisasi offline yang aman.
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

  -- Idempotensi: kunci per (business_id, client_tx_id) agar sync bersamaan tidak menggandakan transaksi/stok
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

  -- Hitung total & kunci baris produk untuk validasi stok bersamaan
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
    if coalesce(v_product.stok, 0) < v_qty then
      raise exception 'Stok produk "%" tidak cukup', v_product.nama;
    end if;
    v_total := v_total + (coalesce(v_product.harga_jual, 0) * v_qty);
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
  )
  returning id into v_tx_id;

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
      coalesce(v_product.harga_jual, 0),
      v_qty,
      coalesce(v_product.harga_jual, 0) * v_qty,
      coalesce(v_product.harga_beli, 0),
      (coalesce(v_product.harga_jual, 0) - coalesce(v_product.harga_beli, 0)) * v_qty
    );

    update public.products
    set stok = greatest(0, coalesce(stok, 0) - v_qty)
    where id = v_pid;

    insert into public.stock_movements (
      business_id, product_id, user_id, jenis, jumlah, keterangan, tanggal, created_at
    ) values (
      p_business_id, v_pid, v_uid, 'penjualan', -v_qty,
      'Penjualan transaksi ' || v_nomor, v_tx_time, now()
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

select 'KedaiQyu migration_transaction_numbering_and_sync.sql applied' as status;
