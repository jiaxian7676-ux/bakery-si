-- Run this exact statement from two separate database sessions at the same
-- time on a clean test database. Both requests reserve 15 of the same day's
-- shared capacity; the row lock should allow one and reject the other.
select public.create_bakery_order(
  current_date + 55,
  'Concurrency test',
  '0912345678',
  'pickup',
  'Remove this test data by resetting the local database.',
  '[{"product_id":"salt-bread","quantity":15}]'::jsonb
);
