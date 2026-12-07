-- Approvals: every request notice shows what happened to it.
--
-- Management only knew a request was decided by opening the lead (lead
-- 126, broker change), and a request notice that had been opened looked
-- the same as one still waiting. Now each request notice carries its
-- outcome — approved / rejected / closed, who decided and when — set by
-- the database the moment the request is decided, whichever screen or
-- app version decided it.
--
-- Also: a second request for the same lead (same kind) while one is still
-- waiting is merged into the waiting one instead of making a duplicate
-- (lead 169 had two identical rename requests, lead 126 two broker
-- changes).

alter table public.notifications
  add column if not exists outcome text,
  add column if not exists resolved_by text;

comment on column public.notifications.outcome is
  'Requests: approved | rejected | closed (lead dropped, replaced). Null = '
  'still waiting (with resolved_at null) or not a request.';
comment on column public.notifications.resolved_by is
  'Requests: who approved / rejected it.';

-- ── Closing request notices when the request is decided ────────────────

-- Trigger args: the notice title patterns of this kind of request.
-- A notice is closed when it points at this request (reference_id), or is
-- about the same lead and no other request of this kind is still waiting
-- on that lead (older notices carry no reference).
create or replace function public.close_notices_on_request_decided()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  j jsonb := to_jsonb(new);
  o jsonb := to_jsonb(old);
  v_col text := case when j ? 'approval_status' then 'approval_status' else 'status' end;
  v_new text := j->>v_col;
  v_old text := o->>v_col;
  v_by text;
  v_note text;
  v_outcome text;
  v_lead text := nullif(btrim(coalesce(j->>'lead_id', '')), '');
  v_left boolean := false;
begin
  if v_old is distinct from 'pending' or v_new is null or v_new = 'pending' then
    return new;
  end if;

  v_by := coalesce(nullif(btrim(j->>'reviewed_by_name'), ''),
                   nullif(btrim(j->>'decided_by'), ''),
                   nullif(btrim(j->>'approved_by'), ''));
  v_note := coalesce(j->>'rejection_reason', j->>'reject_reason',
                     j->>'management_notes', '');
  v_outcome := case
    when v_note like 'Closed:%' or v_note like 'Replaced %'
         or v_by like 'Closed:%' or v_by = 'System' then 'closed'
    when v_new in ('approved', 'rejected') then v_new
    else 'closed'
  end;
  if v_by like 'Closed:%' or v_by = 'System' then
    v_by := null;
  end if;

  if v_lead is not null then
    execute format(
      'select exists (select 1 from %I.%I where lead_id = $1 and %I = ''pending'' and id <> $2)',
      tg_table_schema, tg_table_name, v_col)
      into v_left using v_lead, new.id;
  end if;

  update public.notifications n
     set resolved_at = now(),
         outcome = v_outcome,
         resolved_by = v_by
   where n.resolved_at is null
     and n.title like any (tg_argv)
     and (n.reference_id = new.id::text
          or (v_lead is not null and not v_left and n.lead_id = v_lead));
  return new;
end;
$$;

revoke all on function public.close_notices_on_request_decided()
  from public, anon, authenticated;

drop trigger if exists close_notices_on_decided on public.lead_change_requests;
create trigger close_notices_on_decided
  after update on public.lead_change_requests
  for each row execute function public.close_notices_on_request_decided(
    'Lead info change request%');

drop trigger if exists close_notices_on_decided on public.land_lead_rename_requests;
create trigger close_notices_on_decided
  after update on public.land_lead_rename_requests
  for each row execute function public.close_notices_on_request_decided(
    'Lead rename request%');

drop trigger if exists close_notices_on_decided on public.land_lead_signed_requests;
create trigger close_notices_on_decided
  after update on public.land_lead_signed_requests
  for each row execute function public.close_notices_on_request_decided(
    'Project Signed approval requested%');

drop trigger if exists close_notices_on_decided on public.lead_reopen_requests;
create trigger close_notices_on_decided
  after update on public.lead_reopen_requests
  for each row execute function public.close_notices_on_request_decided(
    'Request to reopen a dropped lead%');

drop trigger if exists close_notices_on_decided on public.lead_reviews;
create trigger close_notices_on_decided
  after update on public.lead_reviews
  for each row execute function public.close_notices_on_request_decided(
    'Property review to approve%');

drop trigger if exists close_notices_on_decided on public.land_lead_site_visits;
create trigger close_notices_on_decided
  after update on public.land_lead_site_visits
  for each row execute function public.close_notices_on_request_decided(
    'Management site visit requested%', 'Pending Approval · Management visit%');

drop trigger if exists close_notices_on_decided on public.monthly_target_submissions;
create trigger close_notices_on_decided
  after update on public.monthly_target_submissions
  for each row execute function public.close_notices_on_request_decided(
    'Monthly target ·%');

-- Drop requests are notices themselves: their approved / rejected notice
-- also records the outcome and who decided.
create or replace function public.resolve_drop_request_on_outcome()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.title in ('Drop request approved', 'Drop request rejected')
     and coalesce(new.reference_id, '') <> '' then
    update public.notifications
       set resolved_at = coalesce(resolved_at, new.created_at, now()),
           outcome = case when new.title = 'Drop request approved'
                          then 'approved' else 'rejected' end,
           resolved_by = coalesce(
             resolved_by,
             (select nullif(btrim(e.full_name), '')
                from public.employee_profiles e
               where lower(e.email) = lower(new.created_by_email)
               limit 1),
             'Management')
     where id::text = new.reference_id
       and type = 'pending_approval'
       and title like 'Drop request · %';
  end if;
  return new;
end;
$$;

revoke all on function public.resolve_drop_request_on_outcome()
  from public, anon, authenticated;

-- ── One waiting request per lead ───────────────────────────────────────

-- A new change / rename request while one is waiting on the same lead is
-- merged into the waiting one (newest values win) and moved to now.
create or replace function public.merge_waiting_lead_request()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if tg_table_name = 'lead_change_requests' then
    select id into v_id
      from public.lead_change_requests
     where lead_id = new.lead_id and status = 'pending'
     order by created_at desc
     limit 1
     for update;
    if v_id is not null then
      update public.lead_change_requests
         set changes = coalesce(changes, '{}'::jsonb) || coalesce(new.changes, '{}'::jsonb),
             requested_by = coalesce(new.requested_by, requested_by),
             requested_by_name = coalesce(nullif(new.requested_by_name, ''), requested_by_name),
             requested_by_email = coalesce(nullif(new.requested_by_email, ''), requested_by_email),
             created_at = now()
       where id = v_id;
      return null;
    end if;
  elsif tg_table_name = 'land_lead_rename_requests' then
    select id into v_id
      from public.land_lead_rename_requests
     where lead_id = new.lead_id and status = 'pending'
     order by created_at desc
     limit 1
     for update;
    if v_id is not null then
      update public.land_lead_rename_requests
         set requested_name = new.requested_name,
             requested_by = coalesce(new.requested_by, requested_by),
             requested_by_name = coalesce(nullif(new.requested_by_name, ''), requested_by_name),
             requested_by_email = coalesce(nullif(new.requested_by_email, ''), requested_by_email),
             created_at = now()
       where id = v_id;
      return null;
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.merge_waiting_lead_request()
  from public, anon, authenticated;

drop trigger if exists merge_waiting_request on public.lead_change_requests;
create trigger merge_waiting_request
  before insert on public.lead_change_requests
  for each row execute function public.merge_waiting_lead_request();

drop trigger if exists merge_waiting_request on public.land_lead_rename_requests;
create trigger merge_waiting_request
  before insert on public.land_lead_rename_requests
  for each row execute function public.merge_waiting_lead_request();

-- Duplicates already waiting: keep the newest per lead.
update public.land_lead_rename_requests r
   set status = 'rejected', rejection_reason = 'Replaced by a newer request',
       reviewed_by_name = 'System', reviewed_at = now()
 where r.status = 'pending'
   and exists (select 1 from public.land_lead_rename_requests n
                where n.lead_id = r.lead_id and n.status = 'pending'
                  and (n.created_at, n.id) > (r.created_at, r.id));

update public.lead_change_requests r
   set status = 'rejected', rejection_reason = 'Replaced by a newer request',
       reviewed_by_name = 'System', reviewed_at = now()
 where r.status = 'pending'
   and exists (select 1 from public.lead_change_requests n
                where n.lead_id = r.lead_id and n.status = 'pending'
                  and (n.created_at, n.id) > (r.created_at, r.id));

-- ── Past requests ──────────────────────────────────────────────────────

-- Drop requests: the outcome from their approved / rejected notice; one
-- closed with no such notice was closed by its lead being dropped.
update public.notifications r
   set outcome = case o.title when 'Drop request approved' then 'approved'
                              else 'rejected' end,
       resolved_at = coalesce(r.resolved_at, o.created_at),
       resolved_by = coalesce(
         r.resolved_by,
         (select nullif(btrim(e.full_name), '')
            from public.employee_profiles e
           where lower(e.email) = lower(o.created_by_email)
           limit 1),
         'Management')
  from (select distinct on (reference_id) reference_id, title, created_at,
               created_by_email
          from public.notifications
         where title in ('Drop request approved', 'Drop request rejected')
         order by reference_id, created_at) o
 where o.reference_id = r.id::text
   and r.title like 'Drop request · %'
   and r.outcome is null;

update public.notifications
   set outcome = 'closed'
 where title like 'Drop request · %'
   and resolved_at is not null
   and outcome is null;

-- Other kinds: from the request each notice is about (by reference, else
-- the lead's latest decided request of that kind when none is waiting).
do $$
declare
  k record;
  r record;
  v_by text;
  v_note text;
  v_outcome text;
begin
  for k in
    select * from (values
      ('lead_change_requests', 'status', 'reviewed_at', array['Lead info change request%']),
      ('land_lead_rename_requests', 'status', 'reviewed_at', array['Lead rename request%']),
      ('land_lead_signed_requests', 'status', 'reviewed_at', array['Project Signed approval requested%']),
      ('lead_reopen_requests', 'status', 'decided_at', array['Request to reopen a dropped lead%']),
      ('lead_reviews', 'status', 'decided_at', array['Property review to approve%']),
      ('land_lead_site_visits', 'approval_status', 'reviewed_at',
         array['Management site visit requested%', 'Pending Approval · Management visit%']),
      ('monthly_target_submissions', 'status', 'approved_at', array['Monthly target ·%'])
    ) as t(tbl, status_col, at_col, patterns)
  loop
    for r in execute format(
      'select to_jsonb(t) as j from public.%I t
        where %I is not null and %I <> ''pending''
        order by %I desc nulls last',
      k.tbl, k.status_col, k.status_col, k.at_col)
    loop
      v_by := coalesce(nullif(btrim(r.j->>'reviewed_by_name'), ''),
                       nullif(btrim(r.j->>'decided_by'), ''),
                       nullif(btrim(r.j->>'approved_by'), ''));
      v_note := coalesce(r.j->>'rejection_reason', r.j->>'reject_reason',
                         r.j->>'management_notes', '');
      v_outcome := case
        when v_note like 'Closed:%' or v_note like 'Replaced %'
             or v_by like 'Closed:%' or v_by = 'System' then 'closed'
        when r.j->>k.status_col in ('approved', 'rejected') then r.j->>k.status_col
        else 'closed'
      end;
      if v_by like 'Closed:%' or v_by = 'System' then
        v_by := null;
      end if;

      execute format(
        'update public.notifications n
            set resolved_at = coalesce(($1->>%L)::timestamptz, now()),
                outcome = $2, resolved_by = $3
          where n.resolved_at is null
            and n.title like any ($4)
            and (n.reference_id = $1->>''id'' %s)',
        k.at_col,
        case when r.j ? 'lead_id' then format(
          'or (coalesce($1->>''lead_id'', '''') <> ''''
               and n.lead_id = $1->>''lead_id''
               and not exists (select 1 from public.%I p
                                where p.lead_id = n.lead_id
                                  and p.%I = ''pending''))',
          k.tbl, k.status_col)
        else '' end)
        using r.j, v_outcome, v_by, k.patterns;
    end loop;
  end loop;
end;
$$;
