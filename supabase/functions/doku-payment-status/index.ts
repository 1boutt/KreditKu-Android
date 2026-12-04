import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
function required(name: string): string { const v = Deno.env.get(name)?.trim(); if (!v) throw new Error("Konfigurasi server belum lengkap: " + name); return v; }
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\\s+/i, "");
    if (!jwt) return json({ error: "Silakan login kembali." }, 401);
    const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = keys ? JSON.parse(keys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ error: "Konfigurasi database server belum tersedia." }, 503);
    const admin = createClient(required("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });
    const { data: authData, error: authError } = await admin.auth.getUser(jwt);
    if (authError || !authData.user) return json({ error: "Sesi login tidak valid." }, 401);
    const { transaction_id } = await req.json();
    if (!transaction_id) return json({ error: "Nomor transaksi belum dikirim." }, 400);
    const { data: tx, error } = await admin.from("doku_payment_transactions").select("*").eq("id", transaction_id).eq("customer_id", authData.user.id).maybeSingle();
    if (error || !tx) return json({ error: "Transaksi tidak ditemukan." }, 404);
    if (tx.status === "pending" && tx.expires_at && new Date(tx.expires_at).getTime() <= Date.now()) {
      await admin.from("doku_payment_transactions").update({ status: "expired", updated_at: new Date().toISOString() }).eq("id", tx.id).eq("status", "pending");
      return json({ status: "expired" });
    }
    return json({ status: tx.status, transaction: tx });
  } catch (error) {
    console.error("doku-payment-status:", error instanceof Error ? error.message : "unknown");
    return json({ error: error instanceof Error ? error.message : "Status pembayaran belum dapat diperiksa." }, 400);
  }
});
