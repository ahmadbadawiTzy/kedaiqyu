begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(4);

insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-000000000101', 'deleting-owner@example.test'),
  ('00000000-0000-4000-8000-000000000102', 'retained-cashier@example.test');
insert into public.businesses (id, nama_usaha, pemilik_id)
values ('00000000-0000-4000-8000-000000000103', 'Shared shop', '00000000-0000-4000-8000-000000000101');
insert into public.business_members (business_id, user_id, role)
values ('00000000-0000-4000-8000-000000000103', '00000000-0000-4000-8000-000000000102', 'cashier');
insert into public.expenses (business_id, user_id, nama_pengeluaran)
values ('00000000-0000-4000-8000-000000000103', '00000000-0000-4000-8000-000000000101', 'Shared business expense');

select result->>'request_id' as request_id, result->>'claim' as claim
from public.begin_account_deletion('00000000-0000-4000-8000-000000000101') result \gset
select is(
  public.begin_account_deletion('00000000-0000-4000-8000-000000000101')->>'status',
  'pending', 'A concurrent request reuses the existing deletion'
);
select lives_ok(format('select public.finish_account_deletion(%L, %L)', :'request_id', :'claim'),
  'The deletion transaction finishes successfully');
select ok(
  not exists (select from auth.users where id = '00000000-0000-4000-8000-000000000101')
  and exists (select from public.business_members where user_id = '00000000-0000-4000-8000-000000000102'),
  'The deleting owner is removed and the other member is retained'
);
select ok(
  exists (select from public.expenses where business_id = '00000000-0000-4000-8000-000000000103' and user_id is null)
  and exists (select from public.businesses where id = '00000000-0000-4000-8000-000000000103' and pemilik_id is null),
  'Shared business data is retained without references to the deleted account'
);

select * from finish();
rollback;
