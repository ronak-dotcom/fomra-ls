-- Drop requests: "decided" separate from "read".
--
-- A drop request is a notification (type pending_approval, title
-- 'Drop request · <reason>'). It used to count as waiting only while
-- unread, so opening the notification — or "Mark all read" — took it off
-- Approvals without anyone approving or rejecting it (lead 26, 4 Dec 12:51).
--
-- resolved_at is set when the request is decided: approved / rejected (the
-- app writes it, and the outcome notice sets it too), or its lead is dropped
-- by any route. Null = still waiting, whatever is_read says.

alter table public.notifications
  add column if not exists resolved_at timestamptz;

comment on column public.notifications.resolved_at is
  'Drop requests: when it was approved, rejected or closed by the lead being '
  'dropped. Null = still waiting. Separate from is_read (only "opened").';

-- Past requests: decided when their approved / rejected notice went out, or
-- closed when their lead is already dropped (another request or a direct
-- drop decided it).
update public.notifications r
   set resolved_at = coalesce(
         (select min(o.created_at)
            from public.notifications o
           where o.reference_id = r.id::text
             and o.title in ('Drop request approved', 'Drop request rejected')),
         now())
 where r.type = 'pending_approval'
   and r.title like 'Drop request · %'
   and r.resolved_at is null
   and (exists (select 1
                  from public.notifications o
                 where o.reference_id = r.id::text
                   and o.title in ('Drop request approved', 'Drop request rejected'))
        or exists (select 1
                     from public.land_leads l
                    where l.id = r.lead_id and l.status = 'dropped'));

create index if not exists notifications_waiting_drop_requests
  on public.notifications (audience)
  where type = 'pending_approval' and resolved_at is null;

-- The approved / rejected notice to the executive closes its request, so a
-- request is decided even if the app that sent the notice never wrote
-- resolved_at (an older version still open on someone's phone).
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
       set resolved_at = coalesce(resolved_at, new.created_at, now())
     where id::text = new.reference_id
       and type = 'pending_approval'
       and title like 'Drop request · %';
  end if;
  return new;
end;
$$;

revoke all on function public.resolve_drop_request_on_outcome()
  from public, anon, authenticated;

drop trigger if exists notifications_resolve_drop_request on public.notifications;
create trigger notifications_resolve_drop_request
  after insert on public.notifications
  for each row execute function public.resolve_drop_request_on_outcome();

-- Dropping a lead (by approval or directly) also closes any other drop
-- request still waiting on it — e.g. a second request for the same lead.
create or replace function public.close_open_items_on_drop()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if new.status = 'dropped' and old.status is distinct from 'dropped' then
    update public.lead_reviews
       set status = 'rejected', reject_reason = 'Closed: lead dropped',
           decided_at = now()
     where lead_id = new.id and status = 'pending';
    update public.lead_reviews
       set next_review_date = null
     where lead_id = new.id and next_review_date is not null;
    update public.lead_follow_ups
       set status = 'completed', completed_at = now(),
           notes = case when coalesce(notes, '') = '' then 'Closed: lead dropped'
                        else notes || E'\n' || 'Closed: lead dropped' end
     where lead_id = new.id and status = 'pending';
    update public.land_lead_site_visits
       set approval_status = 'rejected', management_notes = 'Closed: lead dropped',
           reviewed_at = now(), reviewed_by_name = 'System'
     where lead_id = new.id and approval_status = 'pending';
    update public.land_lead_signed_requests
       set status = 'rejected', reviewed_at = now(),
           reviewed_by_name = 'Closed: lead dropped'
     where lead_id = new.id and status = 'pending';
    update public.lead_change_requests
       set status = 'rejected', rejection_reason = 'Closed: lead dropped',
           reviewed_at = now(), reviewed_by_name = 'System'
     where lead_id = new.id and status = 'pending';
    update public.land_lead_rename_requests
       set status = 'rejected', rejection_reason = 'Closed: lead dropped',
           reviewed_at = now(), reviewed_by_name = 'System'
     where lead_id = new.id and status = 'pending';
    delete from public.mgmt_visit_stops s
     using public.mgmt_visit_plans p
     where s.plan_id = p.id and p.status = 'draft' and s.lead_id = new.id;
    update public.mgmt_visit_stops s
       set outcome = 'skipped', skip_reason = 'Lead dropped',
           decided_by_name = 'System', decided_at = now()
      from public.mgmt_visit_plans p
     where s.plan_id = p.id and p.status = 'confirmed'
       and s.lead_id = new.id and s.outcome is null;
    update public.notifications
       set resolved_at = now(), is_read = true
     where lead_id = new.id
       and type = 'pending_approval'
       and title like 'Drop request · %'
       and resolved_at is null;
  end if;
  return new;
end;
$function$;
