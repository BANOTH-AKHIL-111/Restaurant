alter table public.restaurant_tables add column retired boolean not null default false;
create function private.retire_table(table_id uuid,expected_number int) returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare a profiles:=private.me(); t restaurant_tables;
begin
 if a.id is null or a.role not in ('owner','manager') then raise exception 'Management access required'; end if;
 select * into strict t from restaurant_tables where id=table_id and branch_id=a.branch_id for update;
 if t.number<>expected_number or t.status not in ('available','unavailable') or t.retired then raise exception 'Table changed or is in use'; end if;
 update restaurant_tables set status='unavailable',retired=true where id=t.id;
end $$;
create function public.retire_table(table_id uuid,expected_number int) returns void language sql set search_path='' as $$select private.retire_table(table_id,expected_number)$$;
revoke all on function public.retire_table(uuid,int),private.retire_table(uuid,int) from public,anon;
grant execute on function public.retire_table(uuid,int),private.retire_table(uuid,int) to authenticated;
alter table public.restaurant_tables drop constraint restaurant_tables_branch_id_number_key;
create unique index current_table_numbers on public.restaurant_tables(branch_id,number) where not retired;
alter table public.restaurant_tables add constraint retired_tables_closed check(not retired or status='unavailable');
drop policy member_read on public.restaurant_tables;
create policy member_read on public.restaurant_tables for select to authenticated using (branch_id=(select (private.me()).branch_id) and not retired);
drop policy member_read on public.payments;
create policy member_read on public.payments for select to authenticated using(branch_id=(select (private.me()).branch_id) and (select (private.me()).role) in ('waiter','cashier','owner','manager') and exists(select 1 from public.orders o where o.id=order_id));

