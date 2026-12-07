-- Guest checkout no longer requires transcribing license metadata.
-- Staff can record a missing expiry from the current uploaded license before review.
begin;
create function public.admin_record_verification_license_expiry(
 p_verification_id uuid,p_license_expiration_date date,p_document_ids uuid[]
) returns void language plpgsql security definer set search_path='' as $$
declare v public.customer_verifications%rowtype; b public.bookings%rowtype; current_documents uuid[];
begin
 if not private.is_active_admin() then raise exception 'Administrator access required';end if;
 select booking.* into b from public.bookings booking join public.customer_verifications verification on verification.booking_id=booking.id
 where verification.id=p_verification_id for update of booking;
 if b.id is null or b.status not in ('submitted','pending','confirmed') then raise exception 'Eligible booking required';end if;
 select * into v from public.customer_verifications where id=p_verification_id for update;
 if v.overall_status in ('approved','rejected') then raise exception 'Use the correction workflow for a completed verification decision';end if;
 if p_license_expiration_date is null or p_license_expiration_date<greatest((now() at time zone 'Asia/Manila')::date,(b.start_at at time zone 'Asia/Manila')::date) then
  raise exception 'Read a license expiry valid through pickup from the uploaded license';end if;
 select array_agg(id order by id) into current_documents from public.verification_documents where verification_id=v.id and replaced_at is null;
 if current_documents is distinct from (select array_agg(id order by id) from unnest(p_document_ids) id)
 or not exists(select 1 from public.verification_documents where verification_id=v.id and replaced_at is null and document_kind='drivers_license_front') then
  raise exception 'Documents changed during review';end if;
 if v.license_expiration_date is not null then
  if v.license_expiration_date=p_license_expiration_date then return;end if;
  raise exception 'Existing license expiry cannot be rewritten; use the correction workflow';
 end if;
 update public.customer_verifications set license_expiration_date=p_license_expiration_date where id=v.id;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,metadata)
 values(auth.uid(),'verification.license_expiry_recorded','customer_verification',v.id,jsonb_build_object('license_expiration_date',p_license_expiration_date,'document_ids',p_document_ids));
end;$$;
revoke all on function public.admin_record_verification_license_expiry(uuid,date,uuid[]) from public,anon,service_role;
grant execute on function public.admin_record_verification_license_expiry(uuid,date,uuid[]) to authenticated;
notify pgrst,'reload schema';
commit;
