begin;

create table kedaiqyu_private.account_deletions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,
  claim uuid,
  claim_until timestamptz,
  completed_at timestamptz
);
alter table kedaiqyu_private.account_deletions enable row level security;
revoke all on kedaiqyu_private.account_deletions from public, anon, authenticated;

-- Protect against files being added while Storage removal is in progress.
create function public.account_deletion_allows_upload()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (
    select from kedaiqyu_private.account_deletions d where d.user_id = auth.uid()
  );
$$;
revoke all on function public.account_deletion_allows_upload() from public, anon;
grant execute on function public.account_deletion_allows_upload() to authenticated;
create policy account_deletion_blocks_upload on storage.objects
as restrictive for insert to authenticated
with check (public.account_deletion_allows_upload());
create policy account_deletion_blocks_overwrite on storage.objects
as restrictive for update to authenticated
with check (public.account_deletion_allows_upload());

create function public.begin_account_deletion(p_user uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_request kedaiqyu_private.account_deletions%rowtype;
begin
  insert into kedaiqyu_private.account_deletions (user_id) values (p_user)
  on conflict (user_id) do nothing;
  select * into strict v_request from kedaiqyu_private.account_deletions
  where user_id = p_user for update;
  if v_request.claim_until > clock_timestamp() then
    return jsonb_build_object('request_id', v_request.id, 'status', 'pending');
  end if;
  update kedaiqyu_private.account_deletions
  set claim = gen_random_uuid(), claim_until = clock_timestamp() + interval '3 minutes'
  where id = v_request.id
  returning * into v_request;
  return jsonb_build_object('request_id', v_request.id, 'claim', v_request.claim);
end;
$$;

-- Only remove data for stores that have no other member, invite, or contributor.
create function kedaiqyu_private.exclusive_account_stores(p_user uuid)
returns setof uuid
language sql stable set search_path = ''
as $$
  select b.id from public.businesses b where b.pemilik_id = p_user
    and not exists (select from public.business_members m where m.business_id = b.id and m.user_id <> p_user)
    and not exists (select from kedaiqyu_private.cashier_invitations i where i.business_id = b.id and i.user_id <> p_user)
    and not exists (select from public.transactions t where t.business_id = b.id and t.user_id is distinct from p_user)
    and not exists (select from public.expenses e where e.business_id = b.id and e.user_id is distinct from p_user)
    and not exists (select from public.stock_movements m where m.business_id = b.id and m.user_id is distinct from p_user);
$$;

create function kedaiqyu_private.account_deletion_objects(p_user uuid)
returns table (bucket_id text, name text)
language sql stable set search_path = ''
as $$
  select o.bucket_id, o.name from storage.objects o
  where o.owner_id = p_user::text or o.owner = p_user or (
    o.bucket_id = 'products' and o.owner_id is null and o.owner is null
    and split_part(o.name, '/', 1) in (
      select id::text from kedaiqyu_private.exclusive_account_stores(p_user) as id
    )
  );
$$;

create function public.account_deletion_files(p_id uuid, p_claim uuid)
returns table (bucket_id text, name text)
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid;
begin
  select user_id into strict v_user from kedaiqyu_private.account_deletions
  where id = p_id and claim = p_claim and claim_until > clock_timestamp()
  for update;
  return query
    with batch as materialized (
      select * from kedaiqyu_private.account_deletion_objects(v_user) o
      order by o.bucket_id, o.name limit 100
    ), clear_product_images as (
      update public.products p set gambar_url = null
      where exists (select from batch b
        where b.bucket_id = 'products' and
          right(p.gambar_url, length('/storage/v1/object/public/products/' || b.name))
            = '/storage/v1/object/public/products/' || b.name)
      returning p.id
    )
    select batch.bucket_id, batch.name from batch;
end;
$$;

create function public.finish_account_deletion(p_id uuid, p_claim uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid;
begin
  select user_id into strict v_user from kedaiqyu_private.account_deletions
  where id = p_id and claim = p_claim and claim_until > clock_timestamp()
  for update;
  if exists (select from kedaiqyu_private.account_deletion_objects(v_user)) then
    raise exception 'Storage cleanup is pending';
  end if;

  -- Serialize against writes that reference the account before removing its Auth row.
  perform 1 from auth.users where id = v_user for update;
  delete from public.businesses b
  where b.id in (select kedaiqyu_private.exclusive_account_stores(v_user));

  update public.businesses set pemilik_id = null where pemilik_id = v_user;
  update public.transactions set user_id = null where user_id = v_user;
  update public.stock_movements set user_id = null where user_id = v_user;
  update public.expenses set user_id = null where user_id = v_user;

  delete from auth.users where id = v_user;
  update kedaiqyu_private.account_deletions
  set completed_at = clock_timestamp(), claim = null, claim_until = null
  where id = p_id;
end;
$$;

create function public.release_account_deletion(p_id uuid, p_claim uuid)
returns void
language sql security definer set search_path = ''
as $$
  update kedaiqyu_private.account_deletions set claim = null, claim_until = null
  where id = p_id and claim = p_claim;
$$;

create function public.account_deletion_status(p_id uuid)
returns text
language sql stable security definer set search_path = ''
as $$
  select case when completed_at is null then 'pending' else 'completed' end
  from kedaiqyu_private.account_deletions where id = p_id;
$$;

revoke all on function public.begin_account_deletion(uuid),
  public.account_deletion_files(uuid, uuid), public.finish_account_deletion(uuid, uuid),
  public.release_account_deletion(uuid, uuid), public.account_deletion_status(uuid)
from public, anon, authenticated;
grant execute on function public.begin_account_deletion(uuid),
  public.account_deletion_files(uuid, uuid), public.finish_account_deletion(uuid, uuid),
  public.release_account_deletion(uuid, uuid), public.account_deletion_status(uuid)
to service_role;

commit;
