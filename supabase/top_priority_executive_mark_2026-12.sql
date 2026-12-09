-- ★ Top priority: executives can mark it on the lead page too.
--
-- The tick in the meeting update covers new owner meetings only, so a site
-- whose Land Owner / Agreement Holder (PoA) was met before the tick existed
-- could never be marked by its executive. Now the executive can mark it on
-- the lead page once the owner or PoA has been met. Only management removes
-- it (dropping or signing still clears it). Management is told when an
-- executive marks a site.

-- Whether any meeting on the lead met the Land Owner or the Agreement
-- Holder / PoA (as the app's "Who we met" box reads it).
create or replace function public.lead_owner_or_poa_met(p_lead_id text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.land_lead_meetings m
     where m.lead_id = p_lead_id
       and (
         (jsonb_typeof(m.attendee_types) = 'array'
          and m.attendee_types ?| array[
            'Land Owner', 'Agreement Holder / Power of Attorney'])
         or (jsonb_typeof(m.people_met) = 'array'
             and exists (
               select 1
                 from jsonb_array_elements(m.people_met) p
                where p->>'relation' in ('Land Owner', 'Agreement Holder / PoA')))
       )
  );
$$;

revoke all on function public.lead_owner_or_poa_met(text)
  from public, anon, authenticated;

create or replace function public.guard_top_priority()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_by text;
  v_name text;
begin
  if new.status in ('dropped', 'signed')
     and old.status is distinct from new.status then
    new.top_priority := false;
    return new;
  end if;

  if new.top_priority is not distinct from old.top_priority
     or pg_trigger_depth() > 1
     or public.current_access_role() = 'admin' then
    return new;
  end if;

  -- Not management: they may mark an active site whose owner / PoA has
  -- been met; any other change to the flag is ignored.
  if new.top_priority
     and new.status not in ('dropped', 'signed')
     and public.lead_owner_or_poa_met(new.id) then
    v_by := coalesce(nullif(btrim(coalesce(new.top_priority_by, '')), ''),
                     'An executive');
    new.top_priority_at := now();
    new.top_priority_by := v_by;
    v_name := coalesce(nullif(btrim(new.lead_name), ''),
                       nullif(btrim(new.village), ''), new.id);
    insert into public.notifications (audience, type, title, message, lead_id)
    values ('management', 'lead',
            '★ Top priority · Lead #' || new.id,
            v_by || ' marked ' || v_name || ' as a top priority site.',
            new.id);
    return new;
  end if;

  new.top_priority := old.top_priority;
  new.top_priority_at := old.top_priority_at;
  new.top_priority_by := old.top_priority_by;
  return new;
end;
$$;

revoke all on function public.guard_top_priority()
  from public, anon, authenticated;
