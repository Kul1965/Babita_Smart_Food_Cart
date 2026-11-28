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

-- Replace legacy global staff policies with cart-scoped access.
drop policy if exists "Anyone read available menu" on public.menu_items;
drop policy if exists "Admin manage menu" on public.menu_items;
create policy "Read menu for active cart" on public.menu_items for select to anon,authenticated
using (is_available and cart_id is not null or public.has_cart_role(cart_id));
create policy "Cart admins manage menu" on public.menu_items for all to authenticated
using (public.has_cart_role(cart_id,array['cart_admin'])) with check (public.has_cart_role(cart_id,array['cart_admin']));

drop policy if exists "Customer create own orders" on public.orders;
drop policy if exists "Customer or staff read orders" on public.orders;
drop policy if exists "Staff update orders" on public.orders;
create policy "Cart members read orders" on public.orders for select to authenticated
using (customer_id=auth.uid() or public.has_cart_role(cart_id,array['cart_admin','cook']));
create policy "Customers create own cart orders" on public.orders for insert to authenticated
with check (customer_id=auth.uid() and status='new' and public.has_cart_role(cart_id,array['customer','cart_admin']));
create policy "Cart staff update orders" on public.orders for update to authenticated
using (public.has_cart_role(cart_id,array['cart_admin','cook']))
with check (public.has_cart_role(cart_id,array['cart_admin','cook']));

drop policy if exists "Order items read by order owner or staff" on public.order_items;
drop policy if exists "Customer insert items for own new order" on public.order_items;
create policy "Read items for authorized cart order" on public.order_items for select to authenticated
using (exists(select 1 from public.orders o where o.id=order_id and (o.customer_id=auth.uid() or public.has_cart_role(o.cart_id,array['cart_admin','cook']))));
create policy "Insert items for own new cart order" on public.order_items for insert to authenticated
with check (exists(select 1 from public.orders o where o.id=order_id and o.customer_id=auth.uid() and o.status='new' and public.has_cart_role(o.cart_id,array['customer','cart_admin'])));

drop policy if exists "Staff read ingredients" on public.ingredients;
drop policy if exists "Admin manage ingredients" on public.ingredients;
create policy "Cart staff read ingredients" on public.ingredients for select to authenticated
using (public.has_cart_role(cart_id,array['cart_admin','cook']));
create policy "Cart admins manage ingredients" on public.ingredients for all to authenticated
using (public.has_cart_role(cart_id,array['cart_admin'])) with check (public.has_cart_role(cart_id,array['cart_admin']));

drop policy if exists "Staff read recipes" on public.recipes;
drop policy if exists "Admin manage recipes" on public.recipes;
create policy "Cart staff read recipes" on public.recipes for select to authenticated
using (public.has_cart_role(cart_id,array['cart_admin','cook']));
create policy "Cart admins manage recipes" on public.recipes for all to authenticated
using (public.has_cart_role(cart_id,array['cart_admin'])) with check (public.has_cart_role(cart_id,array['cart_admin']));

drop policy if exists "Staff read recipe ingredients" on public.recipe_ingredients;
drop policy if exists "Admin manage recipe ingredients" on public.recipe_ingredients;
create policy "Cart staff read recipe ingredients" on public.recipe_ingredients for select to authenticated
using (exists(select 1 from public.recipes r where r.id=recipe_id and public.has_cart_role(r.cart_id,array['cart_admin','cook'])));
create policy "Cart admins manage recipe ingredients" on public.recipe_ingredients for all to authenticated
using (exists(select 1 from public.recipes r where r.id=recipe_id and public.has_cart_role(r.cart_id,array['cart_admin'])))
with check (exists(select 1 from public.recipes r where r.id=recipe_id and public.has_cart_role(r.cart_id,array['cart_admin'])));

drop policy if exists "Read relevant messages" on public.messages;
drop policy if exists "Send messages as self" on public.messages;
create policy "Read messages in own cart" on public.messages for select to authenticated
using (public.has_cart_role(cart_id) and (recipient_role='all' or recipient_role=public.current_role() or sender_id=auth.uid()));
create policy "Send messages in own cart" on public.messages for insert to authenticated
with check (sender_id=auth.uid() and public.has_cart_role(cart_id));


-- Cloud admin profile/settings (display name and compressed avatar URL).
create table if not exists public.platform_settings (
  id boolean primary key default true check (id),
  admin_name text not null default '',
  admin_avatar_url text,
  updated_at timestamptz not null default now()
);
alter table public.platform_settings enable row level security;
drop policy if exists "Anyone can read platform display settings" on public.platform_settings;
create policy "Anyone can read platform display settings" on public.platform_settings
for select to anon, authenticated using (true);
drop policy if exists "Platform admins update platform settings" on public.platform_settings;
create policy "Platform admins update platform settings" on public.platform_settings
for update to authenticated using (public.is_platform_admin())
with check (public.is_platform_admin());
drop policy if exists "Platform admins create platform settings" on public.platform_settings;
create policy "Platform admins create platform settings" on public.platform_settings
for insert to authenticated with check (public.is_platform_admin());

-- Create a public Storage bucket named "food-cart-avatars" in Supabase Storage.
-- Restrict writes to platform admins; public read is needed for the header avatar.
-- Apply these policies after creating the bucket in Storage:
-- create policy "Public read food cart avatars" on storage.objects for select to public
--   using (bucket_id = 'food-cart-avatars');
-- create policy "Platform admin upload food cart avatars" on storage.objects for insert to authenticated
--   with check (bucket_id = 'food-cart-avatars' and public.is_platform_admin());
-- create policy "Platform admin update food cart avatars" on storage.objects for update to authenticated
--   using (bucket_id = 'food-cart-avatars' and public.is_platform_admin())
--   with check (bucket_id = 'food-cart-avatars' and public.is_platform_admin());
-- create policy "Platform admin delete food cart avatars" on storage.objects for delete to authenticated
--   using (bucket_id = 'food-cart-avatars' and public.is_platform_admin());
