// Babita Food Cart — secure admin-only data management API
// Supabase Edge Function: admin-data-management
//
// Required Edge Function secrets:
//   SUPABASE_URL
//   SERVICE_ROLE_KEY
//
// The service-role key is used ONLY inside this Edge Function.
// Never put it in admin.html, JavaScript, or any public file.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const TABLES = ["cart_customers", "cart_orders", "cart_recipes", "cart_messages"] as const;
type TableName = (typeof TABLES)[number];

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return reply({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  // Your Supabase project has this custom secret named SERVICE_ROLE_KEY.
  // The fallback also supports the conventional secret name.
  const serviceRoleKey =
    Deno.env.get("SERVICE_ROLE_KEY") ||
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseUrl || !serviceRoleKey) {
    return reply({
      error: "Missing Edge Function secrets. Set SUPABASE_URL and SERVICE_ROLE_KEY.",
    }, 500);
  }

  const authorization = req.headers.get("Authorization") || "";
  const token = authorization.startsWith("Bearer ")
    ? authorization.slice(7).trim()
    : "";

  if (!token) {
    return reply({ error: "Admin sign-in required" }, 401);
  }

  // Service key stays server-side. getUser(token) verifies the caller's JWT
  // with Supabase Auth; no SUPABASE_ANON_KEY secret is needed.
  const db = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: authData, error: authError } = await db.auth.getUser(token);
  const user = authData?.user;

  if (authError || !user) {
    return reply({ error: "Session expired. Sign in again." }, 401);
  }

  if (user.app_metadata?.role !== "admin") {
    return reply({ error: "This account is not assigned the Admin role." }, 403);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = await req.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return reply({ error: "Request body must be a JSON object." }, 400);
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return reply({ error: "Invalid JSON request body." }, 400);
  }

  const action = String(body.action || "");

  if (action === "list") {
    const results = await Promise.all([
      ...TABLES.map(async (table) => ({
        table,
        ...(await db.from(table)
          .select("*")
          .order("created_at", { ascending: false })
          .limit(500)),
      })),
      (async () => ({
        table: "cart_data_archive",
        ...(await db.from("cart_data_archive")
          .select("*")
          .order("archived_at", { ascending: false })
          .limit(500)),
      }))(),
    ]);

    const errors = results
      .filter((result) => result.error)
      .map((result) => ({
        table: result.table,
        message: result.error!.message,
      }));

    const data: Record<string, unknown[]> = {};
    for (const result of results) {
      if (!result.error) data[result.table] = result.data || [];
    }

    return reply({ data, errors });
  }

  if (action === "archive") {
    const table = String(body.table || "") as TableName;
    const id = String(body.id || "");

    if (!TABLES.includes(table) || !id) {
      return reply({ error: "Invalid table or record ID." }, 400);
    }

    const found = await db.from(table).select("*").eq("id", id).maybeSingle();
    if (found.error) return reply({ error: found.error.message }, 400);
    if (!found.data) return reply({ error: "Record not found." }, 404);

    const saved = await db.from("cart_data_archive").insert({
      source_table: table,
      source_id: id,
      record_data: found.data,
      archived_by: user.id,
    }).select("id").single();

    if (saved.error) return reply({ error: saved.error.message }, 400);

    const removed = await db.from(table).delete().eq("id", id);
    if (removed.error) {
      await db.from("cart_data_archive").delete().eq("id", saved.data.id);
      return reply({
        error: "Archive was rolled back because the original record could not be removed: " +
          removed.error.message,
      }, 400);
    }

    return reply({ ok: true });
  }

  if (action === "restore") {
    const id = String(body.id || "");
    if (!id) return reply({ error: "Archive ID required." }, 400);

    const archived = await db.from("cart_data_archive")
      .select("*")
      .eq("id", id)
      .maybeSingle();

    if (archived.error) return reply({ error: archived.error.message }, 400);
    if (!archived.data || !TABLES.includes(archived.data.source_table)) {
      return reply({ error: "Archive record not found or invalid." }, 404);
    }

    const restored = await db.from(archived.data.source_table)
      .insert(archived.data.record_data);

    if (restored.error) {
      return reply({ error: "Restore failed: " + restored.error.message }, 400);
    }

    const removed = await db.from("cart_data_archive").delete().eq("id", id);
    if (removed.error) {
      return reply({
        error: "Record restored, but the archive copy remains: " + removed.error.message,
      }, 400);
    }

    return reply({ ok: true });
  }

  if (action === "delete_archive") {
    const id = String(body.id || "");
    if (!id) return reply({ error: "Archive ID required." }, 400);

    const removed = await db.from("cart_data_archive").delete().eq("id", id);
    if (removed.error) return reply({ error: removed.error.message }, 400);

    return reply({ ok: true });
  }

  return reply({ error: "Unknown action." }, 400);
});
