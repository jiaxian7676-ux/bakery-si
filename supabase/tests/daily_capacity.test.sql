begin;
select plan(22);

select is((public.get_pickup_capacity(current_date + 40, 'all')->>'max_items')::integer, 25,
  'new dates use the default capacity of 25');

select lives_ok($$select public.create_bakery_order(current_date + 40, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"salt-bread","quantity":8},{"product_id":"toast","quantity":5},{"product_id":"cinnamon-rolls","quantity":4}]'::jsonb)$$,
  'orders with different products share one date capacity');
select is((public.get_pickup_capacity(current_date + 40, 'all')->>'reserved_items')::integer, 17,
  'order reservation sums all product quantities');
select is((public.get_pickup_capacity(current_date + 40, 'all')->>'remaining_items')::integer, 8,
  'remaining count is maximum minus reserved items');

select throws_ok($$select public.create_bakery_order(current_date + 40, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"salt-bread","quantity":9}]'::jsonb)$$,
  'P0001', 'CAPACITY_EXCEEDED', 'cannot order 9 when only 8 remain');

create temporary table test_order_ids (id uuid, sequence_no bigint generated always as identity);
insert into test_order_ids(id)
select (public.create_bakery_order(current_date + 40, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"salt-bread","quantity":8}]'::jsonb)->>'id')::uuid;
select is((public.get_pickup_capacity(current_date + 40, 'all')->>'reserved_items')::integer, 25,
  'can order exactly the remaining 8 items');
select throws_ok($$select public.create_bakery_order(current_date + 40, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"toast","quantity":1}]'::jsonb)$$,
  'P0001', 'CAPACITY_EXCEEDED', 'full date rejects additional orders');

set local request.jwt.claims = '{"app_metadata":{"role":"bakery_admin"}}';
select lives_ok($$select public.admin_change_order_status((select id from test_order_ids limit 1), 'cancelled')$$,
  'admin can cancel an order');
select is((public.get_pickup_capacity(current_date + 40, 'all')->>'remaining_items')::integer, 8,
  'cancelling restores its 8 item capacity');
select lives_ok($$select public.admin_change_order_status((select id from test_order_ids limit 1), 'cancelled')$$,
  'repeated cancellation is idempotent');
select is((public.get_pickup_capacity(current_date + 40, 'all')->>'remaining_items')::integer, 8,
  'repeated cancellation does not restore capacity twice');

select lives_ok($$select public.create_bakery_order(current_date + 41, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"salt-bread","quantity":5}]'::jsonb)$$, 'create order before reducing a daily limit');
select is((public.admin_set_pickup_capacity(current_date + 41, 2)->>'remaining_items')::integer, 0,
  'lowering a limit below reservations keeps the order and blocks new orders');
select is((public.get_pickup_capacity(current_date + 41, 'all')->>'max_items')::integer, 2,
  'admin can set an individual date capacity');
select is((public.get_pickup_capacity(current_date + 41, 'all')->>'reserved_items')::integer, 5,
  'lowering a limit does not remove or cancel existing orders');
select is((public.admin_set_pickup_open(current_date + 42, false)->>'is_open')::boolean, false,
  'admin can pause a pickup date');
select throws_ok($$select public.create_bakery_order(current_date + 42, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"salt-bread","quantity":1}]'::jsonb)$$,
  'P0001', 'PICKUP_DATE_CLOSED', 'paused dates reject orders');
select is((public.admin_set_pickup_open(current_date + 42, true)->>'is_open')::boolean, true,
  'admin can reopen a pickup date');
select is((public.get_pickup_capacity(current_date + 42, 'all')->>'accepting_orders')::boolean, true,
  'reopened date accepts reservations again');

insert into test_order_ids(id)
select (public.create_bakery_order(current_date + 43, 'Test', '0912345678', 'pickup', '',
  '[{"product_id":"cinnamon-rolls","quantity":3}]'::jsonb)->>'id')::uuid;
select lives_ok($$select public.admin_change_order_status((select id from test_order_ids order by sequence_no desc limit 1), 'completed')$$,
  'admin can mark an order completed');
select is((public.get_pickup_capacity(current_date + 43, 'all')->>'reserved_items')::integer, 0,
  'completed orders no longer consume daily capacity');
select is((select count(*)::integer from public.bakery_orders where pickup_date=current_date + 43), 1,
  'completed orders remain in order history');

select * from finish();
rollback;
