-- ==============================================================================
-- SCRIPT SQL: FUNCTION BUAT AKUN KASIR INSTAN (BEBAS EMAIL RATE LIMIT)
-- ==============================================================================
-- Jalankan script ini di Supabase Dashboard:
-- SQL Editor -> New Query -> Paste script ini -> Klik RUN
-- ==============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE OR REPLACE FUNCTION create_cashier_account(
    p_business_id UUID,
    p_username TEXT,
    p_password TEXT,
    p_nama TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
    v_user_id UUID;
    v_email TEXT;
    v_is_owner BOOLEAN;
BEGIN
    -- 1. Validasi: Pastikan pemanggil adalah Owner dari usaha tersebut
    SELECT EXISTS (
        SELECT 1 FROM public.businesses 
        WHERE id = p_business_id AND pemilik_id = auth.uid()
    ) OR EXISTS (
        SELECT 1 FROM public.business_members 
        WHERE business_id = p_business_id AND user_id = auth.uid() AND role IN ('owner', 'admin')
    ) INTO v_is_owner;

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
        jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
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
        provider,
        last_sign_in_at,
        created_at,
        updated_at
    ) VALUES (
        gen_random_uuid(),
        v_user_id,
        jsonb_build_object('sub', v_user_id::text, 'email', v_email),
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

GRANT EXECUTE ON FUNCTION create_cashier_account(UUID, TEXT, TEXT, TEXT) TO authenticated;
