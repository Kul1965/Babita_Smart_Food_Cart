-- Babita Food Cart: secure archive storage
-- Run ONLY in project qztxvucjyjygmhhgomiz (FOOD_CART).
-- Existing business tables and rows are not deleted or modified.
begin;

create table if not exists public.cart_data_archive (
  id uuid primary key default gen_random_uuid(),
  source_table text not null check (source_table in ('cart_customers','cart_orders','cart_recipes','cart_messages')),
  source_id text not null,
  record_data jsonb not null,
  archived_at timestamptz not null default now(),
  archived_by uuid
);

create index if not exists cart_data_archive_date_idx
  on public.cart_data_archive(archived_at desc);
create index if not exists cart_data_archive_type_idx
  on public.cart_data_archive(source_table);

alter table public.cart_data_archive enable row level security;
revoke all on table public.cart_data_archive from anon, authenticated;
grant all on table public.cart_data_archive to service_role;

commit;

-- Access is intentionally through the admin-data-management Edge Function.
-- Do not add public/anon policies. The function verifies app_metadata.role='admin'.
