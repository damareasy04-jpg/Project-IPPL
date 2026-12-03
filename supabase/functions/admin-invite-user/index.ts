import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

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

  const authorization = request.headers.get("authorization") || "";
  const token = authorization.replace(/^Bearer\s+/i, "");
  if (!token || token === authorization) {
    return jsonResponse(401, { error: "Sesi Admin tidak ditemukan." });
  }

  let input: {
    name?: unknown;
    nim?: unknown;
    email?: unknown;
    programStudy?: unknown;
    role?: unknown;
    status?: unknown;
  };
  try {
    input = await request.json();
  } catch {
    return jsonResponse(400, { error: "Permintaan tidak valid." });
  }

  const name = typeof input.name === "string" ? input.name.trim() : "";
  const nim = typeof input.nim === "string" ? input.nim.trim() : "";
  const email = typeof input.email === "string" ? input.email.trim().toLowerCase() : "";
  const programStudy = typeof input.programStudy === "string" ? input.programStudy.trim() : "";
  const role = input.role === "Admin" ? "Admin" : "Mahasiswa";
  const allowedStatuses = new Set([
    "Aktif",
    "Menunggu Verifikasi",
    "Nonaktif",
    "Dibekukan",
    "Blacklist",
  ]);
  const status = typeof input.status === "string" && allowedStatuses.has(input.status)
    ? input.status
    : "Menunggu Verifikasi";

  if (name.length < 2 || name.length > 120 || !/^[0-9]{8,20}$/.test(nim)
      || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || programStudy.length > 120) {
    return jsonResponse(400, { error: "Nama, NPM/NIP, email, atau program studi tidak valid." });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    console.error("Supabase function secrets are not configured.");
    return jsonResponse(500, { error: "Layanan undangan belum dikonfigurasi." });
  }

  const authClient = createClient(supabaseUrl, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: authData, error: authError } = await authClient.auth.getUser(token);
  if (authError || !authData.user) {
    return jsonResponse(401, { error: "Sesi Admin tidak valid atau sudah berakhir." });
  }

  const { data: adminProfile, error: profileError } = await adminClient
    .from("profiles")
    .select("role, status")
    .eq("id", authData.user.id)
    .maybeSingle();
  if (profileError) {
    console.error("Admin profile lookup failed:", profileError.message);
    return jsonResponse(500, { error: "Hak akses Admin gagal diverifikasi." });
  }
  if (!adminProfile || adminProfile.role !== "Admin" || adminProfile.status !== "Aktif") {
    return jsonResponse(403, { error: "Hanya Admin aktif yang dapat mengundang akun." });
  }

  const [nimLookup, emailLookup] = await Promise.all([
    adminClient.from("profiles").select("id").eq("nim", nim).maybeSingle(),
    adminClient.from("profiles").select("id").eq("email", email).maybeSingle(),
  ]);
  if (nimLookup.error || emailLookup.error) {
    console.error("Duplicate profile lookup failed:", nimLookup.error?.message || emailLookup.error?.message);
    return jsonResponse(500, { error: "Pemeriksaan akun duplikat gagal." });
  }
  if (nimLookup.data || emailLookup.data) {
    return jsonResponse(409, { error: "NPM/NIP atau email sudah terdaftar." });
  }

  const { data: invitation, error: inviteError } = await adminClient.auth.admin.inviteUserByEmail(email, {
    data: { name, nim, program_study: programStudy },
  });
  if (inviteError || !invitation.user) {
    console.error("User invitation failed:", inviteError?.message || "No user returned.");
    return jsonResponse(502, { error: "Undangan email gagal dikirim. Periksa konfigurasi email Supabase." });
  }

  const { error: updateError } = await adminClient.from("profiles").update({
    name,
    nim,
    email,
    role,
    status,
    program_study: programStudy,
  }).eq("id", invitation.user.id);
  if (updateError) {
    console.error("Invited profile update failed:", updateError.message);
    return jsonResponse(500, { error: "Undangan terkirim, tetapi profil belum selesai disiapkan. Minta Admin memeriksa tabel profiles." });
  }

  return jsonResponse(200, {
    profile: {
      id: invitation.user.id,
      nim,
      name,
      email,
      role,
      status,
      program_study: programStudy,
    },
  });
});
