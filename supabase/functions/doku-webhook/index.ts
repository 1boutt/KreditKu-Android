import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
function hex(bytes: ArrayBuffer): string { return Array.from(new Uint8Array(bytes)).map(v => v.toString(16).padStart(2, "0")).join(""); }
function decodeB64(value: string): Uint8Array { return Uint8Array.from(atob(value), c => c.charCodeAt(0)); }
function safeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}
async function expectedSignature(secret: string, token: string, timestamp: string, rawBody: string): Promise<Uint8Array> {
  const parsed = JSON.parse(rawBody);
  const minified = JSON.stringify(parsed);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(minified));
  const stringToSign = "POST:/functions/v1/doku-webhook:" + token + ":" + hex(digest).toLowerCase() + ":" + timestamp;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-512" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(stringToSign)));
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ responseCode: "4055600", responseMessage: "Method not allowed" }, 405);
  try {
    const clientId = Deno.env.get("DOKU_CLIENT_ID")?.trim();
    const clientSecret = Deno.env.get("DOKU_CLIENT_SECRET")?.trim();
    if (!clientId || !clientSecret) return json({ responseCode: "5005600", responseMessage: "Merchant configuration unavailable" }, 503);
    const partnerId = req.headers.get("X-PARTNER-ID") ?? "";
    const timestamp = req.headers.get("X-TIMESTAMP") ?? "";
    const signature = req.headers.get("X-SIGNATURE") ?? "";
    const externalId = req.headers.get("X-EXTERNAL-ID") ?? "";
    const authorization = req.headers.get("Authorization") ?? "";
    const token = authorization.replace(/^Bearer\s+/i, "");
    if (partnerId !== clientId || !timestamp || !signature || !externalId || !token) {
      return json({ responseCode: "4015600", responseMessage: "Invalid notification headers" }, 401);
    }
    const rawBody = await req.text();
    const expected = await expectedSignature(clientSecret, token, timestamp, rawBody);
    let supplied: Uint8Array;
    try { supplied = decodeB64(signature); } catch { return json({ responseCode: "4015600", responseMessage: "Invalid signature" }, 401); }
    if (!safeEqual(expected, supplied)) return json({ responseCode: "4015600", responseMessage: "Invalid signature" }, 401);

    const body = JSON.parse(rawBody);
    const orderId = String(body.originalPartnerReferenceNo ?? body.partnerReferenceNo ?? "");
    const status = String(body.latestTransactionStatus ?? "");
    if (!orderId) return json({ responseCode: "4005600", responseMessage: "Transaction reference missing" }, 400);

    const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = secretKeys ? JSON.parse(secretKeys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ responseCode: "5005600", responseMessage: "Database configuration unavailable" }, 503);
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
    const { data: tx, error } = await admin.from("doku_payment_transactions").select("*").eq("merchant_order_id", orderId).maybeSingle();
    if (error || !tx) return json({ responseCode: "4045600", responseMessage: "Transaction not found" }, 404);

    const paidValue = Number(body.amount?.value ?? body.paidAmount?.value ?? NaN);
    if (status === "00") {
      if (!Number.isFinite(paidValue) || Math.abs(paidValue - Number(tx.amount)) > 0.009) {
        return json({ responseCode: "4005600", responseMessage: "Payment amount mismatch" }, 400);
      }
      const { error: completeError } = await admin.rpc("complete_doku_payment", {
        p_transaction_id: tx.id,
        p_paid_at: body.paidTime ?? body.transactionDate ?? new Date().toISOString(),
      });
      if (completeError) {
        console.error("doku-webhook completion:", completeError.message);
        return json({ responseCode: "5005600", responseMessage: "Payment update failed; please retry" }, 500);
      }
    } else if (status === "03" || status === "06") {
      await admin.from("doku_payment_transactions").update({ status: "failed", failure_reason: String(body.transactionStatusDesc ?? "DOKU payment failed"), updated_at: new Date().toISOString() }).eq("id", tx.id).eq("status", "pending");
    }

    const eventKey = externalId + ":" + orderId + ":" + status;
    await admin.from("doku_webhook_events").upsert({
      event_key: eventKey,
      merchant_order_id: orderId,
      doku_transaction_id: String(body.originalReferenceNo ?? ""),
      event_status: status,
      processed_at: new Date().toISOString(),
    }, { onConflict: "event_key", ignoreDuplicates: true });

    return json({ responseCode: "2005600", responseMessage: "Request has been processed successfully" });
  } catch (error) {
    console.error("doku-webhook:", error instanceof Error ? error.message : "unknown");
    return json({ responseCode: "5005600", responseMessage: "Internal processing error" }, 500);
  }
});
