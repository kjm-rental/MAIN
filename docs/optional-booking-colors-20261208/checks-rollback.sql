-- Full guest submission path; no provider calls, all fixture rows rolled back.
begin;
set local lock_timeout='5s';set local statement_timeout='30s';
select set_config('request.jwt.claim.role','service_role',true);
select set_config('request.jwt.claim.sub',(select auth_user_id::text from public.admin_users where is_active limit 1),true);
update public.notification_settings set telegram_enabled=false,resend_enabled=false where id;
do $$
declare model uuid:=gen_random_uuid(); black_unit uuid:=gen_random_uuid(); white_unit uuid:=gen_random_uuid();
 extra uuid:=gen_random_uuid(); payload jsonb; made record; again record; first_booking uuid; second_booking uuid; colors text[];
begin
 insert into public.motorcycle_models(id,slug,brand,model_name,display_name,daily_rate_php,is_published)
 values(model,'synthetic-colors-'||model,'Synthetic','Color pool','Synthetic color pool',499,true);
 insert into public.motorcycle_units(id,motorcycle_model_id,internal_unit_code,registration_plate,color,status)
 values(black_unit,model,'SYN-A-'||black_unit,'S'||upper(substr(black_unit::text,1,8)),'Black','available'),
 (white_unit,model,'SYN-B-'||white_unit,'S'||upper(substr(white_unit::text,1,8)),'White','available');
 insert into public.booking_extras_catalog(id,name,price_php,is_available,is_active,total_quantity,max_per_booking,compatible_model_ids,compatible_unit_ids)
 values(extra,'Synthetic unit accessory '||extra,100,true,true,1,1,array[model],array[white_unit]);
 select c.colors into colors from public.get_public_motorcycle_colors(array[model]) c;
 if colors is distinct from array['Black','White'] then raise exception 'Listing colors are missing or duplicated';end if;
 payload:=jsonb_build_object('p_idempotency_key',gen_random_uuid(),'p_model_id',model,'p_start_at','2034-03-12T01:00:00Z','p_end_at','2034-03-13T01:00:00Z',
 'p_extra_items',jsonb_build_array(jsonb_build_object('id',extra,'quantity',1)),'p_full_name','Synthetic no color booking','p_email','color-pool@example.invalid','p_phone','+639000000000','p_country','Philippines','p_customer_type','philippine_resident',
 'p_privacy_consent',true,'p_declaration',true,'p_deposit_option','cash','p_policy_version',(select updated_at from public.security_deposit_settings where id),'p_document_type',null,'p_payment_method','cash','p_services','{"delivery":null,"collection":null}'::jsonb,
 'p_expected_service_centavos',0,'p_expected_delivery_centavos',0,'p_expected_collection_centavos',0);
 select * into made from public.submit_guest_booking_request_with_color(payload,repeat('a',64));
 first_booking:=made.booking_id;
 if not exists(select 1 from public.bookings where id=first_booking and selected_color is null) then raise exception 'Color-free guest request was not saved';end if;
 if not exists(select 1 from public.booking_inventory_holds where booking_id=first_booking and motorcycle_unit_id=white_unit) then raise exception 'Auto-assignment ignored accessory compatibility';end if;
 select * into again from public.submit_guest_booking_request_with_color(payload,repeat('a',64));
 if again.booking_id<>first_booking or (select count(*) from public.booking_inventory_holds where booking_id=first_booking)<>1 then raise exception 'Retry duplicated the reservation';end if;
 payload:=payload||jsonb_build_object('p_idempotency_key',gen_random_uuid(),'p_extra_items','[]'::jsonb);
 select * into made from public.submit_guest_booking_request_with_color(payload,repeat('b',64));
 second_booking:=made.booking_id;
 if not exists(select 1 from public.booking_inventory_holds where booking_id=second_booking and motorcycle_unit_id=black_unit) then raise exception 'Remaining color was excluded from model availability';end if;
 begin
  perform public.submit_guest_booking_request_with_color(payload||jsonb_build_object('p_idempotency_key',gen_random_uuid()),repeat('c',64));
  raise exception 'UNEXPECTED_OVERBOOKING';
 exception when raise_exception then if sqlerrm='UNEXPECTED_OVERBOOKING' then raise;end if;end;
 if exists(select 1 from public.bookings where id in (first_booking,second_booking) and selected_color is not null) then raise exception 'Color preference was invented';end if;
end;$$;
rollback;
select 'Passed: no color required, listing colors, compatible accessory assignment, pooled availability across colors, idempotent retry and overbooking rejection. All synthetic rows rolled back.' as result;
