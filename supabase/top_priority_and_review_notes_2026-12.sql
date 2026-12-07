-- ★ Top priority sites, and the standard review notes list.
--
-- Top priority is ticked by the executive in the meeting update when the
-- Land Owner or Agreement Holder / PoA is met (the tick is offered until a
-- site is ticked once). The meeting row carries the tick, so a meeting
-- saved offline marks the site when it syncs. Management can also mark or
-- unmark any site on the lead page. Dropping or signing a site clears it.

alter table public.land_leads
  add column if not exists top_priority boolean not null default false,
  add column if not exists top_priority_at timestamptz,
  add column if not exists top_priority_by text;

comment on column public.land_leads.top_priority is
  'Ticked as a top priority site (at an owner / PoA meeting, or by '
  'management). Cleared when the site is dropped or signed.';

alter table public.land_lead_meetings
  add column if not exists marked_top_priority boolean not null default false;

create index if not exists land_leads_top_priority
  on public.land_leads (top_priority) where top_priority;

-- A meeting ticked "Top priority" marks its site and tells management.
create or replace function public.top_priority_from_meeting()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
  v_by text := nullif(btrim(coalesce(new.logged_by_name, '')), '');
begin
  if not coalesce(new.marked_top_priority, false) then
    return new;
  end if;

  update public.land_leads l
     set top_priority = true,
         top_priority_at = now(),
         top_priority_by = v_by
   where l.id = new.lead_id
     and not l.top_priority
     and l.status not in ('dropped', 'signed')
  returning coalesce(nullif(btrim(l.lead_name), ''), nullif(btrim(l.village), ''), l.id)
    into v_name;

  if found then
    insert into public.notifications (audience, type, title, message, lead_id)
    values ('management', 'lead',
            '★ Top priority · Lead #' || new.lead_id,
            coalesce(v_by, 'An executive') || ' marked ' || v_name
              || ' as a top priority site at the owner meeting.',
            new.lead_id);
  end if;
  return new;
end;
$$;

revoke all on function public.top_priority_from_meeting()
  from public, anon, authenticated;

drop trigger if exists top_priority_from_meeting on public.land_lead_meetings;
create trigger top_priority_from_meeting
  after insert on public.land_lead_meetings
  for each row execute function public.top_priority_from_meeting();

-- Dropped / signed sites stop being top priority. Only management changes
-- the flag directly (the meeting trigger above sets it for executives);
-- anyone else's change to it is ignored.
create or replace function public.guard_top_priority()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status in ('dropped', 'signed')
     and old.status is distinct from new.status then
    new.top_priority := false;
    return new;
  end if;
  if new.top_priority is distinct from old.top_priority
     and pg_trigger_depth() = 1
     and public.current_access_role() <> 'admin' then
    new.top_priority := old.top_priority;
    new.top_priority_at := old.top_priority_at;
    new.top_priority_by := old.top_priority_by;
  end if;
  return new;
end;
$$;

revoke all on function public.guard_top_priority()
  from public, anon, authenticated;

drop trigger if exists guard_top_priority on public.land_leads;
create trigger guard_top_priority
  before update on public.land_leads
  for each row execute function public.guard_top_priority();

-- ── Standard property review notes ─────────────────────────────────────
-- The notes executives pick from when reviewing a property ("Other" lets
-- them type something new). Only management changes the list.
create table if not exists public.review_note_options (
  id text primary key,
  label text not null,
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.review_note_options enable row level security;

drop policy if exists "review notes readable by staff" on public.review_note_options;
create policy "review notes readable by staff" on public.review_note_options
  for select to authenticated using (true);
drop policy if exists "review notes added by management" on public.review_note_options;
create policy "review notes added by management" on public.review_note_options
  for insert to authenticated with check (public.current_access_role() = 'admin');
drop policy if exists "review notes edited by management" on public.review_note_options;
create policy "review notes edited by management" on public.review_note_options
  for update to authenticated
  using (public.current_access_role() = 'admin')
  with check (public.current_access_role() = 'admin');

-- Started from the notes the team writes most (227 reviews so far), then
-- trimmed by management (7 Dec): "To meet land owner" became "To meet
-- landowner again"; "To fix land owner meeting" and "Broker trying for
-- land owner meeting" were removed.
insert into public.review_note_options (id, label, sort_order) values
  ('waiting_owner_meeting', 'Waiting for land owner meeting', 1),
  ('to_meet_land_owner', 'To meet landowner again', 2),
  ('follow_up_meeting', 'Follow up for meeting', 3),
  ('site_visit', 'Site visit', 4),
  ('mgmt_site_visit', 'Management site visit', 5),
  ('mgmt_meeting', 'Management meeting', 6)
on conflict (id) do nothing;
