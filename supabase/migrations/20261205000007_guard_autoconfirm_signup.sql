begin;

-- An unverified email must not be used to assign staff membership.
revoke execute on function public.add_cashier_to_business(uuid, text)
from public, anon, authenticated;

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

    IF length(p_username) < 3 THEN
        RAISE EXCEPTION 'Username minimal 3 karakter.';
    END IF;

    IF length(p_password) < 6 THEN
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
        recovery_token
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

    -- 8. Tautkan langsung ke tabel business_members sebagai kasir
    INSERT INTO public.business_members (business_id, user_id, role)
    VALUES (p_business_id, v_user_id, 'cashier')
    ON CONFLICT (business_id, user_id) DO UPDATE
    SET role = 'cashier';

    RETURN jsonb_build_object(
        'success', true,
        'user_id', v_user_id,
        'username', p_username,
        'email', v_email,
        'nama', p_nama
    );
END;
$$;

revoke execute on function public.create_cashier_account(uuid, text, text, text)
from public, anon;
grant execute on function public.create_cashier_account(uuid, text, text, text)
to authenticated;

-- The owner provisioning RPC marks new managed cashier accounts in trusted app metadata.
create or replace function public.guard_managed_cashier_email()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.email is not distinct from old.email then
      return new;
    end if;
  end if;

  if split_part(lower(new.email), '@', 2) in ('cashier.kedaiqyu.app', 'cashier.kedaiqyu.local')
     and new.raw_app_meta_data->>'kedaiqyu_managed_cashier' is distinct from 'true' then
    raise check_violation using message = 'Alamat email ini dikhususkan untuk akun kasir yang dibuat oleh owner';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_managed_cashier_email on auth.users;
create trigger trg_guard_managed_cashier_email
before insert or update of email on auth.users
for each row execute function public.guard_managed_cashier_email();

revoke all on function public.guard_managed_cashier_email() from public, anon, authenticated;

commit;
