-- Optional document metadata is reviewed from uploaded evidence, not entered at checkout.
-- Missing details stay NULL. Explicitly expired licenses still fail validation.
-- Required private identity/license documents and handover approval checks remain intact.
begin;
set local lock_timeout='5s';
set local statement_timeout='45s';
do $patch$
declare definition text; fragment text;
begin
 definition:=pg_get_functiondef('public.submit_guest_booking_request_core(jsonb,text)'::regprocedure);
 fragment:=$remove$length(btrim(coalesce(p_payload->>'p_license_country','')))=0 or $remove$;
 if position(fragment in definition)=0 then raise exception 'Unexpected guest submission definition; review document simplification'; end if;
 definition:=replace(definition,fragment,'');
 execute definition;
 definition:=pg_get_functiondef('public.finalize_guest_booking_request(uuid,text,text,boolean)'::regprocedure);
 foreach fragment in array array[
  $remove$ or length(trim(coalesce(v.license_issuing_country,'')))=0$remove$,
  $remove$ or v.license_expiration_date is null$remove$
 ] loop
  if position(fragment in definition)=0 then raise exception 'Unexpected guest finalization definition; review document simplification'; end if;
  definition:=replace(definition,fragment,'');
 end loop;
 execute definition;
end;$patch$;
notify pgrst,'reload schema';
commit;
