-- Management visit shortlist: one open plan at a time (draft → confirmed →
-- done). Anyone adds their sites to the draft; management confirms; on the
-- day each stop is ticked Visited (logs the management site visit) or
-- Skipped with a reason. Unvisited sites simply stay due.

create table if not exists public.mgmt_visit_plans (
  id uuid primary key default gen_random_uuid(),
  visit_date date,
  status text not null default 'draft'
    check (status in ('draft', 'confirmed', 'done')),
  proposed_by_name text not null default '',
  proposed_by_email text not null default '',
  confirmed_by_name text not null default '',
  confirmed_at timestamptz,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);

-- Only one open shortlist.
create unique index if not exists mgmt_visit_plans_one_open
  on public.mgmt_visit_plans ((true))
  where status in ('draft', 'confirmed');

create table if not exists public.mgmt_visit_stops (
  plan_id uuid not null references public.mgmt_visit_plans (id) on delete cascade,
  lead_id text not null references public.land_leads (id) on delete cascade,
  -- Copied when added, so everyone can read the plan (not only those who
  -- can open the lead).
  lead_label text not null default '',
  village text not null default '',
  executive_name text not null default '',
  lat double precision,
  lng double precision,
  added_by_name text not null default '',
  outcome text check (outcome in ('visited', 'skipped')),
  skip_reason text not null default '',
  site_visit_id text,
  decided_by_name text not null default '',
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (plan_id, lead_id)
);

alter table public.mgmt_visit_plans enable row level security;
alter table public.mgmt_visit_stops enable row level security;

-- Plans: everyone reads; anyone starts a draft; drafts are open to all,
-- confirmed plans only to management; a draft is discarded by management
-- or whoever started it.
do $$
begin
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_plans' and policyname = 'read mgmt_visit_plans') then
    create policy "read mgmt_visit_plans" on public.mgmt_visit_plans
      for select to authenticated using (true);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_plans' and policyname = 'start mgmt_visit_plans') then
    create policy "start mgmt_visit_plans" on public.mgmt_visit_plans
      for insert to authenticated with check (status = 'draft');
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_plans' and policyname = 'change mgmt_visit_plans') then
    create policy "change mgmt_visit_plans" on public.mgmt_visit_plans
      for update to authenticated
      using (public.current_access_role() = 'admin' or status = 'draft')
      with check (public.current_access_role() = 'admin' or status = 'draft');
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_plans' and policyname = 'discard mgmt_visit_plans') then
    create policy "discard mgmt_visit_plans" on public.mgmt_visit_plans
      for delete to authenticated
      using (
        public.current_access_role() = 'admin'
        or (status = 'draft'
            and lower(proposed_by_email) = lower(coalesce(public.current_user_email(), '')))
      );
  end if;

  -- Stops: everyone reads; add / remove your own leads while it's a draft
  -- (management any time); tick Visited / Skipped once confirmed.
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_stops' and policyname = 'read mgmt_visit_stops') then
    create policy "read mgmt_visit_stops" on public.mgmt_visit_stops
      for select to authenticated using (true);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_stops' and policyname = 'add mgmt_visit_stops') then
    create policy "add mgmt_visit_stops" on public.mgmt_visit_stops
      for insert to authenticated
      with check (
        public.can_access_lead(lead_id)
        and exists (
          select 1 from public.mgmt_visit_plans p
          where p.id = plan_id
            and (p.status = 'draft'
                 or (p.status = 'confirmed' and public.current_access_role() = 'admin'))
        )
      );
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_stops' and policyname = 'remove mgmt_visit_stops') then
    create policy "remove mgmt_visit_stops" on public.mgmt_visit_stops
      for delete to authenticated
      using (
        public.current_access_role() = 'admin'
        or (public.can_access_lead(lead_id)
            and exists (select 1 from public.mgmt_visit_plans p
                        where p.id = plan_id and p.status = 'draft'))
      );
  end if;
  if not exists (select 1 from pg_policies where tablename = 'mgmt_visit_stops' and policyname = 'tick mgmt_visit_stops') then
    create policy "tick mgmt_visit_stops" on public.mgmt_visit_stops
      for update to authenticated
      using (
        public.current_access_role() = 'admin'
        or (public.can_access_lead(lead_id)
            and exists (select 1 from public.mgmt_visit_plans p
                        where p.id = plan_id and p.status = 'confirmed'))
      )
      with check (
        public.current_access_role() = 'admin'
        or public.can_access_lead(lead_id)
      );
  end if;
end $$;

-- When every stop of a confirmed plan is ticked, the visit day is done.
create or replace function public.close_mgmt_visit_plan_when_done()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.outcome is not null
     and not exists (
       select 1 from public.mgmt_visit_stops
       where plan_id = new.plan_id and outcome is null
     ) then
    update public.mgmt_visit_plans
       set status = 'done', closed_at = now()
     where id = new.plan_id and status = 'confirmed';
  end if;
  return new;
end;
$$;

create or replace trigger close_mgmt_visit_plan_when_done
  after update of outcome on public.mgmt_visit_stops
  for each row execute function public.close_mgmt_visit_plan_when_done();
