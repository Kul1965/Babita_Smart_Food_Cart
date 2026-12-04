// Supabase Edge Function: food-cart-create-member
// Admin creates a member username and password. Username auth uses a private synthetic email;
// the contact phone is profile metadata only, so no SMS provider is needed for chat login.
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, DELETE, OPTIONS"
};
const USER_DOMAIN = "members.foodcart.local";
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}
function normalizePhone(raw: unknown) {
  const digits = String(raw || "").replace(/\D/g, "");
  if (digits.length === 10) return "+91" + digits;
  if (digits.length === 12 && digits.startsWith("91")) return "+" + digits;
  if (digits.length >= 8 && digits.length <= 15) return "+" + digits;
  throw new Error("Valid contact number required");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST" && req.method !== "DELETE") return json({ error: "Method not allowed" }, 405);

  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const auth = req.headers.get("Authorization") ?? "";
    const callerClient = createClient(url, anonKey, { global: { headers: { Authorization: auth } } });
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data: { user }, error: authError } = await callerClient.auth.getUser();
    if (authError || !user) return json({ error: "Unauthorized" }, 401);
    const { data: caller, error: callerError } = await admin.from("food_cart_profiles").select("role,active").eq("user_id", user.id).maybeSingle();
    if (callerError || !caller?.active || !["admin", "owner"].includes(caller.role)) return json({ error: "Admin role required" }, 403);

    if (req.method === "POST") {
      let body: Record<string, unknown>;
      try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }
      const displayName = String(body.displayName ?? "").trim();
      const username = String(body.username ?? "").trim().toLowerCase();
      const password = String(body.password ?? "");
      const imageUrl = String(body.imageUrl ?? "").slice(0, 70000);
      if (!displayName) return json({ error: "Member name required" }, 400);
      if (!/^[a-z0-9][a-z0-9_.-]{2,23}$/.test(username)) return json({ error: "Username: 3-24 letters/numbers; . _ - allowed" }, 400);
      if (password.length < 8) return json({ error: "Password must be at least 8 characters" }, 400);
      let phone = "";
      try { phone = normalizePhone(body.phone); } catch (e) { return json({ error: e.message }, 400); }
      const email = `${username}@${USER_DOMAIN}`;
      const { data, error } = await admin.auth.admin.createUser({
        email, email_confirm: true, password,
        user_metadata: { display_name: displayName, username, phone, image_url: imageUrl }
      });
      if (error) return json({ error: error.message }, 400);
      const { error: profileError } = await admin.from("food_cart_profiles").insert({
        user_id: data.user.id, display_name: displayName, username, phone,
        image_url: imageUrl, role: "customer", active: true
      });
      if (profileError) {
        await admin.auth.admin.deleteUser(data.user.id);
        return json({ error: profileError.message }, 400);
      }
      return json({ id: data.user.id, displayName, username, phone, role: "customer" });
    }

    let body: Record<string, unknown>;
    try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }
    const userId = String(body.userId ?? "");
    if (!userId) return json({ error: "userId required" }, 400);
    const { data: target } = await admin.from("food_cart_profiles").select("role").eq("user_id", userId).maybeSingle();
    if (target?.role === "owner") return json({ error: "Owner accounts cannot be deleted here" }, 403);
    const { error } = await admin.auth.admin.deleteUser(userId);
    if (error) return json({ error: error.message }, 400);
    return json({ deleted: true });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Unexpected server error" }, 500);
  }
});
