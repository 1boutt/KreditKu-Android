import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
function required(name: string): string { const value = Deno.env.get(name)?.trim(); if (!value) throw new Error("Konfigurasi server belum lengkap: " + name); return value; }
function b64(bytes: ArrayBuffer): string { return btoa(String.fromCharCode(...new Uint8Array(bytes))); }
function hex(bytes: ArrayBuffer): string { return Array.from(new Uint8Array(bytes)).map(v => v.toString(16).padStart(2, "0")).join(""); }
function randomId(): string { return crypto.randomUUID(); }
async function signature(clientId: string, secret: string, requestId: string, timestamp: string, body: string): Promise<string> {
  const digest = b64(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body)));
  const component = "Client-Id:" + clientId + "\nRequest-Id:" + requestId + "\nRequest-Timestamp:" + timestamp + "\nRequest-Target:/checkout/v1/payment\nDigest:" + digest;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return "HMACSHA256=" + b64(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(component)));
}
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let admin: any = null;
  let createdSubmissionId: string | null = null;
  try {
    const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (!jwt) return json({ error: "Silakan login kembali." }, 401);
    const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = keys ? JSON.parse(keys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ error: "Konfigurasi database server belum tersedia." }, 503);
    admin = createClient(required("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });
    const { data: authData, error: authError } = await admin.auth.getUser(jwt);
    if (authError || !authData.user) return json({ error: "Sesi login tidak valid. Silakan login kembali." }, 401);
    const user = authData.user;
    const input = await req.json();
    const transactionType = String(input.transaction_type ?? "");
    if (!["down_payment", "installment"].includes(transactionType)) return json({ error: "Jenis pembayaran tidak valid." }, 400);

    let applicationId = "";
    let amount = 0;
    let targetColumn = "";
    let targetId = "";
    let app: Record<string, unknown> | null = null;

    if (transactionType === "down_payment") {
      const requestedSubmissionId = String(input.down_payment_submission_id ?? "");
      const requestedApplicationId = String(input.application_id ?? "");
      if (requestedSubmissionId) {
        const { data: submission, error } = await admin.from("down_payment_submissions").select("id,application_id,customer_id,status,payment_method").eq("id", requestedSubmissionId).eq("customer_id", user.id).maybeSingle();
        if (error || !submission || !["pending_review", "pending"].includes(String(submission.status))) return json({ error: "Pengajuan pembayaran DP tidak valid atau sudah diproses." }, 400);
        targetId = String(submission.id);
        const { data: appData, error: appError } = await admin.from("credit_applications").select("id,customer_id,status,proposed_down_payment").eq("id", submission.application_id).eq("customer_id", user.id).maybeSingle();
        if (appError || !appData) return json({ error: "Pengajuan cicilan tidak ditemukan." }, 400);
        app = appData;
      } else {
        if (!requestedApplicationId) return json({ error: "Nomor pengajuan belum dikirim." }, 400);
        const { data: appData, error: appError } = await admin.from("credit_applications").select("id,customer_id,status,proposed_down_payment").eq("id", requestedApplicationId).eq("customer_id", user.id).maybeSingle();
        if (appError || !appData || appData.status !== "approved") return json({ error: "Pengajuan cicilan belum disetujui." }, 400);
        app = appData;
        const { data: contract } = await admin.from("credit_contracts").select("contract_status").eq("application_id", app.id).maybeSingle();
        if (!contract || !["signed", "legacy"].includes(String(contract.contract_status))) return json({ error: "Kontrak cicilan belum disetujui." }, 400);
        const { data: previous } = await admin.from("down_payment_submissions").select("id,application_id,customer_id,status,payment_method").eq("application_id", app.id).eq("customer_id", user.id).eq("status", "pending_review").eq("payment_method", "DOKU Checkout").order("created_at", { ascending: false }).limit(1).maybeSingle();
        if (previous) targetId = String(previous.id);
        else {
          const { data: created, error: createError } = await admin.from("down_payment_submissions").insert({ application_id: app.id, customer_id: user.id, payment_method: "DOKU Checkout", status: "pending_review" }).select("id").single();
          if (createError || !created) return json({ error: "Pengajuan pembayaran DP tidak dapat dibuat." }, 400);
          targetId = String(created.id);
          createdSubmissionId = targetId;
        }
      }
      if (!app || app.status !== "approved") return json({ error: "Pengajuan cicilan belum disetujui." }, 400);
      const { data: contract } = await admin.from("credit_contracts").select("contract_status").eq("application_id", app.id).maybeSingle();
      if (!contract || !["signed", "legacy"].includes(String(contract.contract_status))) return json({ error: "Kontrak cicilan belum disetujui." }, 400);
      applicationId = String(app.id);
      amount = Number(app.proposed_down_payment);
      targetColumn = "down_payment_submission_id";
    } else {
      targetId = String(input.installment_id ?? "");
      if (!targetId) return json({ error: "Data cicilan tidak ditemukan." }, 400);
      const { data, error } = await admin.from("installments").select("id,contract_id,amount_due,amount_paid,credit_contracts!inner(application_id,customer_id,contract_status)").eq("id", targetId).maybeSingle();
      const contract = data?.credit_contracts as Record<string, unknown> | undefined;
      if (error || !data || !contract || contract.customer_id !== user.id || !["signed", "legacy"].includes(String(contract.contract_status))) return json({ error: "Tagihan cicilan tidak valid." }, 400);
      amount = Number(data.amount_due) - Number(data.amount_paid ?? 0);
      applicationId = String(contract.application_id);
      targetColumn = "installment_id";
    }
    if (!Number.isSafeInteger(Math.round(amount)) || amount <= 0) return json({ error: "Nominal pembayaran tidak valid." }, 400);
    amount = Math.round(amount);

    const { data: existing } = await admin.from("doku_payment_transactions").select("*").eq(targetColumn, targetId).eq("status", "pending").gt("expires_at", new Date().toISOString()).order("created_at", { ascending: false }).limit(1).maybeSingle();
    if (existing?.payment_url) return json({ transaction: existing, reused: true });

    // DOKU menggunakan BRN-... sebagai Client ID. Dukung nama secret lama yang pernah disimpan sebagai DOKU_MERCHANT_ID.\n    const clientId = (Deno.env.get("DOKU_CLIENT_ID") ?? Deno.env.get("DOKU_MERCHANT_ID") ?? "").trim();\n    if (!clientId) throw new Error("Konfigurasi server belum lengkap: DOKU_CLIENT_ID (atau DOKU_MERCHANT_ID)");
    const clientSecret = required("DOKU_CLIENT_SECRET");
    const baseUrl = (Deno.env.get("DOKU_ENV") ?? "production").toLowerCase() === "production" ? "https://api.doku.com" : "https://api-sandbox.doku.com";
    const invoice = "KK" + Date.now().toString() + crypto.randomUUID().replaceAll("-", "").slice(0, 10);
    const requestId = randomId();
    const timestamp = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
    const expiryMinutes = 60;
    const meta = user.user_metadata ?? {};
    const fullName = String(meta.full_name ?? meta.name ?? user.email?.split("@")[0] ?? "Pelanggan KreditKu").slice(0, 255);
    const phone = String(meta.phone ?? meta.phone_number ?? "").replace(/[^0-9]/g, "").slice(0, 16);
    const body: Record<string, unknown> = {
      order: { amount, invoice_number: invoice, currency: "IDR", language: "ID", auto_redirect: false },
      payment: { payment_due_date: expiryMinutes },
      customer: { id: user.id, name: fullName, ...(user.email ? { email: user.email } : {}), ...(phone ? { phone: phone.startsWith("0") ? "62" + phone.slice(1) : phone } : {}) },
    };
    const rawBody = JSON.stringify(body);
    const sig = await signature(clientId, clientSecret, requestId, timestamp, rawBody);
    const response = await fetch(baseUrl + "/checkout/v1/payment", {
      method: "POST",
      headers: { "Content-Type": "application/json", "Client-Id": clientId, "Request-Id": requestId, "Request-Timestamp": timestamp, "Signature": sig },
      body: rawBody,
    });
    const result = await response.json().catch(() => ({}));
    const payment = result?.response?.payment ?? {};
    const paymentUrl = String(payment.url ?? "");
    if (!response.ok || !paymentUrl.startsWith("https://")) {
      const message = Array.isArray(result.message) ? result.message.join("; ") : String(result.message ?? result.error ?? "Respons Checkout DOKU tidak valid.");
      throw new Error("DOKU Checkout gagal dibuat (" + response.status + "): " + message);
    }
    const expiredDigits = String(payment.expired_date ?? "");
    const expiresAt = /^\\d{14}$/.test(expiredDigits)
      ? new Date(expiredDigits.slice(0, 4) + "-" + expiredDigits.slice(4, 6) + "-" + expiredDigits.slice(6, 8) + "T" + expiredDigits.slice(8, 10) + ":" + expiredDigits.slice(10, 12) + ":" + expiredDigits.slice(12, 14) + "+07:00").toISOString()
      : new Date(Date.now() + expiryMinutes * 60000).toISOString();

    const { data: transaction, error: insertError } = await admin.from("doku_payment_transactions").insert({
      customer_id: user.id, application_id: applicationId, transaction_type: transactionType,
      down_payment_submission_id: transactionType === "down_payment" ? targetId : null,
      installment_id: transactionType === "installment" ? targetId : null,
      merchant_order_id: invoice, doku_transaction_id: String(result?.response?.uuid ?? invoice),
      payment_channel: "DOKU_CHECKOUT", amount, status: "pending", payment_url: paymentUrl,
      payment_instructions: { invoice_number: invoice, checkout_url: paymentUrl, token_id: payment.token_id ?? null, payment_method_types: payment.payment_method_types ?? null },
      expires_at: expiresAt,
    }).select("*").single();
    if (insertError || !transaction) throw new Error("Checkout berhasil dibuat tetapi pencatatan transaksi KreditKu gagal. Hubungi Admin sebelum mencoba membayar ulang.");
    return json({ transaction, reused: false });
  } catch (error) {
    if (admin && createdSubmissionId) {
      try { await admin.from("down_payment_submissions").delete().eq("id", createdSubmissionId); } catch (_) {}
    }
    console.error("doku-create-payment:", error instanceof Error ? error.message : "unknown");
    return json({ error: error instanceof Error ? error.message : "Pembayaran belum dapat dibuat." }, 400);
  }
});
