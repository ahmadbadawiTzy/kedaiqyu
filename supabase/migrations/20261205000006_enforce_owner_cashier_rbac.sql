begin;

drop policy business_members_select_member on public.business_members;
create policy business_members_select_member on public.business_members
for select to authenticated using (
  user_id = (select auth.uid()) or public.is_business_owner(business_id)
);

drop policy business_members_insert_owner on public.business_members;
create policy business_members_insert_owner on public.business_members
for insert to authenticated with check (
  role = 'cashier' and public.is_business_owner(business_id)
);

drop policy business_members_update_owner on public.business_members;
create policy business_members_update_owner on public.business_members
for update to authenticated
using (role = 'cashier' and public.is_business_owner(business_id))
with check (role = 'cashier' and public.is_business_owner(business_id));

drop policy business_members_delete_owner on public.business_members;
create policy business_members_delete_owner on public.business_members
for delete to authenticated using (
  role = 'cashier' and public.is_business_owner(business_id)
);

-- Privileged account RPCs also use upserts on memberships.
create function public.protect_owner_membership()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.role is distinct from old.role
     or new.business_id is distinct from old.business_id
     or new.user_id is distinct from old.user_id then
    raise check_violation using message = 'Keanggotaan owner tidak dapat diubah';
  end if;
  return new;
end;
$$;

create trigger trg_protect_owner_membership
before update on public.business_members
for each row when (old.role = 'owner')
execute function public.protect_owner_membership();

revoke all on function public.protect_owner_membership() from public, anon, authenticated;

-- Ownership is assigned on creation by the existing membership trigger.
revoke update on public.businesses from public, anon, authenticated;
grant update (nama_usaha) on public.businesses to authenticated;

drop policy transactions_select_member on public.transactions;
create policy transactions_select_member on public.transactions
for select to authenticated using (
  public.is_business_owner(business_id)
  or (user_id = (select auth.uid()) and public.is_business_member(business_id))
);

-- Detail rows inherit the visibility of their parent transaction through RLS.
drop policy transaction_details_select_member on public.transaction_details;
create policy transaction_details_select_member on public.transaction_details
for select to authenticated using (
  exists (select 1 from public.transactions t where t.id = transaction_details.transaction_id)
);

revoke select on public.transaction_details from public, anon, authenticated;
revoke select (harga_modal, keuntungan) on public.transaction_details from public, anon, authenticated;
grant select (id, transaction_id, product_id, nama_produk, harga, jumlah, subtotal, created_at)
on public.transaction_details to authenticated;

create function public.owner_transaction_details(p_transaction_id uuid)
returns setof public.transaction_details
language sql
stable
security definer
set search_path = ''
as $$
  select detail.*
  from public.transaction_details detail
  join public.transactions t on t.id = detail.transaction_id
  where t.id = p_transaction_id
    and public.is_business_owner(t.business_id);
$$;

revoke all on function public.owner_transaction_details(uuid) from public, anon;
grant execute on function public.owner_transaction_details(uuid) to authenticated;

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
  if not public.is_business_owner(p_business_id) then
    raise insufficient_privilege using message = 'Hanya owner yang dapat melihat daftar anggota';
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

create or replace function public.get_today_stats(p_business_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_owner boolean := public.is_business_owner(p_business_id);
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
    and (v_is_owner or user_id = auth.uid())
    and status = 'berhasil'
    and tanggal >= v_start
    and tanggal < v_end;

  select coalesce(sum(td.jumlah), 0)
  into v_items
  from public.transaction_details td
  join public.transactions t on t.id = td.transaction_id
  where t.business_id = p_business_id
    and (v_is_owner or t.user_id = auth.uid())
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

    select id, user_id, nomor_transaksi, client_tx_id, total, dibayar, kembalian,
           metode_pembayaran, status, tanggal, created_at
    into v_existing
    from public.transactions
    where business_id = p_business_id
      and client_tx_id = v_client_id
    limit 1;

    if found then
      if v_existing.user_id is distinct from v_uid
         and not public.is_business_owner(p_business_id) then
        raise insufficient_privilege using message = 'Tidak memiliki akses ke transaksi ini';
      end if;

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

commit;
