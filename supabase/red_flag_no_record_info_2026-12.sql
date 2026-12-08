-- Plots near the land with no digitised revenue record are not a red flag.
--
-- They made almost every lead amber ("Revenue records: check records") —
-- 142 of 178 for that alone. Now the item is info (shown in the app as a
-- highlighted "No digitised record — check manually" note) and the revenue
-- line stays clear unless real government land (burial / water / natham)
-- is near. New checks write it this way; this fixes the saved ones.

update public.lead_red_flags f
   set payload = jsonb_set(
         jsonb_set(
           f.payload,
           '{items}',
           (select coalesce(jsonb_agg(
                     case
                       when i->>'kind' = 'revenue'
                            and coalesce(i->>'what', '') like 'No digitised record%'
                       then i || '{"level": "info", "check": true}'::jsonb
                       else i
                     end
                     order by n), '[]'::jsonb)
              from jsonb_array_elements(f.payload->'items') with ordinality as t(i, n))),
         '{kinds,revenue}',
         to_jsonb(
           case
             when f.payload->'kinds'->>'revenue' = 'unchecked' then 'unchecked'
             when exists (select 1 from jsonb_array_elements(f.payload->'items') i
                           where i->>'kind' = 'revenue' and i->>'level' = 'red') then 'red'
             when exists (select 1 from jsonb_array_elements(f.payload->'items') i
                           where i->>'kind' = 'revenue' and i->>'level' = 'amber'
                             and coalesce(i->>'what', '') not like 'No digitised record%') then 'amber'
             else 'clear'
           end))
 where exists (select 1 from jsonb_array_elements(coalesce(f.payload->'items', '[]'::jsonb)) i
                where i->>'kind' = 'revenue'
                  and coalesce(i->>'what', '') like 'No digitised record%'
                  and i->>'level' = 'amber');
