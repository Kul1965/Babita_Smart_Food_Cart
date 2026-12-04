// Babita Food Cart — secure customer provisioning
// Deploy as: supabase/functions/admin-create-customer/index.ts
// Required Edge Function secrets: SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY
// Never put the service-role key in browser code.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return reply({ error: "Server configuration incomplete" }, 500);

  const authHeader = req.headers.get("Authorization") || "";
  if (!authHeader.startsWith("Bearer ")) return reply({ error: "Sign in as admin first" }, 401);

  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: callerData, error: callerError } = await caller.auth.getUser();
  if (callerError || !callerData.user) return reply({ error: "Invalid session" }, 401);
  if (callerData.user.app_metadata?.role !== "admin") return reply({ error: "Admin access required" }, 403);

  let input: Record<string, unknown>;
  try { input = await req.json(); } catch { return reply({ error: "Invalid JSON" }, 400); }
  const customer_code = String(input.customer_code || "").trim().toUpperCase();
  const name = String(input.name || "").trim();
  const phone = String(input.phone || "").trim();
  const password = String(input.password || "");
  const photo_url = input.photo_url ? String(input.photo_url) : null;
  if (!/^[A-Z0-9_-]{3,32}$/.test(customer_code) || !name || phone.length < 7 || password.length < 10) {
    return reply({ error: "Customer ID, name, valid phone and a password of at least 10 characters are required" }, 400);
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: existing, error: lookupError } = await admin
    .from("cart_customers").select("id, auth_user_id").eq("customer_code", customer_code).maybeSingle();
  if (lookupError) return reply({ error: "Could not verify customer record" }, 500);
  if (!existing || existing.auth_user_id) return reply({ error: existing ? "Customer already has a login" : "Create the customer profile first" }, 409);

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    phone,
    password,
    phone_confirm: true,
    app_metadata: { role: "customer", customer_code },
    user_metadata: { name },
  });
  if (createError || !created.user) return reply({ error: createError?.message || "Could not create login" }, 400);

  const { error: linkError } = await admin.from("cart_customers")
    .update({ auth_user_id: created.user.id, name, phone, photo_url, is_active: true })
    .eq("id", existing.id);
  if (linkError) {
    await admin.auth.admin.deleteUser(created.user.id);
    return reply({ error: "Login could not be linked to the customer record" }, 500);
  }
  return reply({ ok: true, customer_code, message: "Customer login created" });
});
