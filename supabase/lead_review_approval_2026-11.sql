-- Executives can write a property review too; theirs waits for approval by
-- their Reporting Manager, their Head or Management (any one). Reviews by
-- RM / Head / Management are approved as soon as they are saved, as before.
-- Only approved reviews count as "reviewed" (lists, filters, Needs attention).

alter table public.lead_reviews
  add column if not exists status text not null default 'approved',
  add column if not exists decided_by text not null default '',
  add column if not exists decided_by_email text not null default '',
  add column if not exists decided_at timestamptz,
  add column if not exists reject_reason text not null default '';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'lead_reviews_status_check') then
    alter table public.lead_reviews
      add constraint lead_reviews_status_check
      check (status in ('pending', 'approved', 'rejected'));
  end if;
end $$;

create index if not exists idx_lead_reviews_pending
  on public.lead_reviews (reviewed_at desc) where status = 'pending';

-- Managers / admins record approved reviews as before; anyone who can see
-- the lead may send their own review for approval (pending, undecided).
alter policy "managers record lead_reviews" on public.lead_reviews
  with check (
    public.can_access_lead(lead_id)
    and (
      public.current_access_role() in ('admin', 'manager')
      or (
        status = 'pending'
        and decided_at is null
        and lower(trim(reviewed_by_email)) = lower(coalesce(public.current_user_email(), ''))
      )
    )
  );
-- Approving / rejecting is an update: admins, or a manager (RM / Head) who
-- can see the lead (their team's), as the existing update policy allows.

-- An RM / Head gets the manager access role (team leads, approvals); an
-- executive the executive role. Admin rows are never touched.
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
  update public.user_access_roles
  set role = want
  where user_id = uid and role in ('executive', 'manager') and role <> want;
  return new;
end;
$$;

create or replace trigger trg_employee_profiles_sync_access_role
  after insert or update of designation, status, email on public.employee_profiles
  for each row execute function public.sync_access_role_from_designation();
