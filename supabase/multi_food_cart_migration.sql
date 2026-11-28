-- Multi-Food Cart foundation (additive migration)
-- Run in Supabase SQL Editor. Keeps existing tables/data; never use service_role in browser.
create extension if not exists pgcrypto;

create table if not exists public.food_carts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  description text not null default '',
  logo_url text,
  is_active boolean not null default true,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.cart_memberships (
  id uuid primary key default gen_random_uuid(),
  cart_id uuid not null references public.food_carts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('cart_admin','cook','customer')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(cart_id,user_id)
);

create table if not exists public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.is_platform_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.platform_admins where user_id=auth.uid()) $$;

create or replace function public.has_cart_role(target_cart uuid, allowed_roles text[] default array['cart_admin','cook','customer'])
returns boolean language sql stable security definer set search_path=public
as $$ select public.is_platform_admin() or exists(
  select 1 from public.cart_memberships m
  where m.cart_id=target_cart and m.user_id=auth.uid()
    and m.is_active and m.role=any(allowed_roles)
) $$;

alter table public.food_carts enable row level security;
alter table public.cart_memberships enable row level security;
alter table public.platform_admins enable row level security;

drop policy if exists "Active carts are discoverable" on public.food_carts;
create policy "Active carts are discoverable" on public.food_carts
for select to anon,authenticated using (is_active or public.is_platform_admin());
drop policy if exists "Platform admins manage carts" on public.food_carts;
create policy "Platform admins manage carts" on public.food_carts
for all to authenticated using (public.is_platform_admin()) with check (public.is_platform_admin());

drop policy if exists "Members see own memberships or platform admins" on public.cart_memberships;
create policy "Members see own memberships or platform admins" on public.cart_memberships
for select to authenticated using (user_id=auth.uid() or public.is_platform_admin());
drop policy if exists "Platform admins manage memberships" on public.cart_memberships;
create policy "Platform admins manage memberships" on public.cart_memberships
for all to authenticated using (public.is_platform_admin()) with check (public.is_platform_admin());

drop policy if exists "Platform admins read themselves" on public.platform_admins;
create policy "Platform admins read themselves" on public.platform_admins
for select to authenticated using (user_id=auth.uid());

-- Tenant scope existing operational records. Nullable columns preserve compatibility
-- until records are assigned to a cart through the app's migration workflow.
alter table public.menu_items add column if not exists cart_id uuid references public.food_carts(id) on delete cascade;
alter table public.orders add column if not exists cart_id uuid references public.food_carts(id) on delete cascade;
alter table public.ingredients add column if not exists cart_id uuid references public.food_carts(id) on delete cascade;
alter table public.recipes add column if not exists cart_id uuid references public.food_carts(id) on delete cascade;
alter table public.messages add column if not exists cart_id uuid references public.food_carts(id) on delete cascade;

create index if not exists menu_items_cart_id_idx on public.menu_items(cart_id);
create index if not exists orders_cart_id_idx on public.orders(cart_id);
create index if not exists ingredients_cart_id_idx on public.ingredients(cart_id);
create index if not exists recipes_cart_id_idx on public.recipes(cart_id);
create index if not exists messages_cart_id_idx on public.messages(cart_id);
create index if not exists cart_memberships_user_cart_idx on public.cart_memberships(user_id,cart_id) where is_active;

-- IMPORTANT: assign the first platform administrator explicitly after migration:
-- insert into public.platform_admins(user_id)
-- select id from auth.users where lower(email)=lower('YOUR_ADMIN_EMAIL');
-- Do not enable public writes or place service-role credentials in frontend code.
