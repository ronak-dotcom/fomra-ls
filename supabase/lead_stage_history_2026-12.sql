-- Stage history for reports (Stuck leads, Conversion & speed, Weekly
-- summary): every recorded status change of the leads the caller may open.
-- audit_logs itself stays management-only; this returns just the lead id,
-- old / new status and when, and only for leads can_access_lead() allows.
create or replace function public.lead_stage_history()
returns table (lead_id text, old_value text, new_value text, changed_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select a.lead_id,
         coalesce(a.old_value, ''),
         coalesce(a.new_value, ''),
         a."timestamp"
    from public.audit_logs a
   where a.entity_type = 'lead'
     and a.field = 'status'
     and a.lead_id is not null
     and public.can_access_lead(a.lead_id)
   order by a."timestamp";
$$;

revoke all on function public.lead_stage_history() from public, anon;
grant execute on function public.lead_stage_history() to authenticated;
