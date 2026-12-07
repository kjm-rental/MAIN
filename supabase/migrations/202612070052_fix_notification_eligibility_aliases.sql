-- Repair PL/pgSQL record/SQL alias collisions in notification eligibility.
-- Preserve all recipient binding, status, consent and delivery gates.
begin;
set local lock_timeout='5s';
set local statement_timeout='30s';
do $$ begin
 if md5(pg_get_functiondef('private.kjm_notification_eligible(public.notification_outbox)'::regprocedure)) not in ('46667e65082346505472f7de703d95ea','0bb7acad6b3fef1cfed8cf53dacbc9e1') then
  raise exception 'Notification eligibility function differs from reviewed baseline';
 end if;
end $$;
CREATE OR REPLACE FUNCTION private.kjm_notification_eligible(p notification_outbox)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.bookings%rowtype;
begin
 if p.event_type='pickup_instructions' then return exists(
  select 1 from public.booking_pickup_instructions i join public.bookings pickup_booking on pickup_booking.id=i.booking_id
  where pickup_booking.id=p.booking_id and pickup_booking.status='confirmed' and pickup_booking.start_at>now()
  and i.revision::text=p.payload->>'pickupRevision'
  and i.location=p.payload->>'pickupLocation' and i.instructions=p.payload->>'pickupInstructions'); end if;
 if p.event_type='documents_received' then return exists(select 1 from public.bookings document_booking join public.booking_terms_acceptances t on t.booking_id=document_booking.id where document_booking.id=p.booking_id and document_booking.status in ('submitted','pending','confirmed')); end if;
 if p.payload ? 'documentCheckId' then
  if not exists(select 1 from public.customer_verifications v join public.bookings risk_booking on risk_booking.id=v.booking_id where v.booking_id=p.booking_id and risk_booking.status in ('submitted','pending','confirmed') and v.document_check_id::text=p.payload->>'documentCheckId') then return false; end if;
  if p.event_type='document_checks_passed' then return exists(select 1 from public.customer_verifications where booking_id=p.booking_id and document_check_status='DOCUMENT_CHECKS_PASSED'); end if;
  if p.event_type='verification_action' then return exists(select 1 from public.customer_verifications where booking_id=p.booking_id and document_check_status='CORRECTION_REQUIRED' and overall_status not in ('approved','rejected')); end if;
  if p.event_type='verification_manual_review' then return exists(select 1 from public.customer_verifications where booking_id=p.booking_id and document_check_status='MANUAL_REVIEW_REQUIRED' and overall_status not in ('approved','rejected')); end if;
 end if;
 if p.event_type='admin_booking_requested' then return exists(select 1 from public.bookings where id=p.booking_id and status in ('pending','submitted','confirmed')); end if;
 if p.event_type='admin_manual_review' then return exists(select 1 from public.bookings booking join public.customer_verifications verification on verification.booking_id=booking.id where booking.id=p.booking_id and booking.status in ('pending','submitted','confirmed') and verification.overall_status in ('submitted','under_review','rejected','resubmission_required')); end if;
 if p.event_type like 'admin\_%' escape '\' then
  p.event_type:=substr(p.event_type,7);
  if p.event_type='manual_review' then p.event_type:='verification_action'; end if;
 end if;
 select * into b from public.bookings where id=p.booking_id;
 if b.id is null then return false; end if;
 if p.event_type in ('pickup_reminder','pickup_summary') then return b.status='confirmed' and b.start_at>now() and (p.payload->>'pickupAt')::timestamptz=b.start_at; end if;
 if p.event_type='return_reminder' then return b.status='active' and b.end_at>now() and (p.payload->>'returnAt')::timestamptz=b.end_at; end if;
 if p.event_type='overdue' then return b.status='active' and b.end_at<now() and (p.payload->>'returnAt')::timestamptz=b.end_at; end if;
 if p.event_type='booking_requested' then return b.status in ('pending','submitted'); end if;
 if p.event_type='booking_approved' then return b.status in ('confirmed','active'); end if;
 if p.event_type in ('verification_action','verification_rejected') then return b.status in ('pending','submitted','confirmed') and exists(select 1 from public.customer_verifications where booking_id=b.id and overall_status in ('rejected','resubmission_required')); end if;
 if p.event_type='verification_manual_review' then return b.status in ('pending','submitted','confirmed') and exists(select 1 from public.customer_verifications where booking_id=b.id and overall_status='under_review'); end if;
 if p.event_type='verification_review' then return b.status in ('pending','submitted','confirmed'); end if;
 if p.event_type='verification_approved' then return exists(select 1 from public.customer_verifications where booking_id=b.id and overall_status='approved' and identity_status='approved' and license_status='approved' and entitlement_status='approved' and international_status in ('approved','not_applicable') and reviewed_by is not null and license_expiration_date>=(now() at time zone 'Asia/Manila')::date and (customer_type<>'international_visitor' or international_status='approved') and exists(select 1 from public.verification_documents d where d.booking_id=b.id and d.document_kind='drivers_license_front' and d.replaced_at is null and d.status='approved') and exists(select 1 from public.verification_documents d where d.booking_id=b.id and d.document_kind=case when customer_type='international_visitor' then 'passport' else 'government_id' end and d.replaced_at is null and d.status='approved')); end if;
 if p.event_type='booking_modified' then return b.status='confirmed'; end if;
 if p.event_type in ('rental_completed','review_request') then return b.status='completed'; end if;
 -- Receipts and physical history remain valid after cancellation/expiry.
 return true;
end; $function$;

commit;
