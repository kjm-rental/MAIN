-- A secondary Telegram recipient gets an independent existing outbox row and lease.
-- No provider calls, historical backfill, or activation changes.
begin;
create function public.notification_expand_telegram(p_id uuid,p_lease uuid,p_chats text[])
returns void language plpgsql security definer set search_path='' as $$
declare n public.notification_outbox%rowtype; chat text;
begin
 select * into n from public.notification_outbox where id=p_id for update;
 if n.id is null or p_lease is null or n.channel<>'telegram' or n.recipient_reference<>'operations'
 or n.is_test or n.simulated or n.status<>'processing' or n.lease_token is distinct from p_lease or n.lease_until<=now()
 then raise exception 'Invalid Telegram lease'; end if;
 if p_chats is null or cardinality(p_chats)<>1 then raise exception 'One additional account required'; end if;
 foreach chat in array p_chats loop
  if chat is null or chat !~ '^[1-9][0-9]{0,15}$' or chat::numeric>9007199254740991 then raise exception 'Invalid private chat'; end if;
  insert into public.notification_outbox(event_key,booking_id,booking_reference,event_type,channel,recipient_reference,template_version,payload,is_test,created_at)
  values(n.event_key,n.booking_id,n.booking_reference,n.event_type,'telegram','telegram:'||chat,n.template_version,n.payload,false,n.created_at)
  on conflict(event_key,channel,recipient_reference) do nothing;
 end loop;
end; $$;
revoke all on function public.notification_expand_telegram(uuid,uuid,text[]) from public,anon,authenticated;
grant execute on function public.notification_expand_telegram(uuid,uuid,text[]) to service_role;
commit;
