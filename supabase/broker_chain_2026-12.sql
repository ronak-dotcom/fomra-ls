-- How close the broker is to the land owner: 0 = knows the owner directly,
-- 1..3 = that many people in between, 4 = four or more. Null = not recorded.
alter table public.land_leads
  add column if not exists broker_chain smallint
  check (broker_chain is null or broker_chain between 0 and 4);
comment on column public.land_leads.broker_chain is
  '0 = broker knows the owner directly; 1-3 = people in between; 4 = 4 or more; null = not recorded';
