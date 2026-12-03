import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const invalidLoginMessage =
  "NPM/NIP, email, atau kata sandi tidak cocok. Jika konfirmasi email aktif, pastikan email sudah dikonfirmasi.";

function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Metode tidak diizinkan." });
  }

  let input: { identifier?: unknown; password?: unknown };
  try {
    input = await request.json();
  } catch {
    return jsonResponse(400, { error: "Permintaan tidak valid." });
  }

  const identifier = typeof input.identifier === "string" ? input.identifier.trim() : "";
  const password = typeof input.password === "string" ? input.password : "";
  const isNim = /^[0-9]{8,20}$/.test(identifier);
  const isEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(identifier);
  if ((!isNim && !isEmail) || password.length < 1 || password.length > 256) {
    return jsonResponse(400, { error: "NPM/NIP, email, atau kata sandi tidak valid." });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    console.error("Supabase function secrets are not configured.");
    return jsonResponse(500, { error: "Layanan login belum dikonfigurasi." });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const authClient = createClient(supabaseUrl, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const lookup = adminClient
    .from("profiles")
    .select("email, role, status")
    .limit(1);
  const { data: profile, error: lookupError } = isNim
    ? await lookup.eq("nim", identifier).maybeSingle()
    : await lookup.eq("email", identifier.toLowerCase()).maybeSingle();

  if (lookupError) {
    console.error("Profile lookup failed:", lookupError.message);
    return jsonResponse(500, { error: "Login gagal diproses. Coba lagi nanti." });
  }
  if (!profile || profile.status !== "Aktif" || !["Mahasiswa", "Admin"].includes(profile.role)) {
    return jsonResponse(401, { error: invalidLoginMessage });
  }

  const { data, error: authError } = await authClient.auth.signInWithPassword({
    email: profile.email,
    password,
  });
  if (authError || !data.session) {
    return jsonResponse(401, { error: invalidLoginMessage });
  }

  return jsonResponse(200, {
    access_token: data.session.access_token,
    refresh_token: data.session.refresh_token,
    expires_in: data.session.expires_in,
    token_type: data.session.token_type,
  });
});
