import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

function required(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new Error("Konfigurasi server belum lengkap: " + name);
  return value;
}
function pemBytes(pem: string): Uint8Array {
  const b64 = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(b64), c => c.charCodeAt(0));
}
function b64(bytes: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(bytes)));
}
function hex(bytes: ArrayBuffer): string {
  return Array.from(new Uint8Array(bytes)).map(v => v.toString(16).padStart(2, "0")).join("");
}
function timestamp(): string {
  return new Date().toISOString().replace(/\.\d{3}Z$/, "+00:00");
}
function externalId(): string {
  const random = Array.from(crypto.getRandomValues(new Uint8Array(10))).map(v => String(v % 10)).join("");
  return Date.now().toString() + random;
}
async function getToken(baseUrl: string, clientId: string, privatePem: string): Promise<string> {
  const ts = timestamp();
  const key = await crypto.subtle.importKey("pkcs8", pemBytes(privatePem), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(clientId + "|" + ts));
  const response = await fetch(baseUrl + "/authorization/v1/access-token/b2b", {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-CLIENT-KEY": clientId, "X-TIMESTAMP": ts, "X-SIGNATURE": b64(sig) },
    body: JSON.stringify({ grantType: "client_credentials" }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.accessToken) throw new Error("DOKU gagal memberikan token B2B (" + response.status + "): " + (data.responseMessage ?? "Periksa kredensial dan pendaftaran public key."));
  return data.accessToken as string;
}
async function signRequest(secret: string, method: string, path: string, token: string, body: unknown, ts: string): Promise<string> {
  const raw = JSON.stringify(body);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(raw));
  const stringToSign = method + ":" + path + ":" + token + ":" + hex(digest).toLowerCase() + ":" + ts;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-512" }, false, ["sign"]);
  return b64(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(stringToSign)));
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let adminClient: any = null;
  let createdSubmissionId: string | null = null;
  try {
    const auth = req.headers.get("Authorization") ?? "";
    const jwt = auth.replace(/^Bearer\s+/i, "");
    if (!jwt) return json({ error: "Silakan login kembali." }, 401);

    const secretKeysRaw = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = secretKeysRaw ? JSON.parse(secretKeysRaw).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return json({ error: "Konfigurasi database server belum tersedia." }, 503);
    const admin = createClient(required("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });
    adminClient = admin;
    const { data: userData, error: userError } = await admin.auth.getUser(jwt);
    if (userError || !userData.user) return json({ error: "Sesi login tidak valid. Silakan login kembali." }, 401);
    const userId = userData.user.id;
    // Fail before creating any DP submission if merchant credentials are not configured.
    required("DOKU_CLIENT_ID");
    required("DOKU_CLIENT_SECRET");
    required("DOKU_PRIVATE_KEY_PEM");
    required("DOKU_MERCHANT_ID");
    required("DOKU_TERMINAL_ID");
    required("DOKU_POSTAL_CODE");
    required("DOKU_FEE_TYPE");

    const input = await req.json();
    const transactionType = input.transaction_type;
    const channel = String(input.payment_channel ?? "QRIS").toUpperCase();
    if (!["down_payment", "installment"].includes(transactionType) || channel !== "QRIS") {
      return json({ error: "Jenis pembayaran atau kanal belum didukung." }, 400);
    }

    let applicationId = "";
    let target: Record<string, unknown>;
    let amount = 0;
    let targetColumn = "";
    let targetId = "";
    if (transactionType === "down_payment") {
      const requestedSubmissionId = String(input.down_payment_submission_id ?? "");
      const requestedApplicationId = String(input.application_id ?? "");
      let app: Record<string, unknown> | null = null;
      if (requestedSubmissionId) {
        const { data: submission, error } = await admin.from("down_payment_submissions").select("id,application_id,customer_id,status,payment_method").eq("id", requestedSubmissionId).eq("customer_id", userId).maybeSingle();
        if (error || !submission || submission.status !== "pending_review") return json({ error: "Pengajuan pembayaran DP tidak valid atau sudah diproses." }, 400);
        targetId = String(submission.id);
        const { data: appData, error: appError } = await admin.from("credit_applications").select("id,customer_id,status,proposed_down_payment").eq("id", submission.application_id).eq("customer_id", userId).maybeSingle();
        if (appError || !appData) return json({ error: "Pengajuan cicilan tidak ditemukan." }, 400);
        app = appData as Record<string, unknown>;
        target = submission as Record<string, unknown>;
      } else {
        if (!requestedApplicationId) return json({ error: "Nomor pengajuan belum dikirim." }, 400);
        const { data: appData, error: appError } = await admin.from("credit_applications").select("id,customer_id,status,proposed_down_payment").eq("id", requestedApplicationId).eq("customer_id", userId).maybeSingle();
        if (appError || !appData || appData.status !== "approved") return json({ error: "Pengajuan cicilan belum disetujui." }, 400);
        app = appData as Record<string, unknown>;
        const { data: contract } = await admin.from("credit_contracts").select("contract_status").eq("application_id", app.id).maybeSingle();
        if (!contract || !["signed", "legacy"].includes(contract.contract_status)) return json({ error: "Kontrak cicilan belum disetujui." }, 400);
        const { data: previous } = await admin.from("down_payment_submissions").select("id,application_id,customer_id,status,payment_method").eq("application_id", app.id).eq("customer_id", userId).eq("status", "pending_review").eq("payment_method", "DOKU QRIS").order("created_at", { ascending: false }).limit(1).maybeSingle();
        if (previous) {
          targetId = String(previous.id);
          target = previous as Record<string, unknown>;
        } else {
          const { data: created, error: createError } = await admin.from("down_payment_submissions").insert({ application_id: app.id, customer_id: userId, payment_method: "DOKU QRIS", status: "pending_review" }).select("id,application_id,customer_id,status,payment_method").single();
          if (createError || !created) return json({ error: "Pengajuan pembayaran DP tidak dapat dibuat." }, 400);
          targetId = String(created.id);
          createdSubmissionId = targetId;
          target = created as Record<string, unknown>;
        }
      }
      if (app.status !== "approved") return json({ error: "Pengajuan cicilan belum disetujui." }, 400);
      const { data: contract } = await admin.from("credit_contracts").select("contract_status").eq("application_id", app.id).maybeSingle();
      if (!contract || !["signed", "legacy"].includes(contract.contract_status)) return json({ error: "Kontrak cicilan belum disetujui." }, 400);
      applicationId = String(app.id);
      amount = Number(app.proposed_down_payment);
      targetColumn = "down_payment_submission_id";
    } else {
      targetId = String(input.installment_id ?? "");
      if (!targetId) return json({ error: "Data cicilan tidak ditemukan." }, 400);
      const { data, error } = await admin.from("installments").select("id,contract_id,amount_due,amount_paid,credit_contracts!inner(application_id,customer_id,contract_status)").eq("id", targetId).maybeSingle();
      const contract = data?.credit_contracts as Record<string, unknown> | undefined;
      if (error || !data || !contract || contract.customer_id !== userId || !["signed", "legacy"].includes(String(contract.contract_status))) return json({ error: "Tagihan cicilan tidak valid." }, 400);
      amount = Number(data.amount_due) - Number(data.amount_paid ?? 0);
      if (amount <= 0) return json({ error: "Cicilan ini sudah lunas." }, 400);
      applicationId = String(contract.application_id);
      targetColumn = "installment_id";
      target = data as Record<string, unknown>;
    }
    if (!Number.isFinite(amount) || amount <= 0) return json({ error: "Nominal pembayaran tidak valid." }, 400);

    const { data: existing } = await admin.from("doku_payment_transactions").select("*").eq(targetColumn, targetId).eq("status", "pending").gt("expires_at", new Date().toISOString()).order("created_at", { ascending: false }).limit(1).maybeSingle();
    if (existing?.payment_code) return json({ transaction: existing, reused: true });

    const clientId = required("DOKU_CLIENT_ID");
    const clientSecret = required("DOKU_CLIENT_SECRET");
    const privatePem = required("DOKU_PRIVATE_KEY_PEM");
    const merchantId = required("DOKU_MERCHANT_ID");
    const terminalId = required("DOKU_TERMINAL_ID");
    const baseUrl = (Deno.env.get("DOKU_ENV") ?? "sandbox").toLowerCase() === "production" ? "https://api.doku.com" : "https://api-sandbox.doku.com";
    const token = await getToken(baseUrl, clientId, privatePem);

    const orderId = "KK" + Date.now().toString() + Array.from(crypto.getRandomValues(new Uint8Array(5))).map(v => (v % 10).toString()).join("");
    const path = "/snap-adapter/b2b/v1.0/qr/qr-mpm-generate";
    const ts = timestamp();
    const expires = new Date(Date.now() + 15 * 60 * 1000).toISOString();
    const body = {
      partnerReferenceNo: orderId,
      amount: { value: amount.toFixed(2), currency: "IDR" },
      merchantId,
      terminalId,
      validityPeriod: expires,
      additionalInfo: {
        postalCode: required("DOKU_POSTAL_CODE"),
        feeType: required("DOKU_FEE_TYPE"),
      },
    };
    const signature = await signRequest(clientSecret, "POST", path, token, body, ts);
    const response = await fetch(baseUrl + path, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "Authorization": "Bearer " + token,
        "X-PARTNER-ID": clientId,
        "X-EXTERNAL-ID": externalId(),
        "X-TIMESTAMP": ts,
        "X-SIGNATURE": signature,
        "CHANNEL-ID": "H2H",
      },
      body: JSON.stringify(body),
    });
    const doku = await response.json().catch(() => ({}));
    if (!response.ok || !doku.qrContent || !String(doku.responseCode ?? "").startsWith("200")) {
      throw new Error("DOKU menolak pembuatan QRIS (" + response.status + "): " + (doku.responseMessage ?? "Respons tidak valid."));
    }

    const { data: transaction, error: insertError } = await admin.from("doku_payment_transactions").insert({
      customer_id: userId,
      application_id: applicationId,
      transaction_type: transactionType,
      down_payment_submission_id: transactionType === "down_payment" ? targetId : null,
      installment_id: transactionType === "installment" ? targetId : null,
      merchant_order_id: orderId,
      doku_transaction_id: String(doku.referenceNo ?? orderId),
      payment_channel: "QRIS",
      amount,
      status: "pending",
      payment_code: doku.qrContent,
      payment_instructions: { responseCode: doku.responseCode, responseMessage: doku.responseMessage, terminalId: doku.terminalId ?? terminalId },
      expires_at: expires,
    }).select("*").single();
    if (insertError || !transaction) throw new Error("QR berhasil dibuat tetapi pencatatan transaksi gagal. Hubungi Admin sebelum mencoba membayar ulang.");
    return json({ transaction, reused: false });
  } catch (error) {
    if (adminClient && createdSubmissionId) {
      try { await adminClient.from("down_payment_submissions").delete().eq("id", createdSubmissionId); } catch (_) {}
    }
    console.error("doku-create-payment:", error instanceof Error ? error.message : "unknown");
    return json({ error: error instanceof Error ? error.message : "Pembayaran belum dapat dibuat." }, 400);
  }
});
