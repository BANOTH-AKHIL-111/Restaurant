begin;
create temporary table fixture(k text primary key, v uuid);
grant select on fixture to authenticated;
do $$
declare owner_id uuid:=gen_random_uuid(); waiter uuid:=gen_random_uuid(); stranger uuid:=gen_random_uuid(); bid uuid; item menu_items; cfg restaurant_settings; sale jsonb; id1 uuid;id2 uuid; q jsonb; failed boolean; t restaurant_tables;
begin
 insert into auth.users(id,phone,phone_confirmed_at,raw_app_meta_data) values(owner_id,'919000000002',now(),'{}'),(stranger,'919000000003',now(),'{}'),(waiter,'919000000004',now(),jsonb_build_object('staff',true,'inviter',owner_id));
 perform set_config('request.jwt.claim.sub',stranger::text,true);perform open_restaurant('Second Owner','Second','second@example.test');
 perform set_config('request.jwt.claim.sub',owner_id::text,true);perform open_restaurant('First Owner','First','first@example.test');
 select branch_id into bid from profiles where id=owner_id;perform register_employee(waiter,'Waiter','waiter','Service',current_date,true);update profiles set reset_required=false where id=waiter;
 select * into cfg from restaurant_settings where branch_id=bid;
 perform manage('restaurant_settings',to_jsonb(cfg)||jsonb_build_object('previous',to_jsonb(cfg),'gst_bps',500,'discount_bps',1000));
 select * into item from menu_items where branch_id=bid and name='Plain Rice';
 select * into t from restaurant_tables where branch_id=bid and number=30;
 perform retire_table(t.id,t.number);
 perform manage('add_tables',jsonb_build_object('number',30,'count',1,'seats',2));
 perform set_config('request.jwt.claim.sub',waiter::text,true);
 q:=jsonb_build_object('kind','takeaway','lines',jsonb_build_array(jsonb_build_object('id',item.id,'price',item.price,'quantity',1)));
 sale:=operate(gen_random_uuid(),'order',q);id1:=(sale->>'order_id')::uuid;
 assert (select total=9450 and discount=1000 and gst=450 from orders where id=id1);
 sale:=operate(gen_random_uuid(),'order',q);id2:=(sale->>'order_id')::uuid;
 perform operate(gen_random_uuid(),'cancel',jsonb_build_object('version',1,'order_id',id2,'reason','Changed mind'));
 assert not exists(select 1 from payments where order_id=id2);
 assert not exists(select 1 from table_cleaning_tasks where order_id in(id1,id2));
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 select * into cfg from restaurant_settings where branch_id=bid;
 perform manage('restaurant_settings',to_jsonb(cfg)||jsonb_build_object('previous',to_jsonb(cfg),'inclusive',true,'fixed_discount',1000,'discount_bps',0));
 perform set_config('request.jwt.claim.sub',waiter::text,true);
 sale:=operate(gen_random_uuid(),'order',q);
 assert (select total=9000 and gst=429 from orders where id=(sale->>'order_id')::uuid);
 insert into fixture values('stranger',stranger),('waiter',waiter),('first_branch',bid),('owner',owner_id);
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub',(select v::text from fixture where k='stranger'),true);
do $$declare denied boolean:=false;begin
 assert not exists(select 1 from orders where branch_id=(select v from fixture where k='first_branch'));
 assert not exists(select 1 from menu_items where branch_id=(select v from fixture where k='first_branch'));
 begin update payments set received=0;exception when insufficient_privilege then denied:=true;end;assert denied;
end $$;
reset role;
update profiles set active=false where id=(select v from fixture where k='waiter');
set local role authenticated;
select set_config('request.jwt.claim.sub',(select v::text from fixture where k='waiter'),true);
do $$declare denied boolean:=false;begin
 assert not exists(select 1 from orders);
 begin perform operate(gen_random_uuid(),'check_in','{}');exception when others then denied:=true;end;assert denied;
end $$;
reset role;
select 'passed' as isolation_and_tax;
rollback;

