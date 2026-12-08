-- One staff decision records document review and confirms the reservation atomically.
begin;
create function public.admin_approve_and_confirm_booking(
 p_booking_id uuid,p_verification_id uuid,p_document_ids uuid[],
 p_unit_id uuid default null,p_license_expiration_date date default null
) returns void language plpgsql security definer set search_path='' as $$
declare b public.bookings%rowtype; v public.customer_verifications%rowtype;
 current_documents uuid[]; component text;
begin
 if not private.is_active_admin() then raise exception 'Administrator access required';end if;
 select * into b from public.bookings where id=p_booking_id for update;
 if b.id is null or b.status not in ('submitted','pending','confirmed') then raise exception 'Booking is no longer awaiting approval';end if;
 select * into v from public.customer_verifications where id=p_verification_id and booking_id=b.id for update;
 if v.id is null then raise exception 'Verification not found';end if;
 select array_agg(id order by id) into current_documents from public.verification_documents where verification_id=v.id and replaced_at is null;
 if current_documents is distinct from (select array_agg(id order by id) from unnest(p_document_ids) id) then raise exception 'Documents changed during review';end if;
 if not exists(select 1 from public.verification_documents where verification_id=v.id and replaced_at is null and document_kind='drivers_license_front')
 or not exists(select 1 from public.verification_documents where verification_id=v.id and replaced_at is null and document_kind=case when v.customer_type='international_visitor' then 'passport' else 'government_id' end) then
  raise exception 'Required identity and license uploads are missing';end if;
 if v.license_expiration_date is null then
  perform public.admin_record_verification_license_expiry(v.id,p_license_expiration_date,p_document_ids);
 end if;
 -- Staff inspect the uploaded evidence directly. OCR results are not an approval gate.
 foreach component in array array['identity','license','entitlement','international'] loop
  if component='international' and v.customer_type<>'international_visitor' and v.international_status in ('not_applicable','not_required') then continue;end if;
  -- Re-record current category decisions so retries also repair a partially completed review.
  perform public.admin_review_verification(v.id,component,'approved','Staff inspected the current identity and driving documents and approved authenticity, ownership, validity and motorcycle riding eligibility.');
 end loop;
 if b.status in ('pending','submitted') then
  if p_unit_id is null then raise exception 'Select an available motorcycle';end if;
  perform public.admin_confirm_booking(b.id,p_unit_id);
 end if;
end;$$;
revoke all on function public.admin_approve_and_confirm_booking(uuid,uuid,uuid[],uuid,date) from public,anon,service_role;
grant execute on function public.admin_approve_and_confirm_booking(uuid,uuid,uuid[],uuid,date) to authenticated;
notify pgrst,'reload schema';
commit;
