-- Access roles fail closed; hierarchy set up; small data clean-up.
--
-- 1. A signed-in account with no user_access_roles row used to count as
--    'admin' (full access). New logins never got a row (the designation sync
--    only updated existing rows), so Kishore — invited 9 Dec 2026 — had
--    management-level data access. Now:
--      • no row → 'executive' for signed-in users (server / system work with
--        no signed-in user keeps 'admin', as before);
--      • a new login gets a row at once, from its employee profile;
--      • the designation sync inserts the row when it is missing;
--      • every login without a row gets one now.
-- 2. Role Hierarchy on; Devaraj → Reporting Manager; Kishore reports to him.
-- 3. Lead 182 ("Anna Nagar 5 Acre", a training lead) deleted; the Marketing
--    rates typed inside Total Saleable Area on #16 and #66 moved to the
--    Rate per Sq. Ft. line (only if the text is still as it was).

-- ── 1. Access roles ──────────────────────────────────────────────────────
create or replace function public.current_access_role()
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select case
    when auth.uid() is null then 'admin'
    else coalesce(
      (select role from public.user_access_roles where user_id = auth.uid()),
      'executive')
  end;
$$;

create or replace function public.sync_access_role_from_designation()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid;
  want text;
begin
  select id into uid from auth.users
  where lower(email) = lower(trim(new.email)) limit 1;
  if uid is null then
    return new;
  end if;
  want := case
    when new.designation in ('Reporting Manager', 'Head') and new.status = 'active'
      then 'manager'
    else 'executive'
  end;
  -- Admin rows are never touched.
  insert into public.user_access_roles (user_id, role, notes)
  values (uid, want, 'From the employee profile')
  on conflict (user_id) do update
    set role = excluded.role, updated_at = now()
    where public.user_access_roles.role in ('executive', 'manager')
      and public.user_access_roles.role <> excluded.role;
  return new;
end;
$$;

create or replace function public.access_role_for_new_login()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  want text := 'executive';
begin
  select case
           when p.designation in ('Reporting Manager', 'Head') and p.status = 'active'
             then 'manager'
           else 'executive'
         end
    into want
    from public.employee_profiles p
   where lower(p.email) = lower(new.email)
   limit 1;
  insert into public.user_access_roles (user_id, role, notes)
  values (new.id, coalesce(want, 'executive'), 'New login')
  on conflict (user_id) do nothing;
  return new;
end;
$$;

revoke all on function public.access_role_for_new_login()
  from public, anon, authenticated;

drop trigger if exists trg_auth_users_access_role on auth.users;
create trigger trg_auth_users_access_role
  after insert on auth.users
  for each row execute function public.access_role_for_new_login();

insert into public.user_access_roles (user_id, role, notes)
select u.id,
       case
         when p.designation in ('Reporting Manager', 'Head') and p.status = 'active'
           then 'manager'
         else 'executive'
       end,
       'Backfill: login had no access role'
  from auth.users u
  left join public.employee_profiles p on lower(p.email) = lower(u.email)
 where not exists (select 1 from public.user_access_roles r where r.user_id = u.id);

-- ── 2. Hierarchy ─────────────────────────────────────────────────────────
update public.app_settings
   set value = 'true'::jsonb, updated_by = 'Management', updated_at = now()
 where key = 'role_hierarchy';

update public.employee_profiles
   set designation = 'Reporting Manager', updated_at = now()
 where lower(email) = 'devaraj@fomrahousing.in';

update public.employee_profiles
   set reports_to = 'devaraj@fomrahousing.in', updated_at = now()
 where lower(email) = 'kishore@fomrahousing.in';

-- ── 3. Clean-up ──────────────────────────────────────────────────────────
do $$
begin
  if exists (select 1 from public.land_leads
              where id = '182' and lead_name = 'Anna Nagar 5 Acre') then
    delete from public.notifications where lead_id = '182';
    delete from public.lead_infra_scores where lead_id = '182';
    delete from public.land_leads where id = '182';
    insert into public.audit_logs
      (id, user_name, action, entity_type, entity_id, field, old_value,
       new_value, module, lead_id, executive_name)
    values
      (gen_random_uuid()::text, 'Management (training lead removed on request)',
       'delete', 'lead', '182', 'lead', '182', '', 'Lead', '182', 'Saurabh');
  end if;
end $$;

update public.land_leads
   set access_details = E'Marketing\nTotal Saleable Area: 545000\nRate per Sq. Ft.: ₹1,450\nAdvance Amount: 10\nTime Period: 1 year time'
 where id = '16'
   and access_details = E'Marketing\nTotal Saleable Area: 545000/1450 per sqft\nAdvance Amount: 10\nTime Period: 1 year time';

update public.land_leads
   set access_details = E'Marketing\nTotal Saleable Area: 30000\nRate per Sq. Ft.: ₹2,000'
 where id = '66'
   and access_details = E'Marketing\nTotal Saleable Area: 30000 @ 2000 psf';
