-- Profitability sheets (management only).
--
-- One row per lead per stage:
--   stage 1 — on the terms typed at the site visit,
--   stage 2 — revised after the land owner confirms.
-- The sheet's figures follow the lead's terms and the nearby competitor
-- prices automatically; a row keeps only what management changed by hand
-- (overrides), any extra cost lines, and the latest verdict for lists.

create table if not exists public.lead_profitability (
  lead_id text not null references public.land_leads(id) on delete cascade,
  stage smallint not null check (stage in (1, 2)),
  overrides jsonb not null default '{}'::jsonb,
  extra_costs jsonb not null default '[]'::jsonb,
  note text not null default '',
  verdict text not null default '',
  return_min numeric,
  updated_by text not null default '',
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  primary key (lead_id, stage)
);

comment on table public.lead_profitability is
  'Management''s profitability sheet per lead: stage 1 on the site visit '
  'terms, stage 2 after the owner confirms. Only hand-changed figures are '
  'stored; the rest follow the lead''s terms and competitor prices.';

alter table public.lead_profitability enable row level security;

drop policy if exists "profitability for management" on public.lead_profitability;
create policy "profitability for management" on public.lead_profitability
  for all to authenticated
  using (public.current_access_role() = 'admin')
  with check (public.current_access_role() = 'admin');

revoke all on public.lead_profitability from anon;
grant select, insert, update, delete on public.lead_profitability to authenticated;
