# Babita Food Cart — secure login rollout

This is a staged security upgrade for the **food_cart** Supabase project. It does not alter the live browser pages by itself.

## Why this is needed
The current Admin page contains a browser-visible passcode (`1234`), and customer PINs are stored/read directly from `cart_customers.access_pin`. Browser-side checks are not authentication. The customer chat page also restores a profile from localStorage and currently reads all orders before filtering them in the browser. These patterns expose customer data and must be replaced before enabling Row Level Security.

## Files in this rollout
- `supabase/functions/admin-create-customer/index.ts`: server-side customer account provisioning. It accepts requests only from a signed-in Supabase Auth user whose **app_metadata.role** is `admin`.
- `supabase_food_cart_workflow_migration.sql`: additive workflow columns and staff/history tables. It preserves existing rows.

## Required setup (do not skip)
1. In the Supabase Dashboard for project `qztxvucjyjygmhhgomiz`, enable Phone Auth and configure an SMS provider. The function currently marks the supplied phone as confirmed; use this only if the Admin has independently verified the phone number. Otherwise change `phone_confirm` to `false` and use OTP verification.
2. Create the first Admin Auth user in Supabase Auth. In a trusted server-side/admin-only process, set that user's `app_metadata.role` to `admin`. Never set this role from browser code or user-editable metadata.
3. Deploy the Edge Function and set its secrets using the Supabase CLI or Dashboard. Required secrets are `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`. The service-role key belongs only in Edge Function secrets.
4. Run the existing additive workflow migration in the Supabase SQL Editor for this project only.
5. Before enabling RLS, migrate **all** browser pages (storefront, Admin, customer, cook and delivery) to Supabase Auth and role-scoped queries/policies. Test each role with separate accounts. Do not add permissive `anon` policies and do not disable RLS to make errors disappear.

## Important current-state warning
The live Admin passcode and legacy PIN login are still present until the front-end migration is completed. Do not treat the current site as secure for real customer personal information. Do not delete `access_pin` or existing customer/order/message rows during the transition.

## Function request
Call `POST /functions/v1/admin-create-customer` with the signed-in Admin access token and JSON:
```json
{
  "customer_code": "CUST101",
  "name": "Customer Name",
  "phone": "+61...",
  "password": "a-long-one-time-password",
  "photo_url": null
}
```
The customer must change/use a strong password and complete phone verification according to the configured Auth flow. The function never returns or stores a plaintext PIN in the customer profile.
