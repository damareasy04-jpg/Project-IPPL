import { createClient } from "npm:@supabase/supabase-js@2";
import { encryptRegistrationToken } from "../_shared/registration-token.ts";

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
    return jsonResponse(400, { error: "Permintaan pendaftaran tidak valid." });
  }
  if (typeof parsedInput !== "object" || parsedInput === null || Array.isArray(parsedInput)) {
    return jsonResponse(400, { error: "Permintaan pendaftaran tidak valid." });
  }
  const input = parsedInput as {
    name?: unknown;
    nim?: unknown;
    email?: unknown;
    programStudy?: unknown;
  };

  const name = typeof input.name === "string" ? input.name.trim() : "";
  const nim = typeof input.nim === "string" ? input.nim.trim() : "";
  const email = typeof input.email === "string" ? input.email.trim().toLowerCase() : "";
  const programStudy = typeof input.programStudy === "string" ? input.programStudy.trim() : "";
  if (name.length < 2 || name.length > 120 || !/^[0-9]{8,20}$/.test(nim)
      || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      || programStudy.length > 120) {
    return jsonResponse(400, { error: "Nama, NPM/NIP, email, atau program studi tidak valid." });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendApiKey = Deno.env.get("RESEND_API_KEY");
  const resendFromEmail = Deno.env.get("RESEND_FROM_EMAIL");
  const registrationTokenSecret = Deno.env.get("REGISTRATION_TOKEN_SECRET");
  const registrationAppUrl = Deno.env.get("REGISTRATION_APP_URL");
  if (!supabaseUrl || !serviceRoleKey || !resendApiKey || !resendFromEmail
      || !registrationTokenSecret || !registrationAppUrl) {
    console.error("Email registration secrets are not fully configured.");
    return jsonResponse(500, { error: "Layanan pendaftaran email belum dikonfigurasi." });
  }

  let appUrl: URL;
  try {
    appUrl = new URL(registrationAppUrl);
  } catch {
    return jsonResponse(500, { error: "URL aplikasi untuk verifikasi email tidak valid." });
  }
  const origin = request.headers.get("origin");
  if (origin !== appUrl.origin) {
    return jsonResponse(403, { error: "Permintaan pendaftaran berasal dari alamat yang tidak diizinkan." });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const [nimLookup, emailLookup] = await Promise.all([
    adminClient.from("profiles").select("id").eq("nim", nim).maybeSingle(),
    adminClient.from("profiles").select("id").eq("email", email).maybeSingle(),
  ]);
  if (nimLookup.error || emailLookup.error) {
    console.error("Registration duplicate lookup failed:", nimLookup.error?.message || emailLookup.error?.message);
    return jsonResponse(500, { error: "Pemeriksaan akun gagal. Coba lagi nanti." });
  }
  if (nimLookup.data || emailLookup.data) {
    return jsonResponse(409, { error: "NPM/NIP atau email sudah terdaftar." });
  }

  let token: string;
  try {
    token = await encryptRegistrationToken({
      name,
      nim,
      email,
      programStudy,
      expiresAt: Date.now() + 30 * 60 * 1000,
    }, registrationTokenSecret);
  } catch (error) {
    console.error("Registration token creation failed:", error);
    return jsonResponse(500, { error: "Tautan verifikasi gagal disiapkan." });
  }

  appUrl.searchParams.set("complete_registration", token);
  appUrl.hash = "";
  const verificationUrl = appUrl.toString();
  const escapedUrl = verificationUrl.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
  let emailResponse: Response;
  try {
    emailResponse = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${resendApiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: resendFromEmail,
        to: [email],
        subject: "Verifikasi email pendaftaran KOMPAS Lab",
        text: `Buka tautan ini untuk memverifikasi email dan menyelesaikan pendaftaran: ${verificationUrl}\nTautan berlaku 30 menit. Jika Anda tidak mendaftar, abaikan email ini.`,
        html: `<p>Buka tautan berikut untuk memverifikasi email dan menyelesaikan pendaftaran KOMPAS Lab:</p><p><a href="${escapedUrl}">Verifikasi email</a></p><p>Tautan berlaku 30 menit. Jika Anda tidak mendaftar, abaikan email ini.</p>`,
      }),
    });
  } catch (error) {
    console.error("Resend request failed:", error);
    return jsonResponse(502, { error: "Email verifikasi gagal dikirim. Coba lagi nanti." });
  }

  if (!emailResponse.ok) {
    console.error("Resend rejected registration email:", emailResponse.status);
    return jsonResponse(502, { error: "Email verifikasi gagal dikirim. Periksa konfigurasi Resend." });
  }

  return jsonResponse(200, {
    sent: true,
    message: "Pendaftaran belum diterima dan akun belum dibuat. Jika alamat email benar-benar dapat menerima email, tautan verifikasi akan dikirim. Pendaftaran baru selesai setelah tautan dibuka dan kata sandi dibuat.",
  });
});
