import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function normalizeStoredPhone(value: unknown): string | null {
  const digits = String(value ?? "").replace(/[^0-9]/g, "");
  if (!digits) return null;
  if (digits.startsWith("0")) return "+62" + digits.slice(1);
  if (digits.startsWith("62")) return "+" + digits;
  if (digits.startsWith("8")) return "+62" + digits;
  return "+" + digits;
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Metode tidak didukung." }, 405);
  try {
    const body = await req.json();
    const email = String(body.email ?? "").trim().toLowerCase();
    const password = String(body.password ?? "");
    const phone = String(body.phone_e164 ?? "").trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Format email tidak valid." }, 400);
    if (password.length < 6) return json({ error: "Password minimal 6 karakter." }, 400);
    if (!/^\+[1-9][0-9]{7,14}$/.test(phone)) return json({ error: "Nomor HP tidak valid." }, 400);

    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceKey) return json({ error: "Konfigurasi pendaftaran belum lengkap." }, 503);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: usersPage, error: listError } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
    if (listError) {
      console.error("gain-family-register listUsers failed", listError.message);
      return json({ error: "Tidak dapat memeriksa data pendaftaran. Coba kembali." }, 503);
    }
    const existingEmail = usersPage.users.some((user) => (user.email ?? "").toLowerCase() === email);
    if (existingEmail) {
      return json({ error: "Email sudah terdaftar. Silakan masuk dengan akun tersebut.", code: "email_exists" }, 409);
    }
    const existingPhone = usersPage.users.some((user) => user.phone === phone);
    if (existingPhone) {
      return json({ error: "Nomor HP sudah terdaftar. Gunakan nomor HP lain.", code: "phone_already_used" }, 409);
    }

    // Older accounts stored their contact number in public.profiles rather than auth.users.phone.
    const { data: profilePhones, error: profilePhoneError } = await admin
      .from("profiles")
      .select("phone")
      .not("phone", "is", null)
      .limit(1000);
    if (profilePhoneError) {
      console.error("gain-family-register profile phone lookup failed", profilePhoneError.message);
      return json({ error: "Tidak dapat memeriksa nomor HP. Coba kembali." }, 503);
    }
    const existingProfilePhone = (profilePhones ?? []).some(
      (row) => normalizeStoredPhone(row.phone) === phone,
    );
    if (existingProfilePhone) {
      return json({ error: "Nomor HP sudah terdaftar pada akun anggota lain.", code: "phone_already_used" }, 409);
    }

    const { data, error } = await admin.auth.admin.createUser({
      email, password, email_confirm: true,
      app_metadata: { application: "gain_family" },
      user_metadata: { phone_e164: phone, phone },
    });
    if (error) {
      const message = error.message.toLowerCase();
      if (message.includes("phone") || message.includes("users_phone_key") || message.includes("duplicate key") || message.includes("unique constraint")) {
        return json({ error: "Nomor HP sudah terdaftar. Gunakan nomor HP lain.", code: "phone_already_used" }, 409);
      }
      if (message.includes("already") || message.includes("exists") || message.includes("registered")) {
        return json({ error: "Email sudah terdaftar. Silakan masuk dengan akun tersebut.", code: "email_exists" }, 409);
      }
      console.error("gain-family-register createUser failed", error.message);
      return json({ error: "Pendaftaran gagal diproses. Periksa data dan coba kembali." }, 400);
    }
    if (!data.user) return json({ error: "Server tidak mengembalikan data akun." }, 500);
    return json({ ok: true }, 201);
  } catch (error) {
    console.error("gain-family-register", error);
    return json({ error: "Terjadi kesalahan saat pendaftaran." }, 500);
  }
});
