import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
function required(name: string): string { const v = Deno.env.get(name)?.trim(); if (!v) throw new Error("Konfigurasi server belum lengkap: " + name); return v; }
function pemBytes(pem: string): Uint8Array { const b = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, ""); return Uint8Array.from(atob(b), c => c.charCodeAt(0)); }
function b64(bytes: ArrayBuffer): string { return btoa(String.fromCharCode(...new Uint8Array(bytes))); }
function hex(bytes: ArrayBuffer): string { return Array.from(new Uint8Array(bytes)).map(v => v.toString(16).padStart(2, "0")).join(""); }
function timestamp(): string { return new Date().toISOString().replace(/\.\d{3}Z$/, "+00:00"); }
function externalId(): string { return Date.now().toString() + Array.from(crypto.getRandomValues(new Uint8Array(10))).map(v => String(v % 10)).join(""); }
async function getToken(base: string, clientId: string, privatePem: string): Promise<string> {
  const ts = timestamp();
  const key = await crypto.subtle.importKey("pkcs8", pemBytes(privatePem), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = b64(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(clientId + "|" + ts)));
  const res = await fetch(base + "/authorization/v1/access-token/b2b", { method: "POST", headers: { "Content-Type": "application/json", "X-CLIENT-KEY": clientId, "X-TIMESTAMP": ts, "X-SIGNATURE": signature }, body: JSON.stringify({ grantType: "client_credentials" }) });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.accessToken) throw new Error("Autentikasi DOKU gagal: " + (data.responseMessage ?? res.status));
  return data.accessToken;
}
async function sign(secret: string, path: string, token: string, body: unknown, ts: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(body)));
  const text = "POST:" + path + ":" + token + ":" + hex(digest).toLowerCase() + ":" + ts;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-512" }, false, ["sign"]);
  return b64(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(text)));
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (!jwt) return json({ error: "Silakan login kembali." }, 401);
    const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = keys ? JSON.parse(keys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ error: "Konfigurasi database server belum tersedia." }, 503);
    const admin = createClient(required("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });
    const { data: authData, error: authError } = await admin.auth.getUser(jwt);
    if (authError || !authData.user) return json({ error: "Sesi login tidak valid." }, 401);

    const { transaction_id } = await req.json();
    if (!transaction_id) return json({ error: "Nomor transaksi belum dikirim." }, 400);
    const { data: tx, error: txError } = await admin.from("doku_payment_transactions").select("*").eq("id", transaction_id).eq("customer_id", authData.user.id).maybeSingle();
    if (txError || !tx) return json({ error: "Transaksi tidak ditemukan." }, 404);
    if (tx.status === "paid") return json({ status: "paid", transaction: tx });
    if (tx.status !== "pending") return json({ status: tx.status, transaction: tx });
    if (tx.expires_at && new Date(tx.expires_at).getTime() <= Date.now()) {
      await admin.from("doku_payment_transactions").update({ status: "expired", updated_at: new Date().toISOString() }).eq("id", tx.id).eq("status", "pending");
      return json({ status: "expired" });
    }

    const clientId = required("DOKU_CLIENT_ID");
    const clientSecret = required("DOKU_CLIENT_SECRET");
    const privatePem = required("DOKU_PRIVATE_KEY_PEM");
    const merchantId = required("DOKU_MERCHANT_ID");
    const base = (Deno.env.get("DOKU_ENV") ?? "sandbox").toLowerCase() === "production" ? "https://api.doku.com" : "https://api-sandbox.doku.com";
    const token = await getToken(base, clientId, privatePem);
    const path = "/snap-adapter/b2b/v1.0/qr/qr-mpm-query";
    const body = {
      originalReferenceNo: tx.doku_transaction_id ?? tx.merchant_order_id,
      originalPartnerReferenceNo: tx.merchant_order_id,
      merchantId,
      serviceCode: "47",
    };
    const ts = timestamp();
    const signature = await sign(clientSecret, path, token, body, ts);
    const response = await fetch(base + path, {
      method: "POST",
      headers: {
        "Content-Type": "application/json", "Accept": "application/json",
        "Authorization": "Bearer " + token, "X-PARTNER-ID": clientId,
        "X-EXTERNAL-ID": externalId(), "X-TIMESTAMP": ts,
        "X-SIGNATURE": signature, "CHANNEL-ID": "H2H",
      },
      body: JSON.stringify(body),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok || !String(result.responseCode ?? "").startsWith("200")) {
      throw new Error("DOKU belum dapat memeriksa status (" + response.status + "): " + (result.responseMessage ?? "Coba lagi."));
    }
    if (String(result.latestTransactionStatus ?? "") === "00") {
      const { error: completeError } = await admin.rpc("complete_doku_payment", {
        p_transaction_id: tx.id,
        p_paid_at: result.paidTime ?? new Date().toISOString(),
      });
      if (completeError) throw new Error("Pembayaran terdeteksi berhasil, tetapi pembaruan catatan KreditKu perlu diperiksa Admin.");
      const { data: updated } = await admin.from("doku_payment_transactions").select("*").eq("id", tx.id).single();
      return json({ status: "paid", transaction: updated, doku_status: result.transactionStatusDesc ?? "Success" });
    }
    return json({ status: "pending", transaction: tx, doku_status: result.transactionStatusDesc ?? "Menunggu pembayaran" });
  } catch (error) {
    console.error("doku-payment-status:", error instanceof Error ? error.message : "unknown");
    return json({ error: error instanceof Error ? error.message : "Status pembayaran belum dapat diperiksa." }, 400);
  }
});
