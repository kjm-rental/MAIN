-- TEMPLATE ONLY: replace placeholder IDs/email after reviewing the intended targets.
-- The executed version with private identifiers is retained outside the repository.
-- Explicit owner-authorized cleanup: three disposable Test/Marwin bookings.
-- Run as database administrator. Transactional; not a general migration.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '45s';
create temporary table cleanup_targets(id uuid primary key) on commit drop;
insert into cleanup_targets values
 ('00000000-0000-4000-8000-000000000001'),
 ('00000000-0000-4000-8000-000000000002'),
 ('00000000-0000-4000-8000-000000000003');
lock table public.bookings in exclusive mode;
lock table public.security_deposit_events, public.rental_inspections, public.paymongo_live_receipts in exclusive mode;
do $$
declare t record; n bigint;
begin
 if (select count(*) from public.bookings b join cleanup_targets x on x.id=b.id
     join public.customers c on c.id=b.customer_id
     where b.status in ('cancelled','expired') and lower(c.email)='test-owner@example.invalid'
       and lower(trim(c.full_name))='test') <> 3 then
   raise exception 'Cleanup target identity/status mismatch';
 end if;
 -- Lock child tables before examining or archiving them.
 for t in select distinct conrelid::regclass as tbl from pg_constraint
   where contype='f' and confrelid in ('public.bookings'::regclass,'public.customer_verifications'::regclass,'public.verification_documents'::regclass)
   order by 1 loop
   execute format('lock table %s in exclusive mode',t.tbl);
 end loop;
 foreach t.tbl in array array['public.payment_events','public.payments','public.payment_intents','public.security_deposit_events','public.rental_inspections'] loop
   execute format('select count(*) from %s where booking_id in (select id from cleanup_targets)',t.tbl) into n;
   if n<>0 then raise exception 'Cleanup blocked: financial or operational records in %',t.tbl; end if;
 end loop;
 if exists(select 1 from public.paymongo_live_receipts r join public.paymongo_live_checkouts c on c.id=r.checkout_id where c.booking_id in (select id from cleanup_targets)) or exists(select 1 from public.paymongo_live_checkouts where booking_id in (select id from cleanup_targets) and status <> 'session_created') then raise exception 'Checkout has receipts or progressed beyond an unpaid session'; end if;
end $$;
create table if not exists private.disposable_booking_cleanup_archive (
 cleanup_key text not null, table_name text not null, archived_at timestamptz not null default now(),
 rows jsonb not null, primary key(cleanup_key,table_name)
);
revoke all on private.disposable_booking_cleanup_archive from public,anon,authenticated,service_role;
insert into private.disposable_booking_cleanup_archive(cleanup_key,table_name,rows)
select '20261207-test-marwin','public.bookings',jsonb_agg(to_jsonb(b))
from public.bookings b join cleanup_targets x on x.id=b.id;
create temporary table cleanup_tables(tbl regclass primary key) on commit drop;
insert into cleanup_tables
select distinct conrelid from pg_constraint where contype='f' and confrelid='public.bookings'::regclass;
insert into cleanup_tables values ('public.verification_reviews') on conflict do nothing;
create temporary table cleanup_triggers(tbl regclass,name name) on commit drop;
insert into cleanup_triggers
select t.tgrelid,t.tgname from pg_trigger t join cleanup_tables c on c.tbl=t.tgrelid
where not t.tgisinternal and t.tgenabled='O';
do $$
declare t record; payload jsonb;
begin
 for t in select tbl from cleanup_tables order by tbl loop
   if t.tbl='public.verification_reviews'::regclass then
     select coalesce(jsonb_agg(to_jsonb(r)),'[]'::jsonb) into payload from public.verification_reviews r
     where verification_id in (select id from public.customer_verifications where booking_id in (select id from cleanup_targets));
   else
     execute format('select coalesce(jsonb_agg(to_jsonb(r)),''[]''::jsonb) from %s r where booking_id in (select id from cleanup_targets)',t.tbl) into payload;
   end if;
   insert into private.disposable_booking_cleanup_archive(cleanup_key,table_name,rows)
   values ('20261207-test-marwin',t.tbl::text,payload);
 end loop;
 -- Table locks prevent concurrent writes while immutable-row guards are suspended.
 for t in select * from cleanup_triggers loop
   execute format('alter table %s disable trigger %I',t.tbl,t.name);
 end loop;
 delete from public.verification_reviews where verification_id in
   (select id from public.customer_verifications where booking_id in (select id from cleanup_targets));
 delete from public.verification_documents where booking_id in (select id from cleanup_targets);
 for t in select tbl from cleanup_tables where tbl not in
   ('public.verification_reviews'::regclass,'public.verification_documents'::regclass,'public.customer_verifications'::regclass) order by tbl loop
   execute format('delete from %s where booking_id in (select id from cleanup_targets)',t.tbl);
 end loop;
 delete from public.customer_verifications where booking_id in (select id from cleanup_targets);
 delete from public.bookings where id in (select id from cleanup_targets);
 for t in select * from cleanup_triggers loop
   execute format('alter table %s enable trigger %I',t.tbl,t.name);
 end loop;
 if exists(select 1 from public.bookings where id in (select id from cleanup_targets)) then
   raise exception 'Cleanup verification failed';
 end if;
end $$;
select count(*) as remaining_target_bookings from public.bookings where id in (select id from cleanup_targets);
commit;
