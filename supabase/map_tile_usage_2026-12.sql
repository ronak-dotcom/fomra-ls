-- Map tile usage: a daily count of the map tiles the app loads, by provider
-- (google / maptiler / osm / esri) and layer (street / satellite).
--
-- The app counts every tile it asks for (including ones the browser then
-- serves from its cache, so this is a little above what a provider bills)
-- and adds its counts here about once a minute.
--
-- Google satellite has a free monthly allowance. The app uses Google only
-- while this month's Google count is under app_settings
-- 'google_tiles_monthly_limit' (default 90,000 = 90% of the 100,000 free);
-- past it, maps go back to the MapTiler / Esri satellite.

create table if not exists public.map_tile_usage (
  day date not null,
  provider text not null check (provider in ('google', 'maptiler', 'osm', 'esri')),
  layer text not null check (layer in ('street', 'satellite')),
  tiles bigint not null default 0 check (tiles >= 0),
  updated_at timestamptz not null default now(),
  primary key (day, provider, layer)
);

comment on table public.map_tile_usage is
  'Map tiles the app loaded per day (India time), by provider and layer. '
  'Written only through map_tile_usage_add().';

alter table public.map_tile_usage enable row level security;

drop policy if exists "authenticated can read map tile usage" on public.map_tile_usage;
create policy "authenticated can read map tile usage" on public.map_tile_usage
  for select to authenticated using (true);

-- This month's Google tiles and the limit Google is used up to.
create or replace function public.map_tile_google_status()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'month', coalesce((
      select sum(tiles)
        from public.map_tile_usage
       where provider = 'google'
         and day >= date_trunc('month', now() at time zone 'Asia/Kolkata')::date
    ), 0),
    'limit', coalesce((
      select (value #>> '{}')::bigint
        from public.app_settings
       where key = 'google_tiles_monthly_limit'
         and (value #>> '{}') ~ '^[0-9]{1,12}$'
    ), 90000)
  );
$$;

revoke all on function public.map_tile_google_status() from public, anon;
grant execute on function public.map_tile_google_status() to authenticated;

-- Adds a batch of counts: [{"day":"2026-12-04","provider":"google",
-- "layer":"satellite","tiles":120}, …]. Rows outside a few days of today,
-- unknown providers / layers or implausible counts are skipped. Returns the
-- Google status, so the app learns the month's total with every batch.
create or replace function public.map_tile_usage_add(p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r jsonb;
  d date;
  n bigint;
  today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if auth.uid() is null then
    raise exception 'sign in required';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 100 then
    raise exception 'expected an array of at most 100 rows';
  end if;
  for r in select value from jsonb_array_elements(p_rows) loop
    continue when jsonb_typeof(r) <> 'object'
      or coalesce(r->>'day', '') !~ '^\d{4}-\d{2}-\d{2}$'
      or coalesce(r->>'tiles', '') !~ '^[0-9]{1,7}$'
      or coalesce(r->>'provider', '') not in ('google', 'maptiler', 'osm', 'esri')
      or coalesce(r->>'layer', '') not in ('street', 'satellite');
    d := (r->>'day')::date;
    n := (r->>'tiles')::bigint;
    continue when d < today - 3 or d > today + 1 or n < 1 or n > 200000;
    insert into public.map_tile_usage as u (day, provider, layer, tiles)
    values (d, r->>'provider', r->>'layer', n)
    on conflict (day, provider, layer)
      do update set tiles = u.tiles + excluded.tiles, updated_at = now();
  end loop;
  return public.map_tile_google_status();
end;
$$;

revoke all on function public.map_tile_usage_add(jsonb) from public, anon;
grant execute on function public.map_tile_usage_add(jsonb) to authenticated;
