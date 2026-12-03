import { createClient } from "npm:@supabase/supabase-js@2";

const demoEmail = "admin@uir.ac.id";
const demoName = "Admin KOMPAS";
const demoProgramStudy = "Unit Laboratorium";
const defaultDemoNim = "198001012005";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://supabase.com",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-bootstrap-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Cache-Control": "no-store",
      "Content-Type": "application/json",
    },
  });
}

function secretsMatch(expected: string, provided: string) {
  const expectedBytes = new TextEncoder().encode(expected);
  const providedBytes = new TextEncoder().encode(provided);
  if (expectedBytes.length !== providedBytes.length) return false;

  let difference = 0;
  for (let index = 0; index < expectedBytes.length; index += 1) {
    difference |= expectedBytes[index] ^ providedBytes[index];
  }
  return difference === 0;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Metode tidak diizinkan." });
  }

  const bootstrapSecret = Deno.env.get("BOOTSTRAP_ADMIN_SECRET") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (bootstrapSecret.length < 32 || !supabaseUrl || !serviceRoleKey) {
    console.error("Demo admin bootstrap secrets are not configured.");
    return jsonResponse(500, { error: "Bootstrap Admin belum dikonfigurasi." });
  }
  if (!secretsMatch(bootstrapSecret, request.headers.get("x-bootstrap-secret") || "")) {
    return jsonResponse(401, { error: "Secret bootstrap tidak valid." });
  }

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(400, { error: "Permintaan tidak valid." });
  }
  if (!isRecord(input)) {
    return jsonResponse(400, { error: "Permintaan tidak valid." });
  }

  const password = typeof input.password === "string" ? input.password : "";
  const nim = typeof input.nim === "string" ? input.nim.trim() : defaultDemoNim;
  if (password.length < 12 || password.length > 128) {
    return jsonResponse(400, { error: "Kata sandi harus berisi 12 sampai 128 karakter." });
  }
  if (!/^[0-9]{8,20}$/.test(nim)) {
    return jsonResponse(400, { error: "NPM/NIP harus berisi 8 sampai 20 digit." });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const [nimLookup, emailLookup] = await Promise.all([
    adminClient.from("profiles").select("id").eq("nim", nim).maybeSingle(),
    adminClient.from("profiles").select("id").eq("email", demoEmail).maybeSingle(),
  ]);
  if (nimLookup.error || emailLookup.error) {
    console.error("Demo profile duplicate lookup failed:", nimLookup.error?.message || emailLookup.error?.message);
    return jsonResponse(500, { error: "Pemeriksaan profil demo gagal." });
  }
  if (nimLookup.data || emailLookup.data) {
    return jsonResponse(409, { error: "Email Admin atau NPM/NIP sudah terdaftar." });
  }

  const { data: created, error: createError } = await adminClient.auth.admin.createUser({
    email: demoEmail,
    password,
    email_confirm: true,
    user_metadata: {
      name: demoName,
      nim,
      program_study: demoProgramStudy,
    },
  });
  if (createError || !created.user) {
    if (createError?.status === 409 || createError?.status === 422) {
      return jsonResponse(409, { error: "Email Admin sudah terdaftar di Supabase Auth." });
    }
    console.error("Demo Admin Auth creation failed:", createError?.message || "No user returned.");
    return jsonResponse(502, { error: "Pembuatan pengguna Auth gagal." });
  }

  const { data: profile, error: profileError } = await adminClient
    .from("profiles")
    .update({
      name: demoName,
      nim,
      email: demoEmail,
      role: "Admin",
      status: "Aktif",
      program_study: demoProgramStudy,
    })
    .eq("id", created.user.id)
    .select("id")
    .maybeSingle();

  if (profileError || !profile) {
    console.error("Demo Admin profile promotion failed:", profileError?.message || "Profile not found.");
    const { error: deleteError } = await adminClient.auth.admin.deleteUser(created.user.id);
    if (deleteError) {
      console.error("Demo Admin rollback failed:", deleteError.message);
    }
    return jsonResponse(500, { error: "Profil Admin gagal disiapkan; pembuatan akun dibatalkan." });
  }

  return jsonResponse(201, {
    email: demoEmail,
    name: demoName,
    nim,
    role: "Admin",
    status: "Aktif",
    emailConfirmed: true,
  });
});
