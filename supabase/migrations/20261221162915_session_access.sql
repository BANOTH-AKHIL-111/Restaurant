-- Verify authenticated HTTP sessions on the server on every access decision.
-- SQL integration fixtures use the standalone PostgreSQL request.jwt.claim.sub setting.
create or replace function private.me() returns public.profiles language sql stable security definer set search_path='' as $$
 select p from public.profiles p where p.id=auth.uid() and p.active and not p.reset_required
 and (nullif(current_setting('request.jwt.claims',true),'') is null or exists (
   select 1 from auth.sessions s
   where s.id=(nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id')::uuid and s.user_id=p.id
 ))
$$;
create function public.session_active() returns boolean language sql stable set search_path='' as $$
 select (private.me()).id is not null
$$;
create function public.replay_operation(expected_actor uuid, op uuid, action text, data jsonb)
returns jsonb language plpgsql set search_path='' as $$
begin
 if expected_actor is distinct from auth.uid() then raise exception 'Account changed. Sign in again'; end if;
 return private.dispatch(op,action,data);
end $$;
revoke all on function public.replay_operation(uuid,uuid,text,jsonb),public.session_active() from public,anon;
grant execute on function public.replay_operation(uuid,uuid,text,jsonb),public.session_active() to authenticated;

-- Allow immediate deactivation even during an open meal.
create or replace function private.manage(entity text, data jsonb) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare a profiles:=private.me(); target uuid:=(data->>'id')::uuid; b uuid:=a.branch_id; before_row jsonb; r uuid; rec profiles; first_num int; n int;
begin
 if a.id is null then raise exception 'Active account required'; end if;
 if entity='profile' then
   update profiles set name=nullif(trim(data->>'name'),''),email=data->>'email' where id=a.id; return a.id;
 end if;
 if a.role not in ('owner','manager') then raise exception 'Management access required'; end if;
 if entity not in ('restaurant','menu_items','menu_categories','restaurant_tables','restaurant_settings','employees','add_tables') then raise exception 'Unknown management action'; end if;
 if entity='restaurant' then
   if a.role<>'owner' then raise exception 'Owner required'; end if;
   update restaurants set name=trim(data->>'name') where id=(select restaurant_id from branches where id=b) returning id into r;
 elsif entity='add_tables' then
   first_num:=(data->>'number')::int; n:=(data->>'count')::int;
   if n not between 1 and 200 then raise exception 'Choose 1 to 200 tables'; end if;
   insert into restaurant_tables(branch_id,number,seats) select b,i,(data->>'seats')::int from generate_series(first_num,first_num+n-1) i;
 else
   if target is not null then
     execute format('select to_jsonb(t) from public.%I t where id=$1 and branch_id=$2 for update',entity) into before_row using target,b;
     if before_row is null or before_row is distinct from data->'previous' then raise exception 'Record changed. Refresh and review'; end if;
   end if;
   case entity
   when 'menu_categories' then
     if target is null then insert into menu_categories(branch_id,name) values(b,trim(data->>'name')) returning id into r;
     else update menu_categories set name=trim(data->>'name') where id=target; end if;
   when 'menu_items' then
     if not exists(select 1 from menu_categories where id=(data->>'category_id')::uuid and branch_id=b) then raise exception 'Choose a category'; end if;
     if target is null then insert into menu_items(branch_id,category_id,name,price,available,image_url) values(b,(data->>'category_id')::uuid,trim(data->>'name'),(data->>'price')::bigint,(data->>'available')::boolean,data->>'image_url') returning id into r;
     else update menu_items set category_id=(data->>'category_id')::uuid,name=trim(data->>'name'),price=(data->>'price')::bigint,available=(data->>'available')::boolean,image_url=data->>'image_url' where id=target; end if;
   when 'restaurant_tables' then
     if before_row->>'status' not in ('available','unavailable') then raise exception 'Table is in use'; end if;
     update restaurant_tables set number=(data->>'number')::int,seats=(data->>'seats')::int,status=case when (data->>'available')::boolean then 'available' else 'unavailable' end where id=target;
   when 'restaurant_settings' then
     update restaurant_settings set address=data->>'address',contact=data->>'contact',gstin=data->>'gstin',gst_bps=(data->>'gst_bps')::int,inclusive=(data->>'inclusive')::boolean,discount_bps=(data->>'discount_bps')::int,fixed_discount=(data->>'fixed_discount')::bigint where branch_id=b and id=target;
   when 'employees' then
     select * into strict rec from profiles where id=(before_row->>'profile_id')::uuid and branch_id=b for update;
     if rec.role='owner' or (a.role='manager' and (rec.role='manager' or data->>'role'='manager')) or data->>'role'='owner' then raise exception 'Protected role'; end if;
     if (data->>'active')::boolean and data->>'role'<>rec.role and exists(select 1 from orders where waiter_id=rec.id and status in ('pending','ongoing')) then raise exception 'Close active orders before changing assignment'; end if;
     update profiles set name=data->>'name',role=data->>'role',active=(data->>'active')::boolean where id=rec.id;
     update employees set designation=data->>'designation',joining_date=(data->>'joining_date')::date where id=target;
   end case;
 end if;
 return coalesce(r,target,b);
end $$;
create function private.assign_open_order(target uuid, replacement uuid, expected_version integer) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare a profiles:=private.me(); o orders; new_waiter profiles; msg text;
begin
 if a.id is null or a.role not in ('owner','manager') then raise exception 'Management access required'; end if;
 select * into strict o from orders where id=target and branch_id=a.branch_id for update;
 if o.status not in ('pending','ongoing') or o.version is distinct from expected_version then raise exception 'Order changed'; end if;
 if exists(select 1 from profiles where id=o.waiter_id and active) then raise exception 'Order already has an active waiter'; end if;
 select * into strict new_waiter from profiles where id=replacement and branch_id=a.branch_id and role='waiter' and active and not reset_required for share;
 update orders set waiter_id=new_waiter.id,waiter_name=new_waiter.name,version=version+1 where id=o.id;
 msg:=a.name||' reassigned order #'||o.number||' to '||new_waiter.name;
 insert into activity_logs(branch_id,actor_id,actor_role,actor_name,action,record_id,previous,current_value)
 values(a.branch_id,a.id,a.role,a.name,msg,o.id,jsonb_build_object('waiter_id',o.waiter_id,'name',o.waiter_name),jsonb_build_object('waiter_id',new_waiter.id,'name',new_waiter.name));
 if a.role='manager' then perform private.alert(a.branch_id,'owner',null,msg);end if;
 perform private.alert(a.branch_id,null,new_waiter.id,msg);
end $$;
create function public.assign_open_order(target uuid,replacement uuid,expected_version integer) returns void language sql set search_path='' as $$select private.assign_open_order(target,replacement,expected_version)$$;
revoke all on function public.assign_open_order(uuid,uuid,integer),private.assign_open_order(uuid,uuid,integer) from public,anon;
grant execute on function public.assign_open_order(uuid,uuid,integer),private.assign_open_order(uuid,uuid,integer) to authenticated;
