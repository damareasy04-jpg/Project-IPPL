import { createClient } from "npm:@supabase/supabase-js@2";
import { decryptRegistrationToken, type RegistrationTokenPayload } from "../_shared/registration-token.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Cache-Control": "no-store", "Content-Type": "application/json" },
  });
}

async function findAuthUserByEmail(
  adminClient: ReturnType<typeof createClient>,
  email: string,
) {
  for (let page = 1; page <= 20; page++) {
    const { data, error } = await adminClient.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw new Error(`Auth user lookup failed: ${error.message}`);
    const existing = data.users.find(user => user.email?.toLowerCase() === email);
    if (existing) return existing;
    if (data.users.length < 1000) return null;
  }
  throw new Error("Auth user lookup exceeded the supported page limit.");
}

async function inspectExistingProfile(
  adminClient: ReturnType<typeof createClient>,
  email: string,
  nim: string,
) {
  const [emailLookup, nimLookup] = await Promise.all([
    adminClient.from("profiles").select("id, email, nim").eq("email", email).maybeSingle(),
    adminClient.from("profiles").select("id, email, nim").eq("nim", nim).maybeSingle(),
  ]);
  if (emailLookup.error || nimLookup.error) {
    throw new Error(emailLookup.error?.message || nimLookup.error?.message || "Profile lookup failed.");
  }
  if (!emailLookup.data && !nimLookup.data) return "none";
  if (emailLookup.data?.id === nimLookup.data?.id
      && emailLookup.data?.email === email
      && emailLookup.data?.nim === nim) return "complete";
  return "conflict";
}

Deno.serve(async request => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Metode tidak diizinkan." });
  }

  let parsedInput: unknown;
  try {
    parsedInput = await request.json();
  } catch {
    return jsonResponse(400, { error: "Permintaan penyelesaian pendaftaran tidak valid." });
  }
  if (typeof parsedInput !== "object" || parsedInput === null || Array.isArray(parsedInput)) {
    return jsonResponse(400, { error: "Permintaan penyelesaian pendaftaran tidak valid." });
  }
  const input = parsedInput as { token?: unknown; password?: unknown };
  const token = typeof input.token === "string" ? input.token : "";
  const password = typeof input.password === "string" ? input.password : "";
  if (!token || token.length > 4096 || password.length < 8 || password.length > 256) {
    return jsonResponse(400, { error: "Tautan verifikasi atau kata sandi tidak valid." });
  }

  const registrationTokenSecret = Deno.env.get("REGISTRATION_TOKEN_SECRET");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const registrationAppUrl = Deno.env.get("REGISTRATION_APP_URL");
  if (!registrationTokenSecret || !supabaseUrl || !serviceRoleKey || !registrationAppUrl) {
    console.error("Email registration secrets are not fully configured.");
    return jsonResponse(500, { error: "Layanan pendaftaran email belum dikonfigurasi." });
  }
  let appOrigin: string;
  try {
    appOrigin = new URL(registrationAppUrl).origin;
  } catch {
    return jsonResponse(500, { error: "URL aplikasi untuk verifikasi email tidak valid." });
  }
  if (request.headers.get("origin") !== appOrigin) {
    return jsonResponse(403, { error: "Permintaan pendaftaran berasal dari alamat yang tidak diizinkan." });
  }

  let registration: RegistrationTokenPayload | null;
  try {
    registration = await decryptRegistrationToken(token, registrationTokenSecret);
  } catch (error) {
    console.error("Registration token could not be checked:", error);
    return jsonResponse(500, { error: "Verifikasi email gagal diproses." });
  }
  if (!registration) {
    return jsonResponse(400, { error: "Tautan verifikasi tidak valid atau sudah kedaluwarsa. Minta tautan baru." });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  let existingAuthUser: Awaited<ReturnType<typeof findAuthUserByEmail>>;
  try {
    existingAuthUser = await findAuthUserByEmail(adminClient, registration.email);
  } catch (error) {
    console.error(error);
    return jsonResponse(500, { error: "Pemeriksaan akun Auth gagal. Coba lagi nanti." });
  }

  if (existingAuthUser?.invited_at) {
    return jsonResponse(409, { error: "Email memiliki undangan Admin yang belum diselesaikan. Hubungi Admin." });
  }
  if (existingAuthUser?.email_confirmed_at) {
    let existingProfile: string;
    try {
      existingProfile = await inspectExistingProfile(adminClient, registration.email, registration.nim);
    } catch (error) {
      console.error(error);
      return jsonResponse(500, { error: "Pemeriksaan profil gagal. Coba lagi nanti." });
    }
    if (existingProfile === "complete") return jsonResponse(200, { completed: true });
    return jsonResponse(409, { error: "Email sudah terverifikasi di Auth tetapi profil belum tersedia. Hubungi Admin." });
  }

  if (existingAuthUser) {
    const { error: deleteError } = await adminClient.auth.admin.deleteUser(existingAuthUser.id);
    if (deleteError) {
      console.error("Old unverified Auth user could not be removed:", deleteError.code || "unknown error");
      return jsonResponse(409, { error: "Akun lama belum terverifikasi dan perlu diperiksa Admin sebelum pendaftaran dapat dilanjutkan." });
    }
  }

  let existingProfile: string;
  try {
    existingProfile = await inspectExistingProfile(adminClient, registration.email, registration.nim);
  } catch (error) {
    console.error(error);
    return jsonResponse(500, { error: "Pemeriksaan profil gagal. Coba lagi nanti." });
  }
  if (existingProfile === "complete") return jsonResponse(200, { completed: true });
  if (existingProfile === "conflict") {
    return jsonResponse(409, { error: "Email atau NPM/NIP sudah digunakan oleh akun lain." });
  }

  const { data: created, error: createError } = await adminClient.auth.admin.createUser({
    email: registration.email,
    password,
    email_confirm: true,
    user_metadata: {
      name: registration.name,
      nim: registration.nim,
      program_study: registration.programStudy,
    },
  });
  if (createError || !created.user) {
    const message = createError?.message.toLowerCase() || "";
    if (message.includes("already been registered") || message.includes("already exists")) {
      try {
        const profileState = await inspectExistingProfile(adminClient, registration.email, registration.nim);
        if (profileState === "complete") return jsonResponse(200, { completed: true });
        if (profileState === "conflict") {
          return jsonResponse(409, { error: "Email atau NPM/NIP sudah digunakan oleh akun lain." });
        }
      } catch (error) {
        console.error(error);
        return jsonResponse(500, { error: "Pemeriksaan profil gagal. Coba lagi nanti." });
      }
      return jsonResponse(409, { error: "Email sudah memiliki akun Auth. Minta Admin memeriksa akun lama sebelum mencoba lagi." });
    }
    console.error("Verified account creation failed:", createError?.code || "No Auth user returned.");
    return jsonResponse(500, { error: "Akun terverifikasi gagal dibuat. Coba lagi atau hubungi Admin." });
  }

  let createdProfile: string;
  try {
    createdProfile = await inspectExistingProfile(adminClient, registration.email, registration.nim);
  } catch (error) {
    console.error(error);
    createdProfile = "none";
  }
  if (createdProfile !== "complete") {
    const { error: deleteError } = await adminClient.auth.admin.deleteUser(created.user.id);
    if (deleteError) {
      console.error("New Auth user without a profile could not be removed:", deleteError.code || "unknown error");
    }
    return jsonResponse(500, { error: "Profil akun gagal dibuat. Pastikan trigger Supabase profiles sudah diterapkan, lalu coba lagi." });
  }

  return jsonResponse(200, { completed: true });
});
