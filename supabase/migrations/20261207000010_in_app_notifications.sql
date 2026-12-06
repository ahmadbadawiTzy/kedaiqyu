-- ============================================================================
-- KEDAIQYU: IN-APP NOTIFICATIONS WITH STRICT OWNER / CASHIER RBAC
-- ============================================================================
begin;

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  recipient_user_id uuid not null references auth.users(id) on delete cascade,
  target_role text not null check (target_role in ('owner', 'cashier')),
  type text not null check (
    type in (
      'low_stock',
      'out_of_stock',
      'offline_pending',
      'sync_failed',
      'sync_success',
      'transaction_info'
    )
  ),
  title text not null,
  body text not null,
  dedup_key text not null,
  metadata jsonb not null default '{}'::jsonb,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists idx_notifications_dedup
  on public.notifications (business_id, recipient_user_id, dedup_key);

create index if not exists idx_notifications_recipient_feed
  on public.notifications (recipient_user_id, business_id, is_read, created_at desc);

alter table public.notifications enable row level security;

drop policy if exists notifications_select_own on public.notifications;
create policy notifications_select_own
on public.notifications
for select
to authenticated
using (
  recipient_user_id = (select auth.uid())
  and public.is_business_member(business_id)
  and (
    (target_role = 'owner' and public.is_business_owner(business_id))
    or (target_role = 'cashier' and not public.is_business_owner(business_id))
  )
);

drop policy if exists notifications_update_own on public.notifications;
create policy notifications_update_own
on public.notifications
for update
to authenticated
using (
  recipient_user_id = (select auth.uid())
  and public.is_business_member(business_id)
)
with check (
  recipient_user_id = (select auth.uid())
  and public.is_business_member(business_id)
);

drop policy if exists notifications_delete_own on public.notifications;
create policy notifications_delete_own
on public.notifications
for delete
to authenticated
using (
  recipient_user_id = (select auth.uid())
  and public.is_business_member(business_id)
);

-- Tidak ada direct INSERT dari client; semua insert melalui trigger / RPC SECURITY DEFINER.
revoke insert on public.notifications from anon, authenticated;

-- ── Helper internal: sinkronkan notifikasi stok untuk 1 produk (Owner only) ──
create or replace function public._upsert_product_stock_notification(
  p_business_id uuid,
  p_product_id uuid,
  p_product_name text,
  p_stok integer,
  p_reset_read_if_exists boolean default true
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner_id uuid;
  v_type text;
  v_title text;
  v_body text;
  v_dedup text;
  v_other_dedup text;
begin
  select b.pemilik_id into v_owner_id
  from public.businesses b
  where b.id = p_business_id;

  if v_owner_id is null then
    return;
  end if;

  if coalesce(p_stok, 0) <= 0 then
    v_type := 'out_of_stock';
    v_title := 'Stok Produk Habis';
    v_body := format('Stok "%s" telah habis (0). Segera lakukan pengisian ulang.', p_product_name);
    v_dedup := format('stock:%s:out', p_product_id);
    v_other_dedup := format('stock:%s:low', p_product_id);
  elsif p_stok <= 5 then
    v_type := 'low_stock';
    v_title := 'Stok Produk Menipis';
    v_body := format('Stok "%s" tersisa %s unit.', p_product_name, p_stok);
    v_dedup := format('stock:%s:low', p_product_id);
    v_other_dedup := format('stock:%s:out', p_product_id);
  else
    delete from public.notifications
    where business_id = p_business_id
      and recipient_user_id = v_owner_id
      and dedup_key in (
        format('stock:%s:low', p_product_id),
        format('stock:%s:out', p_product_id)
      );
    return;
  end if;

  delete from public.notifications
  where business_id = p_business_id
    and recipient_user_id = v_owner_id
    and dedup_key = v_other_dedup;

  if p_reset_read_if_exists then
    insert into public.notifications (
      business_id, recipient_user_id, target_role, type,
      title, body, dedup_key, metadata, is_read, read_at, updated_at
    ) values (
      p_business_id, v_owner_id, 'owner', v_type,
      v_title, v_body, v_dedup,
      jsonb_build_object('product_id', p_product_id, 'stok', p_stok),
      false, null, now()
    )
    on conflict (business_id, recipient_user_id, dedup_key)
    do update set
      title = excluded.title,
      body = excluded.body,
      metadata = excluded.metadata,
      is_read = false,
      read_at = null,
      updated_at = now();
  else
    insert into public.notifications (
      business_id, recipient_user_id, target_role, type,
      title, body, dedup_key, metadata
    ) values (
      p_business_id, v_owner_id, 'owner', v_type,
      v_title, v_body, v_dedup,
      jsonb_build_object('product_id', p_product_id, 'stok', p_stok)
    )
    on conflict (business_id, recipient_user_id, dedup_key)
    do nothing;
  end if;
end;
$$;

create or replace function public.trg_notify_product_stock_fn()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if TG_OP = 'INSERT' then
    if coalesce(NEW.stok, 0) <= 5 then
      perform public._upsert_product_stock_notification(
        NEW.business_id, NEW.id, NEW.nama, coalesce(NEW.stok, 0), true
      );
    end if;
  elsif TG_OP = 'UPDATE' then
    if NEW.stok is distinct from OLD.stok or NEW.nama is distinct from OLD.nama then
      perform public._upsert_product_stock_notification(
        NEW.business_id, NEW.id, NEW.nama, coalesce(NEW.stok, 0),
        (NEW.stok is distinct from OLD.stok)
      );
    end if;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_notify_product_stock on public.products;
create trigger trg_notify_product_stock
after insert or update of stok, nama on public.products
for each row execute function public.trg_notify_product_stock_fn();

-- ── RPC: Sinkronisasi awal notifikasi stok untuk Owner (idempoten, no-reset) ──
create or replace function public.sync_owner_stock_notifications(p_business_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prod record;
  v_count integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Pengguna belum terautentikasi';
  end if;
  if not public.is_business_owner(p_business_id) then
    return 0;
  end if;

  for v_prod in
    select id, nama, stok
    from public.products
    where business_id = p_business_id
      and coalesce(stok, 0) <= 5
  loop
    perform public._upsert_product_stock_notification(
      p_business_id, v_prod.id, v_prod.nama, coalesce(v_prod.stok, 0), false
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

-- ── RPC: Catat notifikasi hasil sinkronisasi / transaksi milik sendiri ──
create or replace function public.record_user_notification(
  p_business_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_dedup_key text,
  p_metadata jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Pengguna belum terautentikasi';
  end if;
  if not public.is_business_member(p_business_id) then
    raise exception 'Akses ditolak untuk toko ini';
  end if;
  if p_type not in ('sync_success', 'transaction_info') then
    raise exception 'Tipe notifikasi tidak diizinkan dari klien';
  end if;

  v_role := case
    when public.is_business_owner(p_business_id) then 'owner'
    else 'cashier'
  end;

  insert into public.notifications (
    business_id, recipient_user_id, target_role, type,
    title, body, dedup_key, metadata
  ) values (
    p_business_id, v_uid, v_role, p_type,
    left(trim(p_title), 140),
    left(trim(p_body), 500),
    left(trim(p_dedup_key), 180),
    coalesce(p_metadata, '{}'::jsonb)
  )
  on conflict (business_id, recipient_user_id, dedup_key)
  do update set
    title = excluded.title,
    body = excluded.body,
    metadata = excluded.metadata,
    updated_at = now()
  returning id into v_id;

  return v_id;
end;
$$;

-- ── RPC: Tandai semua notifikasi persisten milik user di toko ini sudah dibaca ──
create or replace function public.mark_all_notifications_read(p_business_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'Pengguna belum terautentikasi';
  end if;
  if not public.is_business_member(p_business_id) then
    return 0;
  end if;

  update public.notifications
  set is_read = true,
      read_at = coalesce(read_at, now()),
      updated_at = now()
  where business_id = p_business_id
    and recipient_user_id = v_uid
    and is_read = false
    and (
      (target_role = 'owner' and public.is_business_owner(p_business_id))
      or (target_role = 'cashier' and not public.is_business_owner(p_business_id))
    );

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$$;

revoke all on function public._upsert_product_stock_notification(uuid, uuid, text, integer, boolean) from public, anon, authenticated;
revoke all on function public.trg_notify_product_stock_fn() from public, anon, authenticated;
grant execute on function public.sync_owner_stock_notifications(uuid) to authenticated;
grant execute on function public.record_user_notification(uuid, text, text, text, text, jsonb) to authenticated;
grant execute on function public.mark_all_notifications_read(uuid) to authenticated;

commit;
