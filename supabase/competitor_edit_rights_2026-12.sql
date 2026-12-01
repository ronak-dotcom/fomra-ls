-- Competitor projects: only the owner, the owner's RM / Head (reporting
-- line) and management edit a project. Everyone signed in can still add a
-- project, log a price check (prices, plots sold / left), link their own
-- leads, add photos / videos and add a sales contact.

create or replace function public.can_edit_competitor(p_owner_email text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.current_access_role() = 'admin'
    or (
      coalesce(trim(p_owner_email), '') <> ''
      and (
        lower(trim(p_owner_email)) = lower(trim(coalesce(public.current_user_email(), '')))
        or exists (
          select 1
          from auth.users u
          where lower(u.email) = lower(trim(p_owner_email))
            and auth.uid() is not null
            and u.id <> auth.uid()
            and public.is_in_reporting_line_of(auth.uid(), u.id)
        )
      )
    );
$$;

create or replace function public.can_edit_competitor_project(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.competitor_projects
    where id = p_project_id and public.can_edit_competitor(owner_email)
  );
$$;

-- Storage paths are "<project id>/<file>".
create or replace function public.can_edit_competitor_path(p_name text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.competitor_projects
    where id::text = split_part(p_name, '/', 1)
      and public.can_edit_competitor(owner_email)
  );
$$;

-- Project row: others may only move the price-check columns (and fill the
-- main sales contact when there was none). Changing the owner is
-- management only.
create or replace function public.guard_competitor_project_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  free text[] := array['pre_launch_price', 'quoted_price', 'negotiated_price',
                       'last_checked_at', 'updated_at'];
begin
  if (new.owner_email is distinct from old.owner_email
      or new.owner_name is distinct from old.owner_name)
     and public.current_access_role() <> 'admin' then
    raise exception 'Only management can change who owns a competitor project';
  end if;
  if public.can_edit_competitor(old.owner_email) then
    return new;
  end if;
  if coalesce(old.sales_person, '') = '' and coalesce(old.sales_phone, '') = '' then
    free := free || array['sales_person', 'sales_phone'];
  end if;
  if (to_jsonb(new) - free) is distinct from (to_jsonb(old) - free) then
    raise exception 'Only the owner, their RM / Head or management can edit this project';
  end if;
  return new;
end;
$$;

create or replace trigger guard_competitor_project_update
  before update on public.competitor_projects
  for each row execute function public.guard_competitor_project_update();

-- Phases: others may only update plots sold / left (a price check).
create or replace function public.guard_competitor_phase_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.can_edit_competitor_project(old.project_id) then
    return new;
  end if;
  if (to_jsonb(new) - array['sold', 'available'])
       is distinct from (to_jsonb(old) - array['sold', 'available']) then
    raise exception 'Only the owner, their RM / Head or management can edit the phases';
  end if;
  return new;
end;
$$;

create or replace trigger guard_competitor_phase_update
  before update on public.competitor_phases
  for each row execute function public.guard_competitor_phase_update();

alter policy "authenticated add competitor_phases" on public.competitor_phases
  with check (public.can_edit_competitor_project(project_id));
alter policy "authenticated remove competitor_phases" on public.competitor_phases
  using (public.can_edit_competitor_project(project_id));

-- Contacts: anyone adds; only editors change or remove.
alter policy "authenticated update competitor_contacts" on public.competitor_contacts
  using (public.can_edit_competitor_project(project_id))
  with check (public.can_edit_competitor_project(project_id));
alter policy "authenticated delete competitor_contacts" on public.competitor_contacts
  using (public.can_edit_competitor_project(project_id));

-- Photos / videos: anyone adds; only editors remove.
alter policy "authenticated remove competitor_media" on public.competitor_media
  using (public.can_edit_competitor_project(project_id));
alter policy "authenticated can remove competitor media" on storage.objects
  using (bucket_id = 'competitor-media' and public.can_edit_competitor_path(name));

-- Price checks: anyone logs one; only editors change a logged one.
alter policy "authenticated update competitor_checks" on public.competitor_checks
  using (public.can_edit_competitor_project(project_id))
  with check (public.can_edit_competitor_project(project_id));

-- Lead links: only to / from leads the person can see.
alter policy "authenticated add competitor_lead_links" on public.competitor_lead_links
  with check (public.can_access_lead(lead_id));
alter policy "authenticated remove competitor_lead_links" on public.competitor_lead_links
  using (public.can_access_lead(lead_id));
