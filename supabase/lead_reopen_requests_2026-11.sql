-- Reopening a dropped lead. Management, a Reporting Manager or a Head
-- reopens one straight away; an executive asks, and one of them (their RM,
-- their Head or Management) approves - which reopens it - or rejects with a
-- reason.

create table if not exists public.lead_reopen_requests (
  id uuid primary key default gen_random_uuid(),
  lead_id text not null,
  target_status text not null,
  reason text not null default '',
  requested_by_name text not null default '',
  requested_by_email text not null default '',
  requested_at timestamptz not null default now(),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  decided_by text not null default '',
  decided_by_email text not null default '',
  decided_at timestamptz,
  reject_reason text not null default ''
);
create index if not exists lead_reopen_requests_lead_idx
  on public.lead_reopen_requests (lead_id, requested_at desc);
create index if not exists lead_reopen_requests_pending_idx
  on public.lead_reopen_requests (requested_at desc) where status = 'pending';

alter table public.lead_reopen_requests enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where tablename = 'lead_reopen_requests'
                 and policyname = 'lead-scoped read of lead_reopen_requests') then
    create policy "lead-scoped read of lead_reopen_requests" on public.lead_reopen_requests
      for select to authenticated using (public.can_access_lead(lead_id));
  end if;
  if not exists (select 1 from pg_policies where tablename = 'lead_reopen_requests'
                 and policyname = 'ask to reopen own lead') then
    create policy "ask to reopen own lead" on public.lead_reopen_requests
      for insert to authenticated
      with check (
        public.can_access_lead(lead_id)
        and status = 'pending'
        and decided_at is null
        and lower(trim(requested_by_email)) = lower(coalesce(public.current_user_email(), ''))
      );
  end if;
  if not exists (select 1 from pg_policies where tablename = 'lead_reopen_requests'
                 and policyname = 'managers decide lead_reopen_requests') then
    create policy "managers decide lead_reopen_requests" on public.lead_reopen_requests
      for update to authenticated
      using (public.can_access_lead(lead_id)
             and public.current_access_role() in ('admin', 'manager'))
      with check (public.can_access_lead(lead_id)
                  and public.current_access_role() in ('admin', 'manager'));
  end if;
end $$;

-- A signed / dropped lead stays locked: only the reopen flow (which bumps
-- reopen_count) by Management or an RM / Head may move it out.
create or replace function public.enforce_terminal_lead_status()
returns trigger
language plpgsql
as $function$
begin
  if old.status in ('signed', 'dropped')
     and new.status is distinct from old.status then
    if coalesce(new.reopen_count, 0) <= coalesce(old.reopen_count, 0) then
      raise exception
        'Lead % is % and its status is locked. Use the reopen flow to change it.',
        old.id, old.status;
    end if;
    if public.current_access_role() not in ('admin', 'manager') then
      raise exception
        'Only Management or a Reporting Manager / Head can reopen lead %.', old.id;
    end if;
  end if;
  return new;
end;
$function$;
