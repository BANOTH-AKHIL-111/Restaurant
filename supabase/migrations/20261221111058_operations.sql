create function private.alert(b uuid, target_role text, target_user uuid, body text) returns void
language sql set search_path=public,pg_temp as $$
 insert into notifications(branch_id,recipient_id,message)
 select b,id,body from profiles where branch_id=b and active and
 ((target_user is not null and id=target_user) or (target_user is null and role=target_role))
$$;
create function private.dispatch(op uuid, action text, data jsonb) returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
declare
 a profiles:=private.me(); o orders; t restaurant_tables; k kitchen_tickets; m menu_items; c table_cleaning_tasks;
 s restaurant_settings; prior synchronization_operations; p payments; bill bills; line jsonb; line_id uuid;
 qty int; sub bigint; disc bigint; tax bigint; due bigint; cash bigint; online bigint; result jsonb; receipt jsonb;
begin
 if a.id is null or op is null or action is null or data is null then raise exception 'An active account is required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(op::text,0));
 select * into prior from synchronization_operations where id=op;
 if found then
   if prior.actor_id<>a.id or prior.payload<>data or prior.action<>action then raise exception 'Operation ID conflict'; end if;
   return prior.result;
 end if;
 if action in ('order','add','serve','cancel','pay') and a.role<>'waiter' then raise exception 'Assigned waiter required'; end if;
 if action in ('start','ready') and a.role<>'chef' then raise exception 'Chef required'; end if;
 if action in ('add','serve','cancel','pay','bill','ready','start') then
   select * into strict o from orders where id=(data->>'order_id')::uuid and branch_id=a.branch_id for update;
   if action in ('add','serve','cancel','pay') and o.waiter_id<>a.id then raise exception 'Assigned waiter required'; end if;
   if action<>'bill' and o.status in ('completed','cancelled') then raise exception 'Order already closed'; end if;
   if action in ('pay','cancel','add') and (data->>'version')::int is distinct from o.version then raise exception 'Order changed. Review before retrying'; end if;
 end if;
 if action='order' then
   if data->>'kind'='dine-in' then
     select * into strict t from restaurant_tables where id=(data->>'table_id')::uuid and branch_id=a.branch_id for update;
     if t.status<>'available' then raise exception 'Table unavailable'; end if;
   end if;
   select * into strict s from restaurant_settings where branch_id=a.branch_id;
   insert into orders(branch_id,table_id,table_number,waiter_id,waiter_name,kind,terms)
    values(a.branch_id,t.id,t.number,a.id,a.name,data->>'kind',to_jsonb(s)) returning * into o;
 end if;
 if action in ('order','add') then
   if jsonb_typeof(data->'lines') is distinct from 'array' or jsonb_array_length(data->'lines') not between 1 and 200 then raise exception 'Select menu items'; end if;
   insert into kitchen_tickets(branch_id,order_id) values(a.branch_id,o.id) returning * into k;
   for line in select value from jsonb_array_elements(data->'lines') loop
     select * into strict m from menu_items where branch_id=a.branch_id and id=(line->>'id')::uuid and available for share;
     if m.price is distinct from (line->>'price')::bigint then raise exception 'Price changed. Review the menu'; end if;
     qty:=(line->>'quantity')::int;
     insert into order_items(branch_id,order_id,item_id,name,category,price,quantity,instructions)
      select a.branch_id,o.id,m.id,m.name,cat.name,m.price,qty,left(coalesce(line->>'instructions',''),500) from menu_categories cat where cat.id=m.category_id returning id into line_id;
     insert into kitchen_ticket_items(branch_id,ticket_id,line_id) values(a.branch_id,k.id,line_id);
   end loop;
   select sum(price*quantity) into sub from order_items where order_id=o.id;
   disc:=least(sub,(o.terms->>'fixed_discount')::bigint+round(sub::numeric*(o.terms->>'discount_bps')::int/10000));
   due:=sub-disc;
   tax:=round(due::numeric*(o.terms->>'gst_bps')::int/(10000+case when (o.terms->>'inclusive')::boolean then (o.terms->>'gst_bps')::int else 0 end));
   if not (o.terms->>'inclusive')::boolean then due:=due+tax; end if;
   update orders set subtotal=sub,discount=disc,gst=tax,total=due,version=version+1 where id=o.id returning * into o;
   update restaurant_tables set status=case when o.status='ongoing' then 'ongoing' else 'pending' end where id=o.table_id;
   perform private.alert(a.branch_id,'chef',null,'New kitchen ticket for order #'||o.number);
 elsif action in ('start','ready','serve') then
   select * into strict k from kitchen_tickets where id=(data->>'ticket_id')::uuid and order_id=o.id for update;
   if action='start' and k.status='pending' then update kitchen_tickets set status='preparing' where id=k.id;
   elsif action='ready' and k.status in ('pending','preparing') then
     update kitchen_tickets set status='ready' where id=k.id;
     update restaurant_tables set status='ready' where id=o.table_id;
     perform private.alert(a.branch_id,null,o.waiter_id,'Food ready for order #'||o.number);
   elsif action='serve' and k.status='ready' and not k.served then
     update kitchen_tickets set served=true where id=k.id;
     update orders set status='ongoing',version=version+1 where id=o.id returning * into o;
     update restaurant_tables set status=case when exists(select 1 from kitchen_tickets where order_id=o.id and status='ready' and not served) then 'ready' else 'ongoing' end where id=o.table_id;
   else raise exception 'Ticket state changed'; end if;
 elsif action='cancel' then
   update orders set status='cancelled',reason=left(data->>'reason',500),closed_at=now(),version=version+1 where id=o.id returning * into o;
   update kitchen_tickets set status='cancelled' where order_id=o.id and not served;
   update restaurant_tables set status='available' where id=o.table_id;
   perform private.alert(a.branch_id,'chef',null,'Order #'||o.number||' cancelled');
   insert into activity_logs(branch_id,actor_id,actor_role,actor_name,action,record_id,current_value) values(a.branch_id,a.id,a.role,a.name,'Cancelled order',o.id,to_jsonb(o.reason));
 elsif action='pay' then
   if o.status<>'ongoing' or exists(select 1 from kitchen_tickets where order_id=o.id and not served) then raise exception 'Serve all items before collecting payment'; end if;
   cash:=(data->>'cash')::bigint; online:=(data->>'online')::bigint;
   if cash is null or online is null or cash<0 or online<0 or online>o.total or cash+online<o.total then raise exception 'Payment must cover the bill'; end if;
   insert into payments(branch_id,order_id,received,change) values(a.branch_id,o.id,o.total,cash+online-o.total) returning * into p;
   insert into payment_splits(branch_id,payment_id,method,amount) values(a.branch_id,p.id,'cash',o.total-online),(a.branch_id,p.id,'online',online);
   update orders set status='completed',closed_at=now(),version=version+1 where id=o.id returning * into o;
   if o.table_id is not null then
     insert into table_cleaning_tasks(branch_id,order_id,table_id) values(a.branch_id,o.id,o.table_id);
     update restaurant_tables set status='cleaning' where id=o.table_id;
     perform private.alert(a.branch_id,'cleaner',null,'Table '||o.table_number||' needs cleaning');
   end if;
   perform private.alert(a.branch_id,'cashier',null,'Payment received for order #'||o.number);
 elsif action='bill' then
   if a.role not in ('cashier','owner','manager') or o.status<>'completed' then raise exception 'Completed sale required'; end if;
   select * into bill from bills where order_id=o.id;
   if not found then
     select jsonb_build_object('restaurant',r.name,'order',to_jsonb(o),'items',(select jsonb_agg(to_jsonb(i) order by i.name) from order_items i where i.order_id=o.id),
      'payment',to_jsonb(pay),'splits',(select jsonb_agg(to_jsonb(ps)) from payment_splits ps where ps.payment_id=pay.id))
     into receipt from payments pay join branches b on b.id=o.branch_id join restaurants r on r.id=b.restaurant_id where pay.order_id=o.id;
     insert into bills(branch_id,order_id,snapshot) values(a.branch_id,o.id,receipt) returning * into bill;
   end if;
   result:=to_jsonb(bill);
 elsif action in ('clean_start','clean_done') then
   if a.role not in ('cleaner','manager','owner') then raise exception 'Cleaner required'; end if;
   select * into strict c from table_cleaning_tasks where id=(data->>'id')::uuid and branch_id=a.branch_id for update;
   if c.status='done' or (action='clean_start' and c.status<>'waiting') then raise exception 'Task state changed'; end if;
   update table_cleaning_tasks set status=case when action='clean_done' then 'done' else 'cleaning' end, finished_at=case when action='clean_done' then now() end where id=c.id;
   if action='clean_done' then update restaurant_tables set status='available' where id=c.table_id; end if;
 elsif action='check_in' then
   insert into attendance(branch_id,profile_id) values(a.branch_id,a.id);
 elsif action='check_out' then
   update attendance set checked_out=now() where profile_id=a.id and checked_out is null;
   if not found then raise exception 'No open attendance session'; end if;
 elsif action='read' then
   update notifications set read_at=coalesce(read_at,now()) where id=(data->>'id')::uuid and recipient_id=a.id;
 elsif action='token' then
   insert into device_tokens(branch_id,profile_id,token) values(a.branch_id,a.id,data->>'token')
    on conflict(token) do update set profile_id=a.id, branch_id=a.branch_id;
 else raise exception 'Unknown operation'; end if;
 if action in ('order','serve','pay','cancel') then
   insert into order_status_history(branch_id,order_id,status,actor_id) values(a.branch_id,o.id,o.status,a.id);
 end if;
 result:=coalesce(result,jsonb_build_object('order_id',o.id,'ticket_id',k.id,'version',o.version));
 insert into synchronization_operations(id,actor_id,branch_id,action,payload,result) values(op,a.id,a.branch_id,action,data,result);
 return result;
end $$;
create function public.operate(op uuid, action text, data jsonb) returns jsonb language sql set search_path='' as $$ select private.dispatch(op,action,data) $$;
revoke all on function private.alert(uuid,text,uuid,text),private.dispatch(uuid,text,jsonb),public.operate(uuid,text,jsonb) from public,anon;
grant execute on function private.dispatch(uuid,text,jsonb),public.operate(uuid,text,jsonb) to authenticated;

