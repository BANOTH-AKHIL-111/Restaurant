create function private.open_restaurant(full_name text, restaurant_name text, contact_email text) returns uuid
language plpgsql security definer set search_path=public,pg_temp as $$
declare u auth.users; rid uuid; bid uuid;
begin
 select * into strict u from auth.users where id=auth.uid() for update;
 if u.phone_confirmed_at is null or u.phone is null or coalesce(u.raw_app_meta_data->>'staff','false')='true' or exists(select 1 from profiles where id=u.id) then raise exception 'Verified new owner required'; end if;
 if length(trim(full_name)) not between 1 and 120 or contact_email !~ '^[^ @]+@[^ @]+\.[^ @]+$' then raise exception 'Enter name and email'; end if;
 insert into restaurants(name) values(trim(restaurant_name)) returning id into rid;
 insert into branches(restaurant_id,name) values(rid,'Main branch') returning id into bid;
 insert into profiles(id,branch_id,name,phone,email,role) values(u.id,bid,trim(full_name),'+'||ltrim(u.phone,'+'),contact_email,'owner');
 insert into restaurant_settings(branch_id,contact) values(bid,'+'||ltrim(u.phone,'+'));
 insert into restaurant_tables(branch_id,number) select bid,n from generate_series(1,30) n;
 insert into menu_categories(branch_id,name) select bid,name from unnest(array['Starters','Chicken Items','Mutton Items','Vegetarian Items','Biryani','Rice','Breads','Beverages','Desserts']) name;
 insert into menu_items(branch_id,category_id,name,price) select bid,c.id,v.name,v.price from
 (values ('Chicken Curry',30000,'Chicken Items'),
 ('Chicken Biryani',25000,'Biryani'),
 ('Mutton Biryani',35000,'Biryani'),
 ('Chicken 65',22000,'Starters'),
 ('Chicken Fry',25000,'Chicken Items'),
 ('Butter Chicken',32000,'Chicken Items'),
 ('Mutton Curry',40000,'Mutton Items'),
 ('Paneer Butter Masala',20000,'Vegetarian Items'),
 ('Veg Biryani',18000,'Biryani'),
 ('Veg Fried Rice',15000,'Rice'),
 ('Egg Fried Rice',18000,'Rice'),
 ('Plain Rice',10000,'Rice'),
 ('Butter Naan',5000,'Breads'),
 ('Plain Naan',4000,'Breads'),
 ('Chapati',2000,'Breads'),
 ('Dal Fry',12000,'Vegetarian Items'),
 ('Water Bottle',2000,'Beverages'),
 ('Soft Drink',4000,'Beverages'),
 ('Tea',2000,'Beverages'),
 ('Ice Cream',8000,'Desserts')) v(name,price,category) join menu_categories c on c.name=v.category and c.branch_id=bid;
 return rid;
end $$;
create function public.open_restaurant(full_name text, restaurant_name text, contact_email text) returns uuid language sql set search_path='' as $$select private.open_restaurant(full_name,restaurant_name,contact_email)$$;

create function private.audit_management() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare a profiles; b uuid; msg text; previous jsonb; curr jsonb:=to_jsonb(new);
begin
 if tg_table_name='menu_items' and (tg_op='INSERT' or to_jsonb(old)->>'price' is distinct from curr->>'price') then
   insert into menu_price_history(branch_id,item_id,price) values(new.branch_id,new.id,new.price);
 end if;
 select * into a from profiles where id=auth.uid();
 if a.id is null or a.role not in ('owner','manager') then return new; end if;
 b:=a.branch_id;
 if tg_op='UPDATE' then previous:=to_jsonb(old); end if;
 msg:=a.name||' '||case when tg_op='INSERT' then 'added ' else 'updated ' end||replace(tg_table_name,'_',' ')||coalesce(' · '||(curr->>'name'),'');
 if tg_table_name='menu_items' and tg_op='UPDATE' and curr->>'price' is distinct from previous->>'price' then
 msg:=a.name||' changed '||(curr->>'name')||' price from ₹'||((previous->>'price')::numeric/100)||' to ₹'||((curr->>'price')::numeric/100); end if;
 insert into activity_logs(branch_id,actor_id,actor_name,actor_role,action,record_id,previous,current_value) values(b,a.id,a.name,a.role,msg,new.id,previous,curr);
 if a.role='manager' then perform private.alert(b,'owner',null,msg); end if;
 return new;
end $$;
create trigger audit_menu_items after insert or update on menu_items for each row execute function private.audit_management();
create trigger audit_menu_categories after insert or update on menu_categories for each row execute function private.audit_management();
create trigger audit_profiles after insert or update on profiles for each row execute function private.audit_management();
create trigger audit_employees after insert or update on employees for each row execute function private.audit_management();
create trigger audit_restaurant_settings after insert or update on restaurant_settings for each row execute function private.audit_management();
create trigger audit_restaurants after insert or update on restaurants for each row execute function private.audit_management();
create trigger audit_tables after insert or update of number,seats on restaurant_tables for each row execute function private.audit_management();
create trigger audit_table_availability after update of status on restaurant_tables for each row when (old.status='unavailable' or new.status='unavailable') execute function private.audit_management();

create function private.manage(entity text, data jsonb) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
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
     if (not (data->>'active')::boolean or data->>'role'<>rec.role) and exists(select 1 from orders where waiter_id=rec.id and status in ('pending','ongoing')) then raise exception 'Close active orders before changing assignment'; end if;
     update profiles set name=data->>'name',role=data->>'role',active=(data->>'active')::boolean where id=rec.id;
     update employees set designation=data->>'designation',joining_date=(data->>'joining_date')::date where id=target;
   end case;
 end if;
 return coalesce(r,target,b);
end $$;
create function public.manage(entity text,data jsonb) returns uuid language sql set search_path='' as $$select private.manage(entity,data)$$;

create function private.register_employee(uid uuid, full_name text, job text, designation text, joined date, enabled boolean) returns text language plpgsql security definer set search_path=public,pg_temp as $$
declare a profiles:=private.me(); u auth.users; code text; seq text;
begin
 if a.id is null or a.role not in ('owner','manager') or job='owner' or (job='manager' and a.role<>'owner') then raise exception 'Unauthorized role'; end if;
 select * into strict u from auth.users where id=uid and raw_app_meta_data->>'staff'='true' and raw_app_meta_data->>'inviter'=a.id::text for update;
 seq:=nextval('private.employee_number')::text;
 code:=case job when 'manager' then 'MGR' when 'waiter' then 'WTR' when 'chef' then 'CHF' when 'cashier' then 'CSH' when 'cleaner' then 'CLN' else 'EMP' end||lpad(seq,greatest(3,length(seq)),'0');
 insert into profiles(id,branch_id,name,role,phone,active,reset_required) values(uid,a.branch_id,full_name,job,'+'||ltrim(u.phone,'+'),enabled,true);
 insert into employees(branch_id,profile_id,login_id,designation,joining_date) values(a.branch_id,uid,code,designation,joined);
 return code;
end $$;
create function public.register_employee(uid uuid,full_name text,job text,designation text,joined date,enabled boolean) returns text language sql set search_path='' as $$select private.register_employee(uid,full_name,job,designation,joined,enabled)$$;

revoke all on function private.audit_management() from public;
revoke all on function public.open_restaurant(text,text,text), private.open_restaurant(text,text,text) from public,anon;
grant execute on function public.open_restaurant(text,text,text), private.open_restaurant(text,text,text) to authenticated;
revoke all on function public.manage(text,jsonb), private.manage(text,jsonb) from public,anon;
grant execute on function public.manage(text,jsonb), private.manage(text,jsonb) to authenticated;
revoke all on function public.register_employee(uuid,text,text,text,date,boolean), private.register_employee(uuid,text,text,text,date,boolean) from public,anon;
grant execute on function public.register_employee(uuid,text,text,text,date,boolean), private.register_employee(uuid,text,text,text,date,boolean) to authenticated;

