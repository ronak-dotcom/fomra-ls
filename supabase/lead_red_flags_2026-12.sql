-- Red flags near a lead's land: burial / cremation grounds, wine shops / bars,
-- garbage dumps / sewage, HT lines / towers (within 100 m red, 500 m amber),
-- plus a manual revenue-records check (Mayanam / Poramboke within 100 m).
--
--   lead_red_flags          the map check per lead (TNGIS + OpenStreetMap),
--                           saved by the app or the background fill job.
--   lead_red_flag_answers   what people said (site visit Yes / No, revenue
--                           records check). The latest answer for a kind
--                           overrides the map for that kind.
--   lead_red_flag_summary   red / amber / clear per lead, for the badges.
--
-- Management is told once when a kind turns red on an open lead.

-- ── Map check ───────────────────────────────────────────────────────────────
create table if not exists public.lead_red_flags (
  lead_id text primary key references public.land_leads(id) on delete cascade,
  lat double precision not null,
  lon double precision not null,
  payload jsonb not null,
  -- Kinds the map puts at red / amber (filled from payload.kinds).
  map_red text[] not null default '{}',
  map_amber text[] not null default '{}',
  checked_at timestamptz not null default now()
);
alter table public.lead_red_flags enable row level security;

drop policy if exists "lead-scoped read red flags" on public.lead_red_flags;
create policy "lead-scoped read red flags" on public.lead_red_flags
  for select to authenticated using (public.can_access_lead(lead_id));
drop policy if exists "lead-scoped save red flags" on public.lead_red_flags;
create policy "lead-scoped save red flags" on public.lead_red_flags
  for insert to authenticated with check (public.can_access_lead(lead_id));
drop policy if exists "lead-scoped update red flags" on public.lead_red_flags;
create policy "lead-scoped update red flags" on public.lead_red_flags
  for update to authenticated
  using (public.can_access_lead(lead_id)) with check (public.can_access_lead(lead_id));

create or replace function public.lead_red_flags_levels()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.map_red := coalesce((
    select array_agg(e.key order by e.key)
    from jsonb_each_text(coalesce(new.payload->'kinds', '{}'::jsonb)) e
    where e.value = 'red'), '{}');
  new.map_amber := coalesce((
    select array_agg(e.key order by e.key)
    from jsonb_each_text(coalesce(new.payload->'kinds', '{}'::jsonb)) e
    where e.value = 'amber'), '{}');
  return new;
end;
$$;

drop trigger if exists lead_red_flags_levels on public.lead_red_flags;
create trigger lead_red_flags_levels
  before insert or update of payload on public.lead_red_flags
  for each row execute function public.lead_red_flags_levels();

-- ── People's answers ────────────────────────────────────────────────────────
create table if not exists public.lead_red_flag_answers (
  id uuid primary key default gen_random_uuid(),
  lead_id text not null references public.land_leads(id) on delete cascade,
  kind text not null check (kind in ('burial', 'wine', 'waste', 'ht', 'revenue')),
  present boolean not null,
  distance_m int check (distance_m is null or distance_m between 0 and 100000),
  note text not null default '' check (length(note) <= 1000),
  source text not null default 'lead_page' check (source in ('site_visit', 'lead_page')),
  answered_by_name text not null default '',
  answered_by_email text default lower(public.current_user_email()),
  answered_at timestamptz not null default now()
);
create index if not exists lead_red_flag_answers_lead
  on public.lead_red_flag_answers (lead_id, kind, answered_at desc);
alter table public.lead_red_flag_answers enable row level security;

drop policy if exists "lead-scoped read red flag answers" on public.lead_red_flag_answers;
create policy "lead-scoped read red flag answers" on public.lead_red_flag_answers
  for select to authenticated using (public.can_access_lead(lead_id));
drop policy if exists "lead-scoped add red flag answers" on public.lead_red_flag_answers;
create policy "lead-scoped add red flag answers" on public.lead_red_flag_answers
  for insert to authenticated with check (public.can_access_lead(lead_id));

-- ── Effective level per kind ────────────────────────────────────────────────
-- The latest answer for a kind wins (Yes = red, No = clear); otherwise the
-- map's level; 'unchecked' when neither exists.
create or replace function public.lead_red_flag_state(p_lead_id text)
returns table (kind text, level text, by_answer boolean)
language sql
stable
set search_path = public, pg_temp
as $$
  with kinds(kind, ord) as (
    values ('burial', 1), ('wine', 2), ('waste', 3), ('ht', 4), ('revenue', 5)
  ), ans as (
    select distinct on (a.kind) a.kind, a.present
    from public.lead_red_flag_answers a
    where a.lead_id = p_lead_id
    order by a.kind, a.answered_at desc, a.id
  ), m as (
    select f.payload->'kinds' as kinds
    from public.lead_red_flags f where f.lead_id = p_lead_id
  )
  select k.kind,
         case
           when ans.kind is not null then case when ans.present then 'red' else 'clear' end
           else coalesce((select m.kinds->>k.kind from m), 'unchecked')
         end,
         ans.kind is not null
  from kinds k
  left join ans on ans.kind = k.kind
  order by k.ord;
$$;

-- One row per lead that has a check or an answer: red / amber / clear.
create or replace view public.lead_red_flag_summary
with (security_invoker = true) as
with ans as (
  select distinct on (a.lead_id, a.kind) a.lead_id, a.kind, a.present
  from public.lead_red_flag_answers a
  order by a.lead_id, a.kind, a.answered_at desc, a.id
), map as (
  select f.lead_id, e.key as kind, e.value as level
  from public.lead_red_flags f,
       jsonb_each_text(coalesce(f.payload->'kinds', '{}'::jsonb)) e
), eff as (
  select coalesce(ans.lead_id, map.lead_id) as lead_id,
         coalesce(ans.kind, map.kind) as kind,
         case
           when ans.kind is not null then case when ans.present then 'red' else 'clear' end
           else map.level
         end as level
  from map
  full join ans on ans.lead_id = map.lead_id and ans.kind = map.kind
)
select lead_id,
       case
         when bool_or(level = 'red') then 'red'
         when bool_or(level = 'amber') then 'amber'
         else 'clear'
       end as level,
       coalesce(array_agg(kind order by kind) filter (where level = 'red'), '{}') as red_kinds,
       coalesce(array_agg(kind order by kind) filter (where level = 'amber'), '{}') as amber_kinds
from eff
group by lead_id;

grant select on public.lead_red_flag_summary to authenticated;

-- ── Tell management once per new red flag ──────────────────────────────────
-- Kinds management was last told about, per lead (only the trigger uses it).
create table if not exists public.lead_red_flag_notices (
  lead_id text primary key references public.land_leads(id) on delete cascade,
  notified text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.lead_red_flag_notices enable row level security;

create or replace function public.lead_red_flag_label(p_kind text)
returns text
language sql
immutable
as $$
  select case p_kind
    when 'burial' then 'Burial / cremation ground'
    when 'wine' then 'Wine shop / bar'
    when 'waste' then 'Garbage dump / sewage'
    when 'ht' then 'HT line / tower'
    when 'revenue' then 'Revenue records: Mayanam / Poramboke'
    else p_kind
  end;
$$;

create or replace function public.lead_red_flag_notify(p_lead_id text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_red text[];
  v_told text[];
  v_new text[];
  v_lead record;
  v_lines text[] := '{}';
  v_kind text;
  v_line text;
  v_ans record;
  v_item jsonb;
begin
  select l.id, l.status, coalesce(nullif(btrim(l.lead_name), ''), nullif(btrim(l.village), ''),
         nullif(btrim(l.location), ''), l.id) as name
    into v_lead
  from public.land_leads l where l.id = p_lead_id;
  if not found then return; end if;

  select coalesce(array_agg(s.kind), '{}') into v_red
  from public.lead_red_flag_state(p_lead_id) s where s.level = 'red';

  select coalesce(n.notified, '{}') into v_told
  from public.lead_red_flag_notices n where n.lead_id = p_lead_id;
  v_told := coalesce(v_told, '{}');

  select coalesce(array_agg(k), '{}') into v_new
  from unnest(v_red) k where not (k = any (v_told));

  -- Remember what is red now (a kind that clears and comes back is told again).
  insert into public.lead_red_flag_notices as t (lead_id, notified, updated_at)
  values (p_lead_id, v_red, now())
  on conflict (lead_id) do update set notified = excluded.notified, updated_at = now();

  -- Nothing new, or the lead is closed: no message.
  if cardinality(v_new) = 0 or v_lead.status in ('dropped', 'signed') then
    return;
  end if;

  foreach v_kind in array v_new loop
    select a.present, a.distance_m, a.note, a.source, a.answered_by_name
      into v_ans
    from public.lead_red_flag_answers a
    where a.lead_id = p_lead_id and a.kind = v_kind
    order by a.answered_at desc, a.id
    limit 1;
    if found then
      v_line := lead_red_flag_label(v_kind) || ': '
        || case when v_ans.source = 'site_visit' then 'Yes on site visit' else 'Yes' end
        || coalesce(' (~' || v_ans.distance_m || ' m)', '')
        || coalesce(' by ' || nullif(v_ans.answered_by_name, ''), '')
        || coalesce(' — ' || nullif(btrim(v_ans.note), ''), '');
    else
      v_item := null;
      select i into v_item
      from public.lead_red_flags f,
           jsonb_array_elements(coalesce(f.payload->'items', '[]'::jsonb)) i
      where f.lead_id = p_lead_id and i->>'kind' = v_kind and i->>'level' = 'red'
      order by (i->>'distanceM')::int
      limit 1;
      v_line := lead_red_flag_label(v_kind) || ': '
        || coalesce(v_item->>'what', 'found')
        || coalesce(' "' || nullif(v_item->>'name', '') || '"', '')
        || coalesce(' ' || (v_item->>'distanceM') || ' m from the land', '')
        || coalesce(' (' || (v_item->>'source') || ')', '');
    end if;
    v_lines := v_lines || v_line;
  end loop;

  insert into public.notifications (audience, type, title, message, lead_id)
  values (
    'management',
    'red_flag',
    'Red flag near ' || v_lead.name,
    array_to_string(v_lines, E'\n'),
    p_lead_id
  );
end;
$$;

revoke all on function public.lead_red_flag_notify(text) from public, anon, authenticated;

create or replace function public.lead_red_flag_after_change()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.lead_red_flag_notify(new.lead_id);
  return null;
end;
$$;

drop trigger if exists lead_red_flags_notify on public.lead_red_flags;
create trigger lead_red_flags_notify
  after insert or update of payload on public.lead_red_flags
  for each row execute function public.lead_red_flag_after_change();

drop trigger if exists lead_red_flag_answers_notify on public.lead_red_flag_answers;
create trigger lead_red_flag_answers_notify
  after insert on public.lead_red_flag_answers
  for each row execute function public.lead_red_flag_after_change();

-- ── Background fill ─────────────────────────────────────────────────────────
create table if not exists public.lead_red_flag_attempts (
  lead_id text primary key,
  failures int not null default 0,
  last_error text,
  last_attempt_at timestamptz,
  next_try_at timestamptz
);
alter table public.lead_red_flag_attempts enable row level security;

-- Next lead(s) to check: GPS and no check, or one older than 60 days, from an
-- older version, or incomplete (a source failed) and 6 hours old. Open leads
-- first, newest first. Leases each for 3 minutes. Same secret as the
-- infrastructure fill.
create or replace function public.red_flag_claim(p_secret text, p_limit int default 1)
returns table (lead_id text, gps text, failures int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_secret text;
begin
  select decrypted_secret into v_secret
  from vault.decrypted_secrets where name = 'infra_fill_secret' limit 1;
  if v_secret is null or p_secret is distinct from v_secret then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext('red_flag_claim'));

  return query
  with picked as (
    select l.id as lead_id, l.gps_coordinates as gps, coalesce(a.failures, 0) as failures
    from public.land_leads l
    left join public.lead_red_flags f on f.lead_id = l.id
    left join public.lead_red_flag_attempts a on a.lead_id = l.id
    where coalesce(btrim(l.gps_coordinates), '') <> ''
      and (f.lead_id is null
           or f.checked_at < now() - interval '60 days'
           or coalesce(f.payload->>'v', '') <> '1'
           or (coalesce(f.payload->>'complete', 'false') <> 'true'
               and f.checked_at < now() - interval '6 hours'))
      and (a.next_try_at is null or a.next_try_at <= now())
    order by (f.lead_id is not null), (l.status in ('signed', 'dropped')),
             l.added_on desc nulls last, l.id
    limit greatest(1, least(coalesce(p_limit, 1), 5))
  ), leased as (
    insert into public.lead_red_flag_attempts as t
      (lead_id, failures, last_attempt_at, next_try_at)
    select p.lead_id, p.failures, now(), now() + interval '3 minutes'
    from picked p
    on conflict (lead_id) do update
      set last_attempt_at = excluded.last_attempt_at,
          next_try_at = excluded.next_try_at
    returning t.lead_id
  )
  select p.lead_id, p.gps, p.failures from picked p;
end;
$$;

revoke all on function public.red_flag_claim(text, int) from public, anon, authenticated;
grant execute on function public.red_flag_claim(text, int) to service_role;

-- A moved pin needs a fresh map check (people's answers stay: they are about
-- the land, not the pin).
create or replace function public.lead_red_flags_invalidate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.gps_coordinates is distinct from old.gps_coordinates then
    delete from public.lead_red_flags where lead_id = new.id;
    delete from public.lead_red_flag_attempts where lead_id = new.id;
  end if;
  return null;
end;
$$;

drop trigger if exists land_leads_red_flags_invalidate on public.land_leads;
create trigger land_leads_red_flags_invalidate
  after update of gps_coordinates on public.land_leads
  for each row execute function public.lead_red_flags_invalidate();

-- The scheduler (odd minutes; the infrastructure fill runs on even ones).
-- Run once the endpoint is deployed:
-- select cron.schedule('red-flag-fill', '1-59/2 * * * *', $cron$
--   select net.http_post(
--     url := 'https://land.fomrahousing.in/api/poi/red-flags/fill-next',
--     body := '{}'::jsonb,
--     headers := jsonb_build_object(
--       'Content-Type', 'application/json',
--       'x-fill-secret',
--       (select decrypted_secret from vault.decrypted_secrets where name = 'infra_fill_secret')),
--     timeout_milliseconds := 60000);
-- $cron$);

-- ── v2 (measured from the land's revenue-map plot; automatic revenue check) ──
-- The fill job also needs the lead's survey numbers; checks from v1 (measured
-- from the pin) are redone.
drop function if exists public.red_flag_claim(text, int);
create or replace function public.red_flag_claim(p_secret text, p_limit int default 1)
returns table (lead_id text, gps text, failures int, survey_number text,
               sub_division text, additional_survey_numbers jsonb)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_secret text;
begin
  select decrypted_secret into v_secret
  from vault.decrypted_secrets where name = 'infra_fill_secret' limit 1;
  if v_secret is null or p_secret is distinct from v_secret then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext('red_flag_claim'));

  return query
  with picked as (
    select l.id as lead_id, l.gps_coordinates as gps, coalesce(a.failures, 0) as failures,
           l.survey_number, l.sub_division,
           coalesce(l.additional_survey_numbers, '[]'::jsonb) as additional_survey_numbers
    from public.land_leads l
    left join public.lead_red_flags f on f.lead_id = l.id
    left join public.lead_red_flag_attempts a on a.lead_id = l.id
    where coalesce(btrim(l.gps_coordinates), '') <> ''
      and (f.lead_id is null
           or f.checked_at < now() - interval '60 days'
           or coalesce(f.payload->>'v', '') <> '2'
           or (coalesce(f.payload->>'complete', 'false') <> 'true'
               and f.checked_at < now() - interval '6 hours'))
      and (a.next_try_at is null or a.next_try_at <= now())
    order by (f.lead_id is not null), (l.status in ('signed', 'dropped')),
             l.added_on desc nulls last, l.id
    limit greatest(1, least(coalesce(p_limit, 1), 5))
  ), leased as (
    insert into public.lead_red_flag_attempts as t
      (lead_id, failures, last_attempt_at, next_try_at)
    select p.lead_id, p.failures, now(), now() + interval '3 minutes'
    from picked p
    on conflict (lead_id) do update
      set last_attempt_at = excluded.last_attempt_at,
          next_try_at = excluded.next_try_at
    returning t.lead_id
  )
  select p.lead_id, p.gps, p.failures, p.survey_number, p.sub_division,
         p.additional_survey_numbers
  from picked p;
end;
$$;

revoke all on function public.red_flag_claim(text, int) from public, anon, authenticated;
grant execute on function public.red_flag_claim(text, int) to service_role;

-- A new survey number moves the land: check again.
create or replace function public.lead_red_flags_invalidate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.gps_coordinates is distinct from old.gps_coordinates
     or new.survey_number is distinct from old.survey_number
     or new.sub_division is distinct from old.sub_division
     or new.additional_survey_numbers is distinct from old.additional_survey_numbers then
    delete from public.lead_red_flags where lead_id = new.id;
    delete from public.lead_red_flag_attempts where lead_id = new.id;
  end if;
  return null;
end;
$$;

drop trigger if exists land_leads_red_flags_invalidate on public.land_leads;
create trigger land_leads_red_flags_invalidate
  after update of gps_coordinates, survey_number, sub_division, additional_survey_numbers
  on public.land_leads
  for each row execute function public.lead_red_flags_invalidate();

create or replace function public.lead_red_flag_label(p_kind text)
returns text
language sql
immutable
as $$
  select case p_kind
    when 'burial' then 'Burial / cremation ground'
    when 'wine' then 'Wine shop / bar'
    when 'waste' then 'Garbage dump / sewage'
    when 'ht' then 'HT line / tower'
    when 'revenue' then 'Revenue records (burial ground / water body / natham)'
    else p_kind
  end;
$$;
