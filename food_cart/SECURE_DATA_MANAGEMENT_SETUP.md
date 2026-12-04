# Babita Food Cart — secure Data Management setup

This setup is for only the Supabase project qztxvucjyjygmhhgomiz and GitHub repository kul1965/food_cart.

## What has been added to GitHub
- supabase_food_cart_secure_archive.sql — creates the archive table, enables RLS, revokes direct access from anon/authenticated, and grants access only to the service role.
- supabase/functions/admin-data-management/index.ts — Admin-authenticated server endpoint for listing, archiving, restoring, and permanently deleting archived copies.
- data-management.html — uses Supabase email/password Auth instead of the old browser passcode.

The Edge Function checks the signed-in user's app_metadata.role = admin before every operation. The service-role key is used only inside the Edge Function, never in the web page.

## Step 1 — Run the archive SQL
Open SQL Editor for project qztxvucjyjygmhhgomiz and run the complete file: supabase_food_cart_secure_archive.sql
This does not delete or modify existing customer, order, recipe, or message rows.

## Step 2 — Create the Admin Auth user
In Supabase Dashboard → Authentication → Users, create an Email user for the administrator and set a strong password. Confirm the email if the project requires it.
Then in SQL Editor replace the email below with the exact Admin email and run:

```sql
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
  || jsonb_build_object('role', 'admin')
where email = 'YOUR_ADMIN_EMAIL_HERE';
```
Check that exactly one row was updated. Do not set the role in user metadata; it must be in app metadata.

## Step 3 — Deploy the Edge Function
Deploy supabase/functions/admin-data-management as function name admin-data-management.
With Supabase CLI, from the repository root:

```bash
supabase functions deploy admin-data-management
```

Set these Edge Function secrets in Supabase Dashboard → Edge Functions → Secrets:
- SUPABASE_URL = https://qztxvucjyjygmhhgomiz.supabase.co
- SUPABASE_ANON_KEY = the project's publishable/anon key
- SUPABASE_SERVICE_ROLE_KEY = the project's service-role secret key

Never put the service-role key in GitHub, HTML, or browser JavaScript. Do not send it in chat.

## Step 4 — Test
Open https://kul1965.github.io/food_cart/data-management.html
1. Sign in with the Admin Auth email and password.
2. Press Refresh. Confirm the tables and counts load.
3. Test Archive on one non-critical test record only.
4. Confirm it appears under Archived records.
5. Test Restore and confirm it returns to the original table.
6. Only after this works, test permanent deletion on a disposable archived test record.

## Important limits
- Existing customer/order/message rows are preserved by the SQL migration.
- This page's operations are protected by the Edge Function's Admin role check.
- The other legacy pages (storefront, customer portal, cook/delivery and the main Admin dashboard) still need their own Auth/RLS migration before enabling RLS on their business tables. Do not enable RLS on all business tables yet, or those old pages may stop working.
- Do not grant unrestricted table access to anon.