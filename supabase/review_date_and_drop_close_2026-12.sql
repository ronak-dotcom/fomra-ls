-- 1. Every new property review carries a next review date — except on a
--    dropped lead, whose review cycle has ended.
create or replace function public.require_next_review_date()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.next_review_date is null
     and not exists (
       select 1 from public.land_leads
       where id = new.lead_id and status = 'dropped'
     ) then
    raise exception 'Pick the next review date';
  end if;
  return new;
end;
$$;

create or replace trigger require_next_review_date
  before insert on public.lead_reviews
  for each row execute function public.require_next_review_date();

-- 2. When a lead is finally dropped, close everything still open on it:
--    its next review, pending reviews, follow-ups, approvals waiting on it,
--    and its place on a management visit shortlist.
create or replace function public.close_open_items_on_drop()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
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
  end if;
  return new;
end;
$$;

create or replace trigger close_open_items_on_drop
  after update of status on public.land_leads
  for each row execute function public.close_open_items_on_drop();

-- 3. Leads already dropped: their next review dates no longer apply.
update public.lead_reviews r
   set next_review_date = null
  from public.land_leads l
 where l.id = r.lead_id and l.status = 'dropped'
   and r.next_review_date is not null;
