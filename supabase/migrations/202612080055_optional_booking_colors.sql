-- Colors are listing information; new customer requests do not need a preference.
begin;
set local lock_timeout='5s';
set local statement_timeout='45s';
do $patch$
declare definition text; fragment text;
begin
 definition:=pg_get_functiondef('public.submit_guest_booking_request_core(jsonb,text)'::regprocedure);
 fragment:=$remove$if selected_color is null and exists(select 1 from public.motorcycle_units where motorcycle_model_id=model and archived_at is null and private.normalize_motorcycle_color(color) is not null) then
  raise exception 'Choose your preferred motorcycle color';
 end if;$remove$;
 if position(fragment in definition)=0 then raise exception 'Guest submission differs from reviewed color baseline';end if;
 definition:=replace(definition,fragment,'');
 -- Auto-assignment must satisfy selected unit-specific accessories across all colors.
 fragment:='order by u.internal_unit_code for update of u skip locked limit 1;';
 if position(fragment in definition)=0 then raise exception 'Guest unit selection differs from reviewed baseline';end if;
 definition:=replace(definition,fragment,$filter$and not exists (
  select 1 from jsonb_array_elements(coalesce(p_payload->'p_extra_items','[]'::jsonb)) requested(item)
  join public.booking_extras_catalog extra on extra.id=(requested.item->>'id')::uuid
  where (requested.item->>'quantity')::integer>0 and cardinality(extra.compatible_unit_ids)>0
    and not (u.id=any(extra.compatible_unit_ids))
 ) order by u.internal_unit_code for update of u skip locked limit 1;$filter$);
 definition:=replace(definition,'Selected color is unavailable for these dates. Choose another color or rental period.','No motorcycle is available for these dates and selected accessories. Choose another rental period or update your accessories.');
 execute definition;
end;$patch$;
drop trigger if exists bookings_require_color_on_insert on public.bookings;
create function public.get_public_motorcycle_colors(p_model_ids uuid[])
returns table(motorcycle_model_id uuid,colors text[])
language sql stable security definer set search_path='' as $$
 select u.motorcycle_model_id,array_agg(distinct private.normalize_motorcycle_color(u.color) order by private.normalize_motorcycle_color(u.color))
 from public.motorcycle_units u join public.motorcycle_models model on model.id=u.motorcycle_model_id
 where model.id=any(p_model_ids) and model.is_published and model.archived_at is null
  and u.archived_at is null and private.normalize_motorcycle_color(u.color) is not null
 group by u.motorcycle_model_id;
$$;
revoke all on function public.get_public_motorcycle_colors(uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.get_public_motorcycle_colors(uuid[]) to anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
