-- No provider traffic; leases and cancellations are rolled back.
begin;
set local lock_timeout='5s';set local statement_timeout='30s';
create temporary table eligibility_checks(name text,passed boolean);
do $$ declare item public.notification_outbox%rowtype; n integer:=0; begin
 for item in select * from public.notification_outbox loop
  perform private.kjm_notification_eligible(item);n:=n+1;
 end loop;
 if n=0 then raise exception 'No notification fixtures checked'; end if;
 insert into eligibility_checks values('All existing notification eligibility branches execute without ambiguity',true);
 select * into item from public.notification_outbox limit 1;
 item.event_type:='pickup_instructions';perform private.kjm_notification_eligible(item);
 item.event_type:='documents_received';perform private.kjm_notification_eligible(item);
 insert into eligibility_checks values('Pickup instructions and document receipt branches execute',true);
 perform public.notification_claim('resend',false);
 perform public.notification_claim('telegram',false);
 insert into eligibility_checks values('Both worker queue claims complete',true);
end $$;
select * from eligibility_checks;
rollback;
