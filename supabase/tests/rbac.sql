begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(4);

insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-000000000001', 'owner-rbac@example.test'),
  ('00000000-0000-4000-8000-000000000002', 'cashier-rbac@example.test'),
  ('00000000-0000-4000-8000-000000000003', 'other-rbac@example.test');

insert into public.businesses (id, nama_usaha, pemilik_id) values
  ('00000000-0000-4000-8000-000000000010', 'RBAC', '00000000-0000-4000-8000-000000000001'),
  ('00000000-0000-4000-8000-000000000011', 'Other', '00000000-0000-4000-8000-000000000003');
insert into public.business_members (business_id, user_id, role) values
  ('00000000-0000-4000-8000-000000000010', '00000000-0000-4000-8000-000000000002', 'cashier');

insert into public.transactions (id, business_id, user_id, total) values
  ('00000000-0000-4000-8000-000000000020', '00000000-0000-4000-8000-000000000010', '00000000-0000-4000-8000-000000000002', 100),
  ('00000000-0000-4000-8000-000000000021', '00000000-0000-4000-8000-000000000010', '00000000-0000-4000-8000-000000000001', 200),
  ('00000000-0000-4000-8000-000000000022', '00000000-0000-4000-8000-000000000011', '00000000-0000-4000-8000-000000000003', 300);
update public.transactions
set client_tx_id = 'rbac-owner-checkout'
where id = '00000000-0000-4000-8000-000000000021';
insert into public.transaction_details (transaction_id, nama_produk, jumlah, harga_modal, keuntungan)
values ('00000000-0000-4000-8000-000000000020', 'Item', 1, 70, 30);

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000002';
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","user_metadata":{"role":"owner","business_id":"00000000-0000-4000-8000-000000000010"}}';

do $$
begin
  if public.is_business_owner('00000000-0000-4000-8000-000000000010') then
    raise exception 'Editable metadata was treated as authentication for owner';
  end if;
  if (select count(*) from public.transactions) <> 1 then
    raise exception 'Cashier must see only their own transactions';
  end if;
  if (select count(jumlah) from public.transaction_details) <> 1 then
    raise exception 'Cashier must retain receipt access';
  end if;
  if has_column_privilege(current_user, 'public.transaction_details', 'harga_modal', 'SELECT')
     or has_column_privilege(current_user, 'public.transaction_details', 'keuntungan', 'SELECT') then
    raise exception 'Cashier has access to financial columns';
  end if;
  if exists (
    select 1 from public.owner_transaction_details('00000000-0000-4000-8000-000000000020')
  ) then
    raise exception 'Cashier can read owner transaction details';
  end if;
  if (public.get_today_stats('00000000-0000-4000-8000-000000000010')->>'total_omset')::numeric <> 100 then
    raise exception 'Cashier statistics include sales by another user';
  end if;
  begin
    perform public.checkout_transaction(
      '00000000-0000-4000-8000-000000000010',
      '[{}]'::jsonb, 200, 'Tunai', 'rbac-owner-checkout'
    );
    raise exception 'Checkout retry returned another user''s transaction';
  exception when insufficient_privilege then
    null;
  end;
  if (select count(*) from public.business_members) <> 1 then
    raise exception 'Cashier must see only their own membership';
  end if;
  begin
    perform public.list_business_members('00000000-0000-4000-8000-000000000010');
    raise exception 'Cashier can list business members';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

reset role;
select pass('Cashier can read only their own receipts and statistics');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000001';
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001"}';

do $$
begin
  if (select count(*) from public.transactions) <> 2 then
    raise exception 'Owner must see all transactions in their own business';
  end if;
  if (select harga_modal from public.owner_transaction_details('00000000-0000-4000-8000-000000000020')) is distinct from 70 then
    raise exception 'Owner lost financial details';
  end if;
  if (public.get_today_stats('00000000-0000-4000-8000-000000000010')->>'total_omset')::numeric <> 300 then
    raise exception 'Owner lost business-wide statistics';
  end if;
  if (select count(*) from public.list_business_members('00000000-0000-4000-8000-000000000010')) <> 2 then
    raise exception 'Owner lost member list';
  end if;
  delete from public.business_members where role = 'owner';
  if found then
    raise exception 'Owner membership was deleted';
  end if;
  if has_table_privilege(current_user, 'public.business_members', 'INSERT')
     or has_table_privilege(current_user, 'public.business_members', 'UPDATE') then
    raise exception 'Membership can be written directly instead of using an authorized RPC';
  end if;
  begin
    perform public.add_cashier_to_business('00000000-0000-4000-8000-000000000010', 'owner-rbac@example.test');
    raise exception 'Email-based staff linking is still executable';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

reset role;
select pass('Owner retains business access and protected membership');
do $$
begin
  begin
    insert into auth.users (id, email, raw_user_meta_data)
    values (gen_random_uuid(), 'forged@cashier.kedaiqyu.app', '{"kedaiqyu_managed_cashier":true}');
    raise exception 'Public signup can reserve a managed cashier address';
  exception when check_violation then
    null;
  end;
end;
$$;

set local role authenticated;
select result->>'user_id' as invite_user, result->>'code' as invite_code
from public.create_cashier_account(
  '00000000-0000-4000-8000-000000000010', 'local-rbac-cashier', 'test-fixture-only', 'RBAC Cashier'
) as result \gset

reset role;
select ok(
  exists(select from auth.users where id = :'invite_user'::uuid)
  and not exists(select from public.business_members where user_id = :'invite_user'::uuid),
  'Owner provisions a pending cashier without active membership'
);

update kedaiqyu_private.cashier_invitations
set expires_at = now() - interval '1 minute'
where user_id = :'invite_user'::uuid;

set local role authenticated;
select set_config('request.jwt.claim.sub', :'invite_user', true) as invite_claim \gset
select set_config('request.jwt.claims', json_build_object('sub', :'invite_user'::text)::text, true) as invite_claims \gset
select public.redeem_cashier_invitation(:'invite_code', true)->>'status' as invite_result \gset
reset role;
select is(:'invite_result'::text, 'invalid'::text, 'Expired invitation is refused');
select * from finish();
rollback;
