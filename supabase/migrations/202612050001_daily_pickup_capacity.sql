-- Shared per-day capacity. The slot column keeps the schema ready for a future
-- slot-based policy; the current store uses only the shared "all" slot.
create table if not exists public.bakery_products (
  id text primary key,
  name text not null,
  unit_price integer not null check (unit_price >= 0),
  active boolean not null default true
);
insert into public.bakery_products (id, name, unit_price) values
  ('salt-bread', '鹽可頌', 55),
  ('toast', '天然酵母吐司', 120),
  ('cinnamon-rolls', '肉桂捲', 65)
on conflict (id) do update set name = excluded.name, unit_price = excluded.unit_price;

create table if not exists public.daily_pickup_capacity (
  pickup_date date not null,
  slot text not null default 'all',
  max_items integer not null default 25 check (max_items >= 0),
  is_open boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (pickup_date, slot)
);

create table if not exists public.bakery_orders (
  id uuid primary key default gen_random_uuid(),
  pickup_date date not null,
  slot text not null default 'all',
  customer_name text not null,
  customer_phone text not null,
  fulfillment text not null check (fulfillment in ('pickup', 'delivery')),
  note text not null default '',
  status text not null default 'pending_confirmation'
    check (status in ('pending_confirmation', 'confirmed', 'preparing', 'ready_for_pickup', 'completed', 'cancelled')),
  total integer not null default 0 check (total >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists bakery_orders_pickup_date_status_idx
  on public.bakery_orders (pickup_date, status);

create table if not exists public.bakery_order_items (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.bakery_orders(id),
  product_id text not null references public.bakery_products(id),
  product_name text not null,
  unit_price integer not null check (unit_price >= 0),
  quantity integer not null check (quantity > 0)
);
create index if not exists bakery_order_items_order_idx on public.bakery_order_items (order_id);

create or replace function public.is_bakery_admin()
returns boolean language sql stable as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'bakery_admin'
$$;

create or replace function public.bakery_today()
returns date language sql stable as $$
  select timezone('Asia/Taipei', now())::date
$$;

alter table public.bakery_products enable row level security;
alter table public.daily_pickup_capacity enable row level security;
alter table public.bakery_orders enable row level security;
alter table public.bakery_order_items enable row level security;
drop policy if exists "admins read products" on public.bakery_products;
create policy "admins read products" on public.bakery_products for select to authenticated using (public.is_bakery_admin());
drop policy if exists "admins manage capacities" on public.daily_pickup_capacity;
create policy "admins manage capacities" on public.daily_pickup_capacity for all to authenticated using (public.is_bakery_admin()) with check (public.is_bakery_admin());
drop policy if exists "admins read orders" on public.bakery_orders;
create policy "admins read orders" on public.bakery_orders for select to authenticated using (public.is_bakery_admin());
drop policy if exists "admins update orders" on public.bakery_orders;
drop policy if exists "admins read order items" on public.bakery_order_items;
create policy "admins read order items" on public.bakery_order_items for select to authenticated using (public.is_bakery_admin());
revoke all on public.bakery_products, public.daily_pickup_capacity, public.bakery_orders, public.bakery_order_items from anon, authenticated;
grant select on public.bakery_products, public.bakery_orders, public.bakery_order_items to authenticated;
grant select, insert, update, delete on public.daily_pickup_capacity to authenticated;

-- A row lock serializes all orders for the same date/slot before the database
-- calculates the reservation count and writes an order.
create or replace function public.get_pickup_capacity(p_date date, p_slot text default 'all')
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_max integer; v_open boolean; v_reserved integer;
begin
  if p_date is null or p_slot <> 'all' then raise exception 'INVALID_PICKUP_DATE'; end if;
  insert into public.daily_pickup_capacity(pickup_date, slot)
    values (p_date, p_slot) on conflict (pickup_date, slot) do nothing;
  select max_items, is_open into v_max, v_open from public.daily_pickup_capacity
    where pickup_date = p_date and slot = p_slot;
  select coalesce(sum(i.quantity), 0)::integer into v_reserved
    from public.bakery_orders o join public.bakery_order_items i on i.order_id = o.id
    where o.pickup_date = p_date and o.slot = p_slot
      and o.status in ('pending_confirmation', 'confirmed', 'preparing', 'ready_for_pickup');
  return jsonb_build_object('pickup_date', p_date, 'slot', p_slot, 'max_items', v_max,
    'reserved_items', v_reserved, 'remaining_items', greatest(v_max - v_reserved, 0),
    'is_full', v_reserved >= v_max, 'is_open', v_open,
    'accepting_orders', v_open and v_reserved < v_max and p_date >= public.bakery_today());
end $$;

create or replace function public.get_pickup_days(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare result jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 90 then raise exception 'INVALID_DATE_RANGE'; end if;
  with dates as (select generate_series(p_from, p_to, interval '1 day')::date as d), totals as (
    select o.pickup_date, sum(i.quantity)::integer reserved
    from public.bakery_orders o join public.bakery_order_items i on i.order_id=o.id
    where o.pickup_date between p_from and p_to
      and o.status in ('pending_confirmation','confirmed','preparing','ready_for_pickup') group by o.pickup_date
  ) select coalesce(jsonb_agg(jsonb_build_object('pickup_date',d.d,'max_items',coalesce(c.max_items,25),
      'reserved_items',coalesce(t.reserved,0),'remaining_items',greatest(coalesce(c.max_items,25)-coalesce(t.reserved,0),0),
      'is_full',coalesce(t.reserved,0)>=coalesce(c.max_items,25),'is_open',coalesce(c.is_open,true),
      'accepting_orders',coalesce(c.is_open,true) and coalesce(t.reserved,0)<coalesce(c.max_items,25) and d.d>=public.bakery_today())
      order by d.d),'[]'::jsonb)
    into result from dates d left join public.daily_pickup_capacity c on c.pickup_date=d.d and c.slot='all'
      left join totals t on t.pickup_date=d.d;
  return result;
end $$;

create or replace function public.create_bakery_order(
  p_pickup_date date, p_customer_name text, p_customer_phone text,
  p_fulfillment text, p_note text, p_items jsonb, p_slot text default 'all'
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_max integer; v_open boolean; v_reserved integer; v_requested integer;
  v_order_id uuid; v_total integer;
begin
  if p_pickup_date is null or p_pickup_date < public.bakery_today() then raise exception 'PICKUP_DATE_IN_PAST'; end if;
  if p_slot <> 'all' then raise exception 'INVALID_PICKUP_SLOT'; end if;
  if length(trim(coalesce(p_customer_name, ''))) not between 1 and 80
    or length(trim(coalesce(p_customer_phone, ''))) not between 1 and 30
    or p_fulfillment not in ('pickup', 'delivery')
    or length(coalesce(p_note, '')) > 300 then raise exception 'INVALID_ORDER_DETAILS'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'EMPTY_ORDER'; end if;
  if exists (select 1 from jsonb_to_recordset(p_items) as x(product_id text, quantity integer)
    where product_id is null or quantity is null or quantity <= 0 or quantity > 1000) then raise exception 'INVALID_ORDER_ITEMS'; end if;
  if (select count(*) from jsonb_to_recordset(p_items) as x(product_id text, quantity integer))
    <> (select count(distinct product_id) from jsonb_to_recordset(p_items) as x(product_id text, quantity integer)) then raise exception 'DUPLICATE_ORDER_ITEMS'; end if;
  if exists (select 1 from jsonb_to_recordset(p_items) as x(product_id text, quantity integer)
    left join public.bakery_products p on p.id = x.product_id and p.active where p.id is null) then raise exception 'INVALID_PRODUCT'; end if;

  insert into public.daily_pickup_capacity(pickup_date, slot) values (p_pickup_date, p_slot)
    on conflict (pickup_date, slot) do nothing;
  select max_items, is_open into v_max, v_open from public.daily_pickup_capacity
    where pickup_date = p_pickup_date and slot = p_slot for update;
  select coalesce(sum(i.quantity), 0)::integer into v_reserved
    from public.bakery_orders o join public.bakery_order_items i on i.order_id = o.id
    where o.pickup_date = p_pickup_date and o.slot = p_slot
      and o.status in ('pending_confirmation', 'confirmed', 'preparing', 'ready_for_pickup');
  select sum(quantity)::integer into v_requested from jsonb_to_recordset(p_items) as x(product_id text, quantity integer);
  if not v_open then raise exception 'PICKUP_DATE_CLOSED'; end if;
  if v_requested > greatest(v_max - v_reserved, 0) then raise exception 'CAPACITY_EXCEEDED'; end if;

  select sum(p.unit_price * x.quantity)::integer into v_total
    from jsonb_to_recordset(p_items) as x(product_id text, quantity integer)
    join public.bakery_products p on p.id = x.product_id and p.active;
  insert into public.bakery_orders(pickup_date, slot, customer_name, customer_phone, fulfillment, note, total)
    values (p_pickup_date, p_slot, trim(p_customer_name), trim(p_customer_phone), p_fulfillment, coalesce(p_note, ''), v_total)
    returning id into v_order_id;
  insert into public.bakery_order_items(order_id, product_id, product_name, unit_price, quantity)
    select v_order_id, p.id, p.name, p.unit_price, x.quantity
    from jsonb_to_recordset(p_items) as x(product_id text, quantity integer)
    join public.bakery_products p on p.id = x.product_id and p.active;
  return jsonb_build_object('id', v_order_id, 'total', v_total, 'item_count', v_requested,
    'status', 'pending_confirmation', 'pickup_date', p_pickup_date);
end $$;

create or replace function public.admin_set_pickup_capacity(p_date date, p_max_items integer)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_bakery_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_date is null or p_max_items < 0 then raise exception 'INVALID_CAPACITY'; end if;
  insert into public.daily_pickup_capacity(pickup_date, slot, max_items)
    values (p_date, 'all', p_max_items)
    on conflict (pickup_date, slot) do update set max_items = excluded.max_items, updated_at = now();
  return public.get_pickup_capacity(p_date, 'all');
end $$;

create or replace function public.admin_set_pickup_open(p_date date, p_open boolean)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_bakery_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_date is null then raise exception 'INVALID_PICKUP_DATE'; end if;
  insert into public.daily_pickup_capacity(pickup_date, slot, is_open)
    values (p_date, 'all', p_open)
    on conflict (pickup_date, slot) do update set is_open = excluded.is_open, updated_at = now();
  return public.get_pickup_capacity(p_date, 'all');
end $$;

create or replace function public.admin_list_pickup_days(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare result jsonb;
begin
  if not public.is_bakery_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then raise exception 'INVALID_DATE_RANGE'; end if;
  with dates as (select generate_series(p_from, p_to, interval '1 day')::date as d), totals as (
    select o.pickup_date, sum(i.quantity)::integer reserved
    from public.bakery_orders o join public.bakery_order_items i on i.order_id = o.id
    where o.pickup_date between p_from and p_to
      and o.status in ('pending_confirmation', 'confirmed', 'preparing', 'ready_for_pickup')
    group by o.pickup_date
  ) select coalesce(jsonb_agg(jsonb_build_object('pickup_date', d.d, 'max_items', coalesce(c.max_items,25),
      'reserved_items', coalesce(t.reserved,0), 'remaining_items', greatest(coalesce(c.max_items,25)-coalesce(t.reserved,0),0),
      'is_full', coalesce(t.reserved,0) >= coalesce(c.max_items,25), 'is_open', coalesce(c.is_open,true),
      'accepting_orders', coalesce(c.is_open,true) and coalesce(t.reserved,0) < coalesce(c.max_items,25) and d.d >= public.bakery_today())
      order by d.d), '[]'::jsonb) into result
    from dates d left join public.daily_pickup_capacity c on c.pickup_date=d.d and c.slot='all'
      left join totals t on t.pickup_date=d.d;
  return result;
end $$;

create or replace function public.admin_orders_for_date(p_date date)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare result jsonb;
begin
  if not public.is_bakery_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'customer_name',o.customer_name,'customer_phone',o.customer_phone,
    'pickup_date',o.pickup_date,'fulfillment',o.fulfillment,'note',o.note,'status',o.status,'total',o.total,
    'created_at',o.created_at,'items',(select jsonb_agg(jsonb_build_object('name',i.product_name,'quantity',i.quantity,'unit_price',i.unit_price)) from public.bakery_order_items i where i.order_id=o.id)) order by o.created_at), '[]'::jsonb)
    into result from public.bakery_orders o where o.pickup_date=p_date;
  return result;
end $$;

create or replace function public.admin_change_order_status(p_order_id uuid, p_status text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_order public.bakery_orders;
begin
  if not public.is_bakery_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if p_status not in ('confirmed','preparing','ready_for_pickup','completed','cancelled') then raise exception 'INVALID_ORDER_STATUS'; end if;
  select * into v_order from public.bakery_orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status='cancelled' then
    if p_status='cancelled' then return jsonb_build_object('id',v_order.id,'status','cancelled','changed',false); end if;
    raise exception 'CANCELLED_ORDER_FINAL';
  end if;
  if v_order.status='completed' then raise exception 'COMPLETED_ORDER_FINAL'; end if;
  update public.bakery_orders set status=p_status, updated_at=now() where id=p_order_id returning * into v_order;
  return jsonb_build_object('id',v_order.id,'status',v_order.status,'changed',true,
    'capacity',public.get_pickup_capacity(v_order.pickup_date,v_order.slot));
end $$;

revoke all on function public.get_pickup_capacity(date,text), public.create_bakery_order(date,text,text,text,text,jsonb,text),
  public.get_pickup_days(date,date),
  public.admin_set_pickup_capacity(date,integer), public.admin_set_pickup_open(date,boolean),
  public.admin_list_pickup_days(date,date), public.admin_orders_for_date(date), public.admin_change_order_status(uuid,text)
  from public, anon, authenticated;
grant execute on function public.get_pickup_capacity(date,text), public.create_bakery_order(date,text,text,text,text,jsonb,text),
  public.get_pickup_days(date,date) to anon, authenticated;
grant execute on function public.admin_set_pickup_capacity(date,integer), public.admin_set_pickup_open(date,boolean),
  public.admin_list_pickup_days(date,date), public.admin_orders_for_date(date), public.admin_change_order_status(uuid,text) to authenticated;

