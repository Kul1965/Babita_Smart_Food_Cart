-- Babita Smart Food Cart: initial schema
-- Run in Supabase SQL Editor. Never place service_role keys in browser code.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  role text not null default 'customer' check (role in ('admin','cook','customer')),
  created_at timestamptz not null default now()
);
create table if not exists public.menu_items (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text not null default '',
  price numeric(10,2) not null check (price >= 0),
  available_servings integer not null default 0 check (available_servings >= 0),
  is_available boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid references auth.users(id) on delete set null,
  customer_name text not null,
  note text not null default '',
  status text not null default 'new' check (status in ('new','accepted','preparing','ready','completed','cancelled')),
  total numeric(10,2) not null default 0 check (total >= 0),
  created_at timestamptz not null default now()
);
create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  menu_item_id uuid references public.menu_items(id) on delete set null,
  dish_name text not null,
  servings integer not null check (servings > 0),
  unit_price numeric(10,2) not null check (unit_price >= 0)
);
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid references auth.users(id) on delete set null,
  sender_name text not null default '',
  recipient_role text not null default 'all' check (recipient_role in ('all','admin','cook','customer')),
  body text not null,
  created_at timestamptz not null default now()
);

create or replace function public.current_role()
returns text language sql stable security definer set search_path = public
as $$ select role from public.profiles where id = auth.uid() $$;
create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = public
as $$ select coalesce(public.current_role() in ('admin','cook'), false) $$;

alter table public.profiles enable row level security;
alter table public.menu_items enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.messages enable row level security;

drop policy if exists "Profiles read self or staff" on public.profiles;
create policy "Profiles read self or staff" on public.profiles for select to authenticated using (id=auth.uid() or public.is_staff());
drop policy if exists "Users create own customer profile" on public.profiles;
create policy "Users create own customer profile" on public.profiles for insert to authenticated with check (id=auth.uid() and role='customer');
drop policy if exists "Staff update profiles" on public.profiles;
create policy "Staff update profiles" on public.profiles for update to authenticated using (public.current_role()='admin') with check (public.current_role()='admin');

drop policy if exists "Anyone read available menu" on public.menu_items;
create policy "Anyone read available menu" on public.menu_items for select to anon, authenticated using (is_available or public.is_staff());
drop policy if exists "Admin manage menu" on public.menu_items;
create policy "Admin manage menu" on public.menu_items for all to authenticated using (public.current_role()='admin') with check (public.current_role()='admin');

drop policy if exists "Customer create own orders" on public.orders;
create policy "Customer create own orders" on public.orders for insert to authenticated with check (customer_id=auth.uid() and status='new');
drop policy if exists "Customer or staff read orders" on public.orders;
create policy "Customer or staff read orders" on public.orders for select to authenticated using (customer_id=auth.uid() or public.is_staff());
drop policy if exists "Staff update orders" on public.orders;
create policy "Staff update orders" on public.orders for update to authenticated using (public.is_staff()) with check (public.is_staff());
drop policy if exists "Order items read by order owner or staff" on public.order_items;
create policy "Order items read by order owner or staff" on public.order_items for select to authenticated using (exists(select 1 from public.orders o where o.id=order_id and (o.customer_id=auth.uid() or public.is_staff())));
drop policy if exists "Customer insert items for own new order" on public.order_items;
create policy "Customer insert items for own new order" on public.order_items for insert to authenticated with check (exists(select 1 from public.orders o where o.id=order_id and o.customer_id=auth.uid() and o.status='new'));

drop policy if exists "Read relevant messages" on public.messages;
create policy "Read relevant messages" on public.messages for select to authenticated using (recipient_role='all' or recipient_role=public.current_role() or sender_id=auth.uid() or public.is_staff());
drop policy if exists "Send messages as self" on public.messages;
create policy "Send messages as self" on public.messages for insert to authenticated with check (sender_id=auth.uid());

-- New signups receive a customer profile. Admin/cook roles must be assigned by an administrator.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$ begin
  insert into public.profiles(id, display_name, role)
  values(new.id, coalesce(new.raw_user_meta_data->>'display_name',''), 'customer')
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();
