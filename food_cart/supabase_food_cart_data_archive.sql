-- Babita Food Cart: data archive
-- Additive only. Does not touch app_state or Smart Food Cart tables.
begin;
create table if not exists public.cart_data_archive (
  id uuid primary key default gen_random_uuid(),
  source_table text not null check (source_table in ('cart_customers','cart_orders','cart_recipes','cart_messages')),
  source_id text not null,
  record_data jsonb not null,
  archived_at timestamptz not null default now(),
  archived_by text
);
create index if not exists cart_data_archive_date_idx
  on public.cart_data_archive(archived_at desc);
create index if not exists cart_data_archive_type_idx
  on public.cart_data_archive(source_table);
commit;
