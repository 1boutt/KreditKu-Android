import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
function required(name: string): string { const v = Deno.env.get(name)?.trim(); if (!v) throw new Error("Konfigurasi server belum lengkap: " + name); return v; }
function b64(bytes: ArrayBuffer): string { return btoa(String.fromCharCode(...new Uint8Array(bytes))); }
function hex(bytes: ArrayBuffer): string { return Array.from(new Uint8Array(bytes)).map(v => v.toString(16).padStart(2, "0")).join(""); }
async function expectedSignature(clientId: string, secret: string, requestId: string, timestamp: string, rawBody: string): Promise<string> {
  const digest = b64(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(rawBody)));
  const component = "Client-Id:" + clientId + "\nRequest-Id:" + requestId + "\nRequest-Timestamp:" + timestamp + "\nRequest-Target:/functions/v1/doku-webhook\nDigest:" + digest;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return "HMACSHA256=" + b64(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(component)));
}
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0; for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    // Dukung Client ID BRN yang sebelumnya tersimpan dengan nama secret DOKU_MERCHANT_ID.\n    const clientId = (Deno.env.get("DOKU_CLIENT_ID") ?? Deno.env.get("DOKU_MERCHANT_ID") ?? "").trim();\n    if (!clientId) throw new Error("Konfigurasi server belum lengkap: DOKU_CLIENT_ID (atau DOKU_MERCHANT_ID)");
    const secret = required("DOKU_CLIENT_SECRET");
    const headerClient = req.headers.get("Client-Id") ?? "";
    const requestId = req.headers.get("Request-Id") ?? "";
    const timestamp = req.headers.get("Request-Timestamp") ?? "";
    const supplied = req.headers.get("Signature") ?? "";
    if (headerClient !== clientId || !requestId || !timestamp || !supplied) return json({ error: "Header notifikasi DOKU tidak lengkap." }, 401);
    const rawBody = await req.text();
    const expected = await expectedSignature(clientId, secret, requestId, timestamp, rawBody);
    if (!safeEqual(expected, supplied)) return json({ error: "Signature notifikasi DOKU tidak valid." }, 401);
    const body = JSON.parse(rawBody);
    const invoice = String(body?.order?.invoice_number ?? "");
    const status = String(body?.transaction?.status ?? "").toUpperCase();
    const paidAmount = Number(body?.order?.amount ?? NaN);
    if (!invoice) return json({ error: "Nomor invoice tidak ditemukan." }, 400);

    const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = keys ? JSON.parse(keys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ error: "Konfigurasi database server belum tersedia." }, 503);
    const admin = createClient(required("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });
    const { data: tx, error } = await admin.from("doku_payment_transactions").select("*").eq("merchant_order_id", invoice).maybeSingle();
    if (error || !tx) return json({ error: "Transaksi tidak ditemukan." }, 404);
    if (Math.round(paidAmount) !== Math.round(Number(tx.amount))) return json({ error: "Nominal notifikasi tidak cocok dengan tagihan." }, 400);

    if (status === "SUCCESS") {
      const { error: completeError } = await admin.rpc("complete_doku_payment", { p_transaction_id: tx.id, p_paid_at: body?.transaction?.date ?? new Date().toISOString() });
      if (completeError) {
        console.error("doku-webhook completion:", completeError.message);
        return json({ error: "Pembaruan pembayaran gagal; DOKU dapat mengirim ulang notifikasi." }, 500);
      }
    } else if (["EXPIRED", "CANCELLED"].includes(status)) {
      await admin.from("doku_payment_transactions").update({ status: status.toLowerCase(), failure_reason: "Status dari DOKU: " + status, updated_at: new Date().toISOString() }).eq("id", tx.id).eq("status", "pending");
    }
    await admin.from("doku_webhook_events").upsert({
      event_key: requestId + ":" + invoice + ":" + status,
      merchant_order_id: invoice,
      doku_transaction_id: String(body?.transaction?.original_request_id ?? ""),
      event_status: status,
      processed_at: new Date().toISOString(),
    }, { onConflict: "event_key", ignoreDuplicates: true });
    return json({ message: "Payment notification processed" });
  } catch (error) {
    console.error("doku-webhook:", error instanceof Error ? error.message : "unknown");
    return json({ error: error instanceof Error ? error.message : "Internal processing error" }, 500);
  }
});
