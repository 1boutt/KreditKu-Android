import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const DEFAULT_CONFIG = {
  exness_web_signup_url: "https://one.toexness.com/boarding/sign-up/a/m4c9uf4b55?lng=id",
  exness_mobile_signup_url: "https://one.toexness.com/a/m4c9uf4b55?platform=mobile",
  exness_referral_code: "m4c9uf4b55",
  minimum_balance_band: 3,
  balance_refresh_hours: 6,
  market_symbol: "XAUUSD",
  chart_timeframes: ["M1", "M5", "M15", "M30", "H1", "H4", "D1"],
  chart_refresh_seconds: 20,
  feed_live_max_age_seconds: 90,
};

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
const hexBytes = (value: string) => {
  if (!/^[0-9a-fA-F]+$/.test(value) || value.length % 2) throw new Error("Invalid hex key");
  return new Uint8Array(value.match(/.{2}/g)!.map((v) => parseInt(v, 16)));
};
function pemBytes(value: string): Uint8Array {
  const body = value.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
}
async function partnershipKey(value: string): Promise<CryptoKey> {
  let pkcs8: Uint8Array;
  if (value.trim().startsWith("-----BEGIN PRIVATE KEY-----")) pkcs8 = pemBytes(value.trim());
  else {
    const raw = hexBytes(value.trim());
    if (raw.length !== 64) throw new Error("EXN_PARTNERSHIP_PRIVATE_KEY must be 128 hex chars or PKCS#8 PEM");
    const prefix = hexBytes("302e020100300506032b657004220420");
    pkcs8 = new Uint8Array(prefix.length + 32);
    pkcs8.set(prefix);
    pkcs8.set(raw.slice(0, 32), prefix.length);
  }
  return await crypto.subtle.importKey("pkcs8", pkcs8, { name: "Ed25519" }, false, ["sign"]);
}
function partnershipOrigin(value: string): string {
  const raw = value.includes("://") ? value : "https://" + value;
  const url = new URL(raw);
  if (url.protocol !== "https:" || url.username || url.password || url.pathname !== "/" || url.search || url.hash) {
    throw new Error("EXN_PARTNERSHIP_API_HOST must be an HTTPS origin");
  }
  return url.origin;
}
async function partnershipRequest(host: string, method: string, path: string, body: unknown, apiKey: string, key: CryptoKey) {
  const raw = body === undefined ? new Uint8Array() : new TextEncoder().encode(JSON.stringify(body));
  const timestamp = Date.now();
  const payload = new TextEncoder().encode(JSON.stringify({
    api_key: apiKey, idempotency_key: "", timestamp, sign_version: 1,
    method: method.toUpperCase(), path,
    body_hash: b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", raw))),
  }));
  const headers = {
    "Accept": "application/json", "Content-Type": "application/json",
    "User-Agent": "GainFamilySignals/1.0",
    "EXN-API-KEY": apiKey, "EXN-IDEMPOTENCY-KEY": "",
    "EXN-TIMESTAMP": String(timestamp), "EXN-SIGN-VERSION": "1",
    "EXN-DATA": b64url(payload),
    "EXN-SIGN": b64url(new Uint8Array(await crypto.subtle.sign("Ed25519", key, payload))),
  };
  for (let attempt = 0; attempt < 2; attempt++) {
    const response = await fetch(host + path, {
      method: method.toUpperCase(), headers, body: raw.length ? raw : undefined,
      redirect: "error", signal: AbortSignal.timeout(12000),
    });
    if (response.ok) return await response.json();
    if (![429, 500, 502, 503, 504].includes(response.status) || attempt === 1) {
      throw new Error("Exness Partnership API HTTP " + response.status);
    }
    await new Promise((resolve) => setTimeout(resolve, 800 * (attempt + 1)));
  }
  throw new Error("Exness Partnership API unavailable");
}
async function getPartnershipClient() {
  const apiKey = Deno.env.get("EXN_PARTNERSHIP_API_KEY");
  const privateKey = Deno.env.get("EXN_PARTNERSHIP_PRIVATE_KEY");
  const host = Deno.env.get("EXN_PARTNERSHIP_API_HOST");
  if (!apiKey || !privateKey || !host) throw new Error("Supabase Secrets EXN_PARTNERSHIP_API_KEY, EXN_PARTNERSHIP_PRIVATE_KEY, and EXN_PARTNERSHIP_API_HOST are required");
  return { apiKey, key: await partnershipKey(privateKey), host: partnershipOrigin(host) };
}
async function verifyAffiliation(email: string) {
  const p = await getPartnershipClient();
  const affiliation = await partnershipRequest(p.host, "POST", "/v1/partnership/affiliation", { email }, p.apiKey, p.key);
  if (!affiliation || affiliation.affiliation !== true) {
    return { affiliated: false, balance_band: null, equity_band: null, account_id: null, client_uid: null, report_checked_at: null };
  }
  const uid = typeof affiliation.client_uid === "string" ? affiliation.client_uid.trim() : "";
  const accounts = Array.isArray(affiliation.accounts) ? affiliation.accounts : [];
  if (!uid) return {
    affiliated: true, report_pending: true, balance_band: null, equity_band: null,
    account_id: accounts[0] == null ? null : String(accounts[0]), client_uid: null, report_checked_at: null,
  };
  const query = new URLSearchParams({ short_client_uid: uid, limit: "1000", offset: "0" });
  const report = await partnershipRequest(p.host, "GET", "/v1/partnership/reports/clients?" + query.toString(), undefined, p.apiKey, p.key);
  const rows = Array.isArray(report?.data) ? report.data : [];
  const row = rows.find((item: unknown) => item && typeof item === "object") as Record<string, unknown> | undefined;
  if (!row) return {
    affiliated: true, report_pending: true, balance_band: null, equity_band: null,
    account_id: accounts[0] == null ? null : String(accounts[0]), client_uid: uid,
    report_checked_at: new Date().toISOString(),
  };
  const band = Number.isInteger(Number(row.client_balance)) ? Number(row.client_balance) : null;
  const equity = Number.isInteger(Number(row.client_equity)) ? Number(row.client_equity) : null;
  return {
    affiliated: true, report_pending: band === null, balance_band: band, equity_band: equity,
    account_id: accounts[0] == null ? null : String(accounts[0]), client_uid: uid,
    client_status: row.client_status, kyc_passed: row.kyc_passed,
    ftd_received: row.ftd_received, ftt_made: row.ftt_made,
    report_checked_at: new Date().toISOString(),
  };
}
async function refreshMemberBalance(member: Record<string, unknown>, db: any, config: Record<string, unknown>) {
  if (member.ib_verified !== true || typeof member.exness_client_uid !== "string" || !member.exness_client_uid) return member;
  const checkedAt = member.exness_report_checked_at ? new Date(String(member.exness_report_checked_at)).getTime() : 0;
  const interval = Math.max(1, Number(config.balance_refresh_hours) || 6) * 3600000;
  if (Date.now() - checkedAt < interval) return member;
  const p = await getPartnershipClient();
  const params = new URLSearchParams({ short_client_uid: member.exness_client_uid, limit: "1000", offset: "0" });
  const report = await partnershipRequest(p.host, "GET", "/v1/partnership/reports/clients?" + params.toString(), undefined, p.apiKey, p.key);
  const rows = Array.isArray(report?.data) ? report.data : [];
  const row = rows.find((item: unknown) => item && typeof item === "object") as Record<string, unknown> | undefined;
  if (!row) return member;
  const rawBand = Number(row.client_balance), rawEquity = Number(row.client_equity);
  const band = Number.isInteger(rawBand) && rawBand >= 1 && rawBand <= 6 ? rawBand : null;
  const equity = Number.isInteger(rawEquity) && rawEquity >= 1 && rawEquity <= 6 ? rawEquity : null;
  const status = band !== null && band >= Number(config.minimum_balance_band ?? 3) ? "verified" :
    band !== null ? "below_threshold" : "pending_report";
  const patch = {
    exness_balance_band: band, exness_equity_band: equity,
    exness_report_checked_at: new Date().toISOString(),
    exness_verification_status: status,
    exness_kyc_passed: row.kyc_passed ?? member.exness_kyc_passed,
    exness_ftd_received: row.ftd_received ?? member.exness_ftd_received,
    exness_ftt_made: row.ftt_made ?? member.exness_ftt_made,
    balance_usd: null, balance_checked_at: new Date().toISOString(), updated_at: new Date().toISOString(),
  };
  const { data, error } = await db.from("member_access").update(patch).eq("user_id", member.user_id).select("*").single();
  if (error) throw error;
  return data as Record<string, unknown>;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
    status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
  try {
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
    if (!token) return json({ error: "Sesi login diperlukan." }, 401);
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) return json({ error: "Konfigurasi server belum lengkap." }, 503);
    const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await admin.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Sesi tidak valid." }, 401);
    const user = authData.user;
    const db = admin.schema("gain_family");
    const { data: cfgRow } = await db.from("app_config").select("config").eq("config_key", "main").maybeSingle();
    const config = { ...DEFAULT_CONFIG, ...((cfgRow?.config && typeof cfgRow.config === "object") ? cfgRow.config : {}) } as Record<string, unknown>;
    const { data: existing, error: readError } = await db.from("member_access").select("*").eq("user_id", user.id).maybeSingle();
    if (readError) throw readError;
    let member = existing as Record<string, unknown> | null;
    if (!member) {
      const started = new Date(), ends = new Date(started.getTime() + 7 * 86400000);
      const { data, error } = await db.from("member_access").insert({
        user_id: user.id, trial_started_at: started.toISOString(), trial_ends_at: ends.toISOString(), access_state: "trial",
      }).select("*").single();
      if (error) throw error;
      member = data as Record<string, unknown>;
    }

    if (req.method === "POST") {
      const body = await req.json().catch(() => ({}));
      if (body?.action !== "verify_exness" || body?.consent !== true) return json({ error: "Permintaan verifikasi tidak valid atau persetujuan belum diberikan." }, 400);
      const email = String(body?.email ?? "").trim().toLowerCase();
      if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Masukkan email akun Exness yang valid." }, 400);
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email));
      const hash = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
      if (member.exness_verified_email_hash && member.exness_verified_email_hash !== hash) return json({ error: "Email Exness sudah terkunci setelah verifikasi IB berhasil." }, 409);
      if (member.exness_email && member.exness_email !== email) return json({ error: "Email Exness sudah terkunci setelah verifikasi IB berhasil." }, 409);
      const verification = await verifyAffiliation(email);
      if (verification.affiliated !== true) {
        const { error } = await db.from("member_access").update({
          ib_verified: false, exness_client_uid: null, exness_account_id: null,
          exness_balance_band: null, exness_equity_band: null, exness_report_checked_at: null,
          exness_verification_status: "not_affiliated", balance_usd: null, balance_checked_at: null,
          updated_at: new Date().toISOString(),
        }).eq("user_id", user.id);
        if (error) throw error;
        return json({ verification: { status: "not_affiliated", message: "Email ini belum terdeteksi berada di bawah IB Gain Family. Jika akun lama, ajukan perpindahan IB melalui Exness Support." } });
      }
      const band = Number.isInteger(verification.balance_band) ? verification.balance_band : null;
      const equityBand = Number.isInteger(verification.equity_band) ? verification.equity_band : null;
      const checkedAt = verification.report_checked_at ?? null;
      const minimumBand = Number(config.minimum_balance_band ?? 3);
      const status = band !== null && band >= minimumBand && band <= 6 ? "verified" :
        band !== null && band >= 1 ? "below_threshold" : "pending_report";
      const patch = {
        ib_verified: true, exness_email: email, exness_verified_email_hash: hash,
        exness_client_uid: verification.client_uid ?? member.exness_client_uid,
        exness_account_id: verification.account_id ?? member.exness_account_id,
        exness_balance_band: band, exness_equity_band: equityBand,
        exness_report_checked_at: checkedAt, exness_verification_status: status,
        exness_kyc_passed: verification.kyc_passed ?? member.exness_kyc_passed,
        exness_ftd_received: verification.ftd_received ?? member.exness_ftd_received,
        exness_ftt_made: verification.ftt_made ?? member.exness_ftt_made,
        balance_usd: null, balance_checked_at: checkedAt, updated_at: new Date().toISOString(),
      };
      const { error } = await db.from("member_access").update(patch).eq("user_id", user.id);
      if (error) throw error;
      const message = status === "verified" ? "Afiliasi Gain Family terkonfirmasi dan rentang saldo memenuhi syarat akses tanpa batas." :
        status === "below_threshold" ? "Afiliasi Gain Family terkonfirmasi, tetapi rentang saldo belum mencapai batas minimum." :
        "Afiliasi Gain Family terkonfirmasi. Laporan saldo Exness masih menunggu.";
      return json({ verification: { status, message, balance_band: band, report_checked_at: checkedAt } });
    }

    if (req.method !== "GET") return json({ error: "Metode tidak didukung." }, 405);
    try { member = await refreshMemberBalance(member, db, config); }
    catch (error) { console.error("Partnership balance refresh failed:", error instanceof Error ? error.message : "unknown"); }
    const now = new Date();
    const band = Number(member.exness_balance_band);
    const unlimitedEligible = member.ib_verified === true && Number.isInteger(band) && band >= Number(config.minimum_balance_band ?? 3) && band <= 6;
    const trialActive = member.trial_ends_at != null && new Date(String(member.trial_ends_at)) > now;
    const allowed = member.access_state !== "blocked" && (unlimitedEligible || trialActive);
    let nextState = "ib_required";
    if (member.access_state === "blocked") nextState = "blocked";
    else if (unlimitedEligible) nextState = "active";
    else if (trialActive) nextState = "trial";
    else if (member.ib_verified === true) nextState = "balance_required";
    else if (member.trial_ends_at != null) nextState = "expired";
    if (member.access_state !== nextState) {
      const { data, error } = await db.from("member_access").update({ access_state: nextState, updated_at: now.toISOString() })
        .eq("user_id", user.id).select("*").single();
      if (error) throw error;
      member = data as Record<string, unknown>;
    }
    let signals: unknown[] = [], history: unknown[] = [];
    let performance = { total: 0, total_tp: 0, total_sl: 0, profit_pips: 0, profit_percent: 0 };
    if (allowed) {
      const [activeResult, historyResult, allResult] = await Promise.all([
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at,updated_at,exit_price,exit_reason,tp1_hit,tp2_hit,tp3_hit,rationale_internal").eq("strategy_code", "GFC_V1").in("status", ["active", "tp1", "tp2", "tp3"]).order("generated_at", { ascending: false }).limit(50),
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at,exit_price,exit_reason,tp1_hit,tp2_hit,tp3_hit,rationale_internal").eq("strategy_code", "GFC_V1").in("status", ["sl", "closed", "cancelled", "tp1", "tp2", "tp3"]).order("generated_at", { ascending: false }).limit(300),
        db.from("signals").select("status,tp1_hit,tp2_hit,tp3_hit,rationale_internal").eq("strategy_code", "GFC_V1").limit(5000),
      ]);
      if (activeResult.error) throw activeResult.error;
      if (historyResult.error) throw historyResult.error;
      if (allResult.error) throw allResult.error;
      signals = (activeResult.data ?? []).map((row: any) => ({ ...row, is_historical: false, strategy_name: "GFC (Gain Family Candle)" }));
      history = (historyResult.data ?? []).map((row: any) => ({ ...row, is_historical: row.rationale_internal?.is_historical === true, strategy_name: "GFC (Gain Family Candle)", outcome: row.exit_reason ?? row.status }));
      const all = allResult.data ?? [];
      const pips = all.reduce((sum: number, row: any) => sum + Number(row.rationale_internal?.realized_pips ?? 0), 0);
      const pct = all.reduce((sum: number, row: any) => sum + Number(row.rationale_internal?.realized_percent ?? 0), 0);
      performance = { total: all.length, total_tp: all.filter((r: any) => r.tp1_hit === true || r.tp2_hit === true || r.tp3_hit === true || ["tp1","tp2","tp3"].includes(r.status)).length, total_sl: all.filter((r: any) => r.status === "sl").length, profit_pips: Number(pips.toFixed(1)), profit_percent: Number(pct.toFixed(4)) };
    }
    const { data: worker } = await db.from("worker_status").select("connection_state,last_tick_at,last_candle_at,updated_at,last_mid,last_bid,last_ask")
      .eq("worker_name", "exness-xauusd").maybeSingle();
    return json({
      user: { id: user.id, email: user.email },
      member: {
        access_state: member.access_state, ib_verified: member.ib_verified, exness_email: member.exness_email,
        exness_email_locked: Boolean(member.exness_email && member.exness_verified_email_hash),
        exness_verification_status: member.exness_verification_status, exness_balance_band: member.exness_balance_band,
        exness_equity_band: member.exness_equity_band, exness_report_checked_at: member.exness_report_checked_at,
        balance_usd: null, trial_ends_at: member.trial_ends_at, subscription_expires_at: member.subscription_expires_at,
      },
      access_allowed: allowed, signals, history, performance, worker: worker ?? { connection_state: "not_configured" }, config,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "unknown";
    console.error("gain-family-api", message);
    if (message.includes("Supabase Secrets EXN_PARTNERSHIP")) {
      return json({ error: "Konfigurasi Exness Partnership belum lengkap di Supabase Secrets." }, 503);
    }
    if (message.includes("Exness Partnership API HTTP") || message.includes("Exness Partnership API unavailable")) {
      return json({ error: "Layanan pemeriksaan afiliasi Exness sedang tidak tersedia. Coba kembali nanti." }, 502);
    }
    return json({ error: "Terjadi kesalahan pada server Gain Family." }, 500);
  }
});