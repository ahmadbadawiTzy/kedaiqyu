begin;

create schema if not exists kedaiqyu_private;
revoke all on schema kedaiqyu_private from public, anon, authenticated;

create table kedaiqyu_private.cashier_invitations (
  user_id uuid primary key references auth.users(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  code_hash bytea unique,
  expires_at timestamptz,
  cancelled_at timestamptz,
  accepted_at timestamptz,
  failed_attempts integer not null default 0,
  attempt_window timestamptz
);

alter table kedaiqyu_private.cashier_invitations enable row level security;
revoke all on kedaiqyu_private.cashier_invitations from public, anon, authenticated;

-- Membership is written by the business bootstrap or invitation RPCs.
revoke insert, update on public.business_members from public, anon, authenticated;

create function kedaiqyu_private.prevent_cashier_owner_bootstrap()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from auth.users u
    where u.id = new.pemilik_id and (
      u.raw_app_meta_data->>'kedaiqyu_managed_cashier' = 'true'
      or split_part(lower(u.email), '@', 2) in ('cashier.kedaiqyu.app', 'cashier.kedaiqyu.local')
    )
  ) then
    raise insufficient_privilege using message = 'Akun kasir tidak dapat membuat toko';
  end if;
  return new;
end;
$$;

create trigger trg_prevent_cashier_owner_bootstrap
before insert on public.businesses
for each row execute function kedaiqyu_private.prevent_cashier_owner_bootstrap();

create function public.manage_cashier_invitation(
  p_business_id uuid, p_user_id uuid, p_cancel boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, extensions, public
as $$
declare
  v_invitation kedaiqyu_private.cashier_invitations%rowtype;
  v_alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  v_code text;
  v_random bytea;
  v_expires timestamptz;
begin
  if not public.is_business_owner(p_business_id) then
    raise insufficient_privilege using message = 'Hanya owner toko yang dapat mengelola undangan';
  end if;

  select * into v_invitation from kedaiqyu_private.cashier_invitations
  where user_id = p_user_id and business_id = p_business_id for update;

  if not found or v_invitation.accepted_at is not null then
    raise exception 'Undangan tertunda tidak ditemukan';
  end if;

  if p_cancel then
    update kedaiqyu_private.cashier_invitations
    set cancelled_at = now(), code_hash = null
    where user_id = p_user_id;
    return jsonb_build_object('status', 'cancelled');
  end if;

  v_expires := now() + interval '24 hours';
  loop
    v_random := gen_random_bytes(12);
    v_code := '';
    for i in 0..11 loop
      v_code := v_code || substr(v_alphabet, 1 + (get_byte(v_random, i) & 31), 1);
    end loop;
    begin
      update kedaiqyu_private.cashier_invitations
      set code_hash = digest(v_code, 'sha256'), expires_at = v_expires, cancelled_at = null
      where user_id = p_user_id;
      exit;
    exception when unique_violation then
      -- Generate another code in the unlikely event of a collision.
    end;
  end loop;

  return jsonb_build_object(
    'code', substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4),
    'expires_at', v_expires
  );
end;
$$;

create function public.list_cashier_invitations(p_business_id uuid)
returns table (user_id uuid, nama text, username text, expires_at timestamptz, status text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_business_owner(p_business_id) then
    raise insufficient_privilege using message = 'Hanya owner toko yang dapat melihat undangan';
  end if;

  return query select i.user_id, p.nama, split_part(u.email, '@', 1), i.expires_at,
    case
      when i.cancelled_at is not null then 'cancelled'
      when i.expires_at <= now() then 'expired'
      else 'pending'
    end
  from kedaiqyu_private.cashier_invitations i
  join auth.users u on u.id = i.user_id
  left join public.profiles p on p.id = i.user_id
  where i.business_id = p_business_id and i.accepted_at is null
  order by i.expires_at desc;
end;
$$;

create function public.redeem_cashier_invitation(p_code text, p_confirm boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, extensions, public
as $$
declare
  v_uid uuid := auth.uid();
  v_invitation kedaiqyu_private.cashier_invitations%rowtype;
  v_code text;
  v_store text;
  v_now timestamptz;
begin
  select * into v_invitation from kedaiqyu_private.cashier_invitations
  where user_id = v_uid for update;
  if not found then
    return jsonb_build_object('status', 'invalid');
  end if;

  if v_invitation.accepted_at is not null then
    if exists (
      select 1 from public.business_members m
      where m.user_id = v_uid and m.business_id = v_invitation.business_id and m.role = 'cashier'
    ) then
      return jsonb_build_object('status', 'joined', 'business_id', v_invitation.business_id);
    end if;
    return jsonb_build_object('status', 'invalid');
  end if;

  v_now := clock_timestamp();
  if v_invitation.attempt_window is null or v_invitation.attempt_window <= v_now - interval '15 minutes' then
    v_invitation.attempt_window := v_now;
    v_invitation.failed_attempts := 0;
  end if;
  if v_invitation.failed_attempts >= 5 then
    return jsonb_build_object('status', 'limited');
  end if;

  if length(p_code) <= 32 then
    v_code := upper(regexp_replace(p_code, '[[:space:]-]', '', 'g'));
  end if;
  if v_code is null or length(v_code) <> 12 or v_invitation.code_hash is null
     or v_invitation.expires_at <= v_now
     or digest(v_code, 'sha256') <> v_invitation.code_hash then
    update kedaiqyu_private.cashier_invitations
    set failed_attempts = v_invitation.failed_attempts + 1, attempt_window = v_invitation.attempt_window
    where user_id = v_uid;
    return jsonb_build_object('status', 'invalid');
  end if;

  select b.nama_usaha into v_store from public.businesses b where b.id = v_invitation.business_id;
  if p_confirm is distinct from true then
    return jsonb_build_object('status', 'preview', 'business_name', v_store);
  end if;

  insert into public.business_members (business_id, user_id, role)
  values (v_invitation.business_id, v_uid, 'cashier')
  on conflict (business_id, user_id) do nothing;

  update kedaiqyu_private.cashier_invitations
  set accepted_at = v_now, code_hash = null
  where user_id = v_uid;

  return jsonb_build_object('status', 'joined', 'business_id', v_invitation.business_id);
end;
$$;

revoke all on function public.manage_cashier_invitation(uuid, uuid, boolean) from public, anon;
revoke all on function public.list_cashier_invitations(uuid) from public, anon;
revoke all on function public.redeem_cashier_invitation(text, boolean) from public, anon;
grant execute on function public.manage_cashier_invitation(uuid, uuid, boolean) to authenticated;
grant execute on function public.list_cashier_invitations(uuid) to authenticated;
grant execute on function public.redeem_cashier_invitation(text, boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.create_cashier_account(
    p_business_id UUID,
    p_username TEXT,
    p_password TEXT,
    p_nama TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
    v_user_id UUID;
    v_email TEXT;
    v_is_owner BOOLEAN;
BEGIN
    -- 1. Validasi: Pastikan pemanggil adalah Owner dari usaha tersebut
    v_is_owner := public.is_business_owner(p_business_id);

    IF NOT v_is_owner THEN
        RAISE EXCEPTION 'Hanya Owner usaha yang diizinkan membuat akun kasir.';
    END IF;

    -- 2. Format username & email internal
    p_username := lower(trim(p_username));
    v_email := p_username || '@cashier.kedaiqyu.app';

    IF p_username IS NULL OR p_username !~ '^[a-z0-9._-]{3,40}$' THEN
        RAISE EXCEPTION 'Username harus berisi 3–40 huruf, angka, titik, garis bawah atau tanda hubung.';
    END IF;

    IF p_password IS NULL OR length(p_password) < 6 THEN
        RAISE EXCEPTION 'Password minimal 6 karakter.';
    END IF;

    -- 3. Cek apakah email/username sudah pernah terdaftar
    IF EXISTS (SELECT 1 FROM auth.users WHERE email = v_email) THEN
        RAISE EXCEPTION 'Username "%" sudah digunakan. Gunakan username lain.', p_username;
    END IF;

    -- 4. Generate user ID baru
    v_user_id := gen_random_uuid();

    -- 5. Masukkan user langsung ke auth.users (email_confirmed_at aktif, tanpa kirim email!)
    INSERT INTO auth.users (
        instance_id,
        id,
        aud,
        role,
        email,
        encrypted_password,
        email_confirmed_at,
        raw_app_meta_data,
        raw_user_meta_data,
        created_at,
        updated_at,
        confirmation_token,
        recovery_token,
        email_change,
        email_change_token_new
    ) VALUES (
        '00000000-0000-0000-0000-000000000000',
        v_user_id,
        'authenticated',
        'authenticated',
        v_email,
        crypt(p_password, gen_salt('bf')),
        now(),
        jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'kedaiqyu_managed_cashier', true),
        jsonb_build_object('nama', p_nama, 'username', p_username, 'role', 'cashier'),
        now(),
        now(),
        '',
        '',
        '',
        ''
    );

    -- 6. Daftarkan identity di auth.identities agar login standar mengenali user
    INSERT INTO auth.identities (
        id,
        user_id,
        identity_data,
        provider_id,
        provider,
        last_sign_in_at,
        created_at,
        updated_at
    ) VALUES (
        gen_random_uuid(),
        v_user_id,
        jsonb_build_object('sub', v_user_id::text, 'email', v_email),
        v_user_id::text,
        'email',
        now(),
        now(),
        now()
    );

    -- 7. Daftarkan di tabel profiles (role tidak ditulis: otorisasi di business_members)
    INSERT INTO public.profiles (id, nama, email)
    VALUES (v_user_id, p_nama, v_email)
    ON CONFLICT (id) DO UPDATE
    SET nama = EXCLUDED.nama, email = EXCLUDED.email;

    -- Access becomes active only after the authenticated cashier redeems the invitation.
    INSERT INTO kedaiqyu_private.cashier_invitations (user_id, business_id)
    VALUES (v_user_id, p_business_id);

    RETURN public.manage_cashier_invitation(p_business_id, v_user_id)
        || jsonb_build_object('success', true, 'user_id', v_user_id, 'username', p_username);
END;
$$;

-- Repair missing defaults on accounts provisioned by the previous managed-cashier RPC.
update auth.users
set email_change = coalesce(email_change, ''),
    email_change_token_new = coalesce(email_change_token_new, '')
where raw_app_meta_data->>'kedaiqyu_managed_cashier' = 'true'
  and (email_change is null or email_change_token_new is null);

commit;
