-- FOOD_CART ONLY: repair server-side service-role access for the secure admin data function.
-- Run this in Supabase SQL Editor for project qztxvucjyjygmhhgomiz.
-- This does NOT grant access to anon/authenticated and does NOT change or delete rows.
begin;

grant usage on schema public to service_role;

grant all privileges on table
  public.cart_customers,
  public.cart_orders,
  public.cart_recipes,
  public.cart_messages
to service_role;

do $$
begin
  if to_regclass('public.cart_data_archive') is not null then
    execute 'grant all privileges on table public.cart_data_archive to service_role';
  end if;
end $$;

grant usage, select, update on all sequences in schema public to service_role;

commit;

-- Reload https://kul1965.github.io/food_cart/data-management.html and press Refresh.
-- If permission errors remain, verify the Edge Function SERVICE_ROLE_KEY belongs
-- to FOOD_CART and is the project's service-role/secret key, then redeploy.
-- Never put that key in browser code.
