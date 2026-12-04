-- KedaiQyu: hardening lanjutan - cabut hak anon pada tabel bisnis.
-- Aplikasi ini mewajibkan login (authenticated). Anon tidak boleh akses data bisnis.
-- Idempoten dan aman dijalankan ulang.

begin;

do $$
declare
  t text;
begin
  foreach t in array array[
    'public.profiles',
    'public.businesses',
    'public.business_members',
    'public.categories',
    'public.products',
    'public.transactions',
    'public.transaction_details',
    'public.stock_movements',
    'public.expenses',
    'public.business_transaction_counters'
  ]
  loop
    if to_regclass(t) is not null then
      execute format('revoke all privileges on table %s from anon', t);
    end if;
  end loop;
end;
$$;

-- Pastikan authenticated tetap punya akses yang dibutuhkan (RLS tetap jadi pembatas baris).
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.businesses to authenticated;
grant select, insert, update, delete on public.business_members to authenticated;
grant select, insert, update, delete on public.categories to authenticated;
-- products: SELECT kolom aman saja (harga_beli tetap tercabut oleh migration hardening)
revoke all privileges on table public.products from authenticated;
grant select (id, business_id, kategori_id, nama, harga_jual, stok, satuan, gambar_url, created_at) on public.products to authenticated;
grant insert, update, delete on public.products to authenticated;
grant select, update on public.transactions to authenticated;
grant select on public.transaction_details to authenticated;
grant select on public.stock_movements to authenticated;
grant select, insert, update, delete on public.expenses to authenticated;
grant select on public.business_transaction_counters to authenticated;

commit;
