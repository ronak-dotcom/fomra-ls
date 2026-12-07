-- Red flags v4: each map find carries the revenue survey it is in (v4: a
-- find crossing the land is named as on this land, not the plot next door).
--
-- Apply AFTER the server that writes v4 checks is live: the claim below
-- re-checks every lead whose saved check is older than v4, and an older
-- server would keep writing v3 (re-claimed again and again).

-- Re-check when the saved check is older than version 4 (also: never
-- checked, older than 60 days, or incomplete for 6 hours).
create or replace function public.red_flag_claim(p_secret text, p_limit integer default 1)
returns table(lead_id text, gps text, failures integer, survey_number text,
              sub_division text, additional_survey_numbers jsonb)
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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
           or (case when f.payload->>'v' ~ '^[0-9]+$'
                    then (f.payload->>'v')::int else 0 end) < 4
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
$function$;

-- The management alert names the survey a map find is in
-- ("33 kV line "33KV NAVALUR" 29 m from the land, in S.No. 203 (TNGIS)").
create or replace function public.lead_red_flag_notify(p_lead_id text)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

  insert into public.lead_red_flag_notices as t (lead_id, notified, updated_at)
  values (p_lead_id, v_red, now())
  on conflict (lead_id) do update set notified = excluded.notified, updated_at = now();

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
        || case
             when coalesce(v_item->>'survey', '') <> ''
                  and coalesce(v_item->>'name', '') not like 'Survey %'
             then case when (v_item->>'surveyOnLand') = 'true'
                       then ', on this land (S.No. ' || (v_item->>'survey') || ')'
                       else ', in S.No. ' || (v_item->>'survey') end
             else ''
           end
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
$function$;
