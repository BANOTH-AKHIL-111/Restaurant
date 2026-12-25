create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;
set search_path = public, pg_catalog;

create table public.restaurants (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 120)
);

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references restaurants,
  name text not null
);

create table public.roles (
  id uuid primary key default gen_random_uuid(),
  code text not null unique
);

create table public.profiles (
  id uuid primary key references auth.users(id),
  branch_id uuid not null references branches,
  name text not null,
  role text not null references roles(code),
  phone text not null unique,
  email text,
  active boolean not null default true,
  reset_required boolean not null default false
);
create index profiles_branch on public.profiles(branch_id);

create table public.employees (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  profile_id uuid not null unique references profiles,
  login_id text not null unique,
  designation text not null,
  joining_date date not null
);
create index employees_branch on public.employees(branch_id);

create table public.attendance (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  profile_id uuid not null references profiles,
  checked_in timestamptz not null default now(),
  checked_out timestamptz
);
create index attendance_branch on public.attendance(branch_id);

create table public.restaurant_settings (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null unique references branches,
  address text not null default '',
  contact text not null default '',
  gstin text not null default '',
  gst_bps integer not null default 0 check(gst_bps between 0 and 10000),
  inclusive boolean not null default false,
  discount_bps integer not null default 0 check(discount_bps between 0 and 10000),
  fixed_discount bigint not null default 0 check(fixed_discount >= 0),
  check(discount_bps=0 or fixed_discount=0)
);
create index restaurant_settings_branch on public.restaurant_settings(branch_id);

create table public.restaurant_tables (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  number integer not null check(number>0),
  seats integer not null default 4 check(seats>0),
  status text not null default 'available' check(status in ('available','pending','ready','ongoing','cleaning','unavailable')),
  unique(branch_id,number)
);
create index restaurant_tables_branch on public.restaurant_tables(branch_id);

create table public.menu_categories (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  name text not null,
  unique(branch_id,name)
);
create index menu_categories_branch on public.menu_categories(branch_id);

create table public.menu_items (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  category_id uuid not null references menu_categories,
  name text not null,
  price bigint not null check(price between 1 and 100000000),
  available boolean not null default true,
  image_url text,
  unique(branch_id,name)
);
create index menu_items_branch on public.menu_items(branch_id);

create table public.menu_price_history (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  item_id uuid not null references menu_items,
  price bigint not null,
  created_at timestamptz not null default now()
);
create index menu_price_history_branch on public.menu_price_history(branch_id);

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  number bigint generated always as identity unique,
  table_id uuid references restaurant_tables,
  table_number integer,
  waiter_id uuid not null references profiles,
  waiter_name text not null,
  kind text not null check(kind in ('dine-in','takeaway')),
  status text not null default 'pending' check(status in ('pending','ongoing','completed','cancelled')),
  subtotal bigint not null default 0,
  discount bigint not null default 0,
  gst bigint not null default 0,
  total bigint not null default 0,
  terms jsonb not null,
  version integer not null default 0,
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  reason text
);
create index orders_branch on public.orders(branch_id);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null references orders,
  item_id uuid not null references menu_items,
  name text not null,
  category text not null,
  price bigint not null,
  quantity integer not null check(quantity between 1 and 999),
  instructions text not null default ''
);
create index order_items_branch on public.order_items(branch_id);

create table public.kitchen_tickets (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null references orders,
  status text not null default 'pending' check(status in ('pending','preparing','ready','cancelled')),
  served boolean not null default false,
  created_at timestamptz not null default now()
);
create index kitchen_tickets_branch on public.kitchen_tickets(branch_id);

create table public.kitchen_ticket_items (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  ticket_id uuid not null references kitchen_tickets,
  line_id uuid not null unique references order_items
);
create index kitchen_ticket_items_branch on public.kitchen_ticket_items(branch_id);

create table public.order_status_history (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null references orders,
  status text not null,
  actor_id uuid not null references profiles,
  created_at timestamptz not null default now()
);
create index order_status_history_branch on public.order_status_history(branch_id);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null unique references orders,
  received bigint not null check(received>=0),
  change bigint not null check(change>=0),
  created_at timestamptz not null default now()
);
create index payments_branch on public.payments(branch_id);

create table public.payment_splits (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  payment_id uuid not null references payments,
  method text not null check(method in ('cash','online')),
  amount bigint not null check(amount>=0),
  unique(payment_id,method)
);
create index payment_splits_branch on public.payment_splits(branch_id);

create table public.bills (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null unique references orders,
  number bigint generated always as identity unique,
  snapshot jsonb not null,
  created_at timestamptz not null default now()
);
create index bills_branch on public.bills(branch_id);

create table public.table_cleaning_tasks (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  order_id uuid not null unique references orders,
  table_id uuid not null references restaurant_tables,
  status text not null default 'waiting' check(status in ('waiting','cleaning','done')),
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create index table_cleaning_tasks_branch on public.table_cleaning_tasks(branch_id);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  recipient_id uuid not null references profiles,
  message text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_branch on public.notifications(branch_id);

create table public.activity_logs (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  actor_id uuid not null references profiles,
  actor_name text not null,
  actor_role text not null,
  action text not null,
  record_id uuid,
  previous jsonb,
  current_value jsonb,
  created_at timestamptz not null default now()
);
create index activity_logs_branch on public.activity_logs(branch_id);

create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  profile_id uuid not null references profiles,
  token text not null unique
);
create index device_tokens_branch on public.device_tokens(branch_id);

create table public.synchronization_operations (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references branches,
  actor_id uuid not null references profiles,
  action text not null,
  payload jsonb not null,
  result jsonb not null,
  created_at timestamptz not null default now()
);
create index synchronization_operations_branch on public.synchronization_operations(branch_id);

insert into roles(code) values ('owner'),('manager'),('waiter'),('chef'),('cashier'),('cleaner'),('other');
create sequence private.employee_number;
create unique index attendance_open on attendance(profile_id) where checked_out is null;
create unique index one_active_table on orders(table_id) where status in ('pending','ongoing');
create index line_order on order_items(order_id);
create index ticket_order on kitchen_tickets(order_id);
create index fifo on kitchen_tickets(branch_id,created_at);
create index recipients on notifications(recipient_id,created_at);
create function private.me() returns public.profiles language sql stable security definer set search_path='' as $$
 select p from public.profiles p where p.id=auth.uid() and p.active and not p.reset_required
$$;
revoke all on function private.me() from public;
grant execute on function private.me() to authenticated;
alter table public.restaurants enable row level security;
revoke all on public.restaurants from anon, authenticated, public;
grant select on public.restaurants to authenticated;
create policy member_read on public.restaurants for select to authenticated using (id=(select b.restaurant_id from public.branches b where b.id=(select (private.me()).branch_id)));
alter table public.branches enable row level security;
revoke all on public.branches from anon, authenticated, public;
grant select on public.branches to authenticated;
create policy member_read on public.branches for select to authenticated using (id=(select (private.me()).branch_id));
alter table public.roles enable row level security;
revoke all on public.roles from anon, authenticated, public;
grant select on public.roles to authenticated;
create policy member_read on public.roles for select to authenticated using (true);
alter table public.profiles enable row level security;
revoke all on public.profiles from anon, authenticated, public;
grant select on public.profiles to authenticated;
create policy member_read on public.profiles for select to authenticated using (id=(select auth.uid()) or (branch_id=(select (private.me()).branch_id) and (select (private.me()).role) in ('owner','manager')));
alter table public.employees enable row level security;
revoke all on public.employees from anon, authenticated, public;
grant select on public.employees to authenticated;
create policy member_read on public.employees for select to authenticated using (branch_id=(select (private.me()).branch_id) and ((select (private.me()).role) in ('owner','manager') or profile_id=(select auth.uid())));
alter table public.attendance enable row level security;
revoke all on public.attendance from anon, authenticated, public;
grant select on public.attendance to authenticated;
create policy member_read on public.attendance for select to authenticated using (branch_id=(select (private.me()).branch_id) and ((select (private.me()).role) in ('owner','manager') or profile_id=(select auth.uid())));
alter table public.restaurant_settings enable row level security;
revoke all on public.restaurant_settings from anon, authenticated, public;
grant select on public.restaurant_settings to authenticated;
create policy member_read on public.restaurant_settings for select to authenticated using (branch_id=(select (private.me()).branch_id));
alter table public.restaurant_tables enable row level security;
revoke all on public.restaurant_tables from anon, authenticated, public;
grant select on public.restaurant_tables to authenticated;
create policy member_read on public.restaurant_tables for select to authenticated using (branch_id=(select (private.me()).branch_id));
alter table public.menu_categories enable row level security;
revoke all on public.menu_categories from anon, authenticated, public;
grant select on public.menu_categories to authenticated;
create policy member_read on public.menu_categories for select to authenticated using (branch_id=(select (private.me()).branch_id));
alter table public.menu_items enable row level security;
revoke all on public.menu_items from anon, authenticated, public;
grant select on public.menu_items to authenticated;
create policy member_read on public.menu_items for select to authenticated using (branch_id=(select (private.me()).branch_id));
alter table public.menu_price_history enable row level security;
revoke all on public.menu_price_history from anon, authenticated, public;
grant select on public.menu_price_history to authenticated;
create policy member_read on public.menu_price_history for select to authenticated using (branch_id=(select (private.me()).branch_id) and (select (private.me()).role) in ('owner','manager'));
alter table public.orders enable row level security;
revoke all on public.orders from anon, authenticated, public;
grant select on public.orders to authenticated;
create policy member_read on public.orders for select to authenticated using (branch_id=(select (private.me()).branch_id) and ((select (private.me()).role) in ('owner','manager') or waiter_id=(select auth.uid()) or (select (private.me()).role)='chef' or ((select (private.me()).role)='cashier' and status='completed')));
alter table public.order_items enable row level security;
revoke all on public.order_items from anon, authenticated, public;
grant select on public.order_items to authenticated;
create policy member_read on public.order_items for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.orders o where o.id=order_id));
alter table public.kitchen_tickets enable row level security;
revoke all on public.kitchen_tickets from anon, authenticated, public;
grant select on public.kitchen_tickets to authenticated;
create policy member_read on public.kitchen_tickets for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.orders o where o.id=order_id));
alter table public.kitchen_ticket_items enable row level security;
revoke all on public.kitchen_ticket_items from anon, authenticated, public;
grant select on public.kitchen_ticket_items to authenticated;
create policy member_read on public.kitchen_ticket_items for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.kitchen_tickets k where k.id=ticket_id));
alter table public.order_status_history enable row level security;
revoke all on public.order_status_history from anon, authenticated, public;
grant select on public.order_status_history to authenticated;
create policy member_read on public.order_status_history for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.orders o where o.id=order_id));
alter table public.payments enable row level security;
revoke all on public.payments from anon, authenticated, public;
grant select on public.payments to authenticated;
create policy member_read on public.payments for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.orders o where o.id=order_id));
alter table public.payment_splits enable row level security;
revoke all on public.payment_splits from anon, authenticated, public;
grant select on public.payment_splits to authenticated;
create policy member_read on public.payment_splits for select to authenticated using (branch_id=(select (private.me()).branch_id) and exists(select 1 from public.payments p where p.id=payment_id));
alter table public.bills enable row level security;
revoke all on public.bills from anon, authenticated, public;
grant select on public.bills to authenticated;
create policy member_read on public.bills for select to authenticated using (branch_id=(select (private.me()).branch_id) and ((select (private.me()).role) in ('owner','manager') or (select (private.me()).role)='cashier'));
alter table public.table_cleaning_tasks enable row level security;
revoke all on public.table_cleaning_tasks from anon, authenticated, public;
grant select on public.table_cleaning_tasks to authenticated;
create policy member_read on public.table_cleaning_tasks for select to authenticated using (branch_id=(select (private.me()).branch_id) and ((select (private.me()).role) in ('owner','manager') or (select (private.me()).role)='cleaner'));
alter table public.notifications enable row level security;
revoke all on public.notifications from anon, authenticated, public;
grant select on public.notifications to authenticated;
create policy member_read on public.notifications for select to authenticated using (branch_id=(select (private.me()).branch_id) and recipient_id=(select auth.uid()));
alter table public.activity_logs enable row level security;
revoke all on public.activity_logs from anon, authenticated, public;
grant select on public.activity_logs to authenticated;
create policy member_read on public.activity_logs for select to authenticated using (branch_id=(select (private.me()).branch_id) and (select (private.me()).role)='owner');
alter table public.device_tokens enable row level security;
revoke all on public.device_tokens from anon, authenticated, public;
grant select on public.device_tokens to authenticated;
create policy member_read on public.device_tokens for select to authenticated using (false);
alter table public.synchronization_operations enable row level security;
revoke all on public.synchronization_operations from anon, authenticated, public;
grant select on public.synchronization_operations to authenticated;
create policy member_read on public.synchronization_operations for select to authenticated using (branch_id=(select (private.me()).branch_id) and actor_id=(select auth.uid()));
alter publication supabase_realtime add table public.orders,public.kitchen_tickets,public.restaurant_tables,public.menu_items,public.notifications,public.table_cleaning_tasks,public.attendance,public.profiles,public.payments,public.bills,public.restaurant_settings;

