-- Babita Food Cart: additive workflow migration
-- Review and run in the Supabase SQL Editor for the FOOD_CART project only.
-- This migration preserves existing customer, order, recipe and message rows.
begin;

alter table public.cart_customers
  alter column access_pin drop not null;

alter table public.cart_customers
  add column if not exists auth_user_id uuid,
  add column if not exists address text,
  add column if not exists latitude double precision,
  add column if not exists longitude double precision,
  add column if not exists is_active boolean not null default true;

alter table public.cart_orders
  add column if not exists latitude double precision,
  add column if not exists longitude double precision,
  add column if not exists delivery_notes text,
  add column if not exists payment_status text not null default 'pending',
  add column if not exists cook_user_id uuid,
  add column if not exists delivery_user_id uuid,
  add column if not exists assigned_at timestamptz,
  add column if not exists accepted_at timestamptz,
  add column if not exists preparing_at timestamptz,
  add column if not exists ready_at timestamptz,
  add column if not exists picked_up_at timestamptz,
  add column if not exists delivered_at timestamptz,
  add column if not exists cancelled_at timestamptz,
  add column if not exists customer_confirmed_at timestamptz;

create table if not exists public.cart_staff (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid unique,
  staff_code text unique not null,
  name text not null,
  phone text,
  role text not null check (role in ('admin','cook','delivery')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.cart_order_status_history (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.cart_orders(id) on delete cascade,
  status text not null,
  changed_by uuid,
  note text,
  created_at timestamptz not null default now()
);

create index if not exists cart_orders_customer_code_idx
  on public.cart_orders(customer_code);
create index if not exists cart_orders_status_idx
  on public.cart_orders(status);
create index if not exists cart_orders_delivery_user_idx
  on public.cart_orders(delivery_user_id);
create index if not exists cart_messages_customer_code_created_idx
  on public.cart_messages(customer_code, created_at);
create index if not exists cart_order_status_history_order_idx
  on public.cart_order_status_history(order_id, created_at);

commit;

-- IMPORTANT SECURITY NOTES:
-- 1) Do not GRANT anon unrestricted access to these tables.
-- 2) Do not expose Supabase service_role keys in browser code.
-- 3) Keep access_pin out of new auth flows; migrate customers to Supabase Auth
--    and link auth.users.id to cart_customers.auth_user_id before enforcing RLS.
-- 4) Add role/customer-scoped RLS policies and trusted server-side order/status
--    functions only after Auth accounts have been provisioned and tested.
-- 5) Existing rows are preserved; no customer/order/message data is deleted.
