import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const WORKER_URL = "https://mitra-sidofastku-production.up.railway.app";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
    status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Sesi login diperlukan." }, 401);
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) return json({ error: "Konfigurasi server belum lengkap." }, 503);
    const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await admin.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Sesi tidak valid." }, 401);
    const user = authData.user;
    const db = admin.schema("gain_family");
    const { data: existing, error: readError } = await db.from("member_access").select("*").eq("user_id", user.id).maybeSingle();
    if (readError) throw readError;
    let member = existing;
    if (!member) {
      const started = new Date();
      const ends = new Date(started.getTime() + 7 * 86400000);
      const { data, error } = await db.from("member_access").insert({
        user_id: user.id, trial_started_at: started.toISOString(), trial_ends_at: ends.toISOString(), access_state: "trial",
      }).select("*").single();
      if (error) throw error;
      member = data;
    }

    if (req.method === "POST") {
      const body = await req.json().catch(() => ({}));
      if (body?.action !== "verify_exness" || body?.consent !== true) return json({ error: "Permintaan verifikasi tidak valid atau persetujuan belum diberikan." }, 400);
      const email = String(body?.email ?? "").trim().toLowerCase();
      if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Masukkan email akun Exness yang valid." }, 400);
      const submittedDigest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email));
      const submittedHash = Array.from(new Uint8Array(submittedDigest)).map((b) => b.toString(16).padStart(2, "0")).join("");
      if (member.exness_verified_email_hash && member.exness_verified_email_hash !== submittedHash) {
        return json({ error: "Email Exness sudah terkunci setelah verifikasi IB berhasil." }, 409);
      }
      if (member.exness_email && member.exness_email !== email) {
        return json({ error: "Email Exness sudah terkunci setelah verifikasi IB berhasil." }, 409);
      }

      const workerResponse = await fetch(WORKER_URL + "/partnership/verify", {
        method: "POST", headers: { "Authorization": "Bearer " + token, "Content-Type": "application/json" },
        body: JSON.stringify({ email }), signal: AbortSignal.timeout(20000),
      });
      if (!workerResponse.ok) return json({
        error: workerResponse.status === 401 ? "Sesi verifikasi tidak valid. Silakan masuk ulang." :
          workerResponse.status >= 502 ? "Layanan Exness Partnership sedang tidak tersedia. Coba lagi nanti." :
          "Verifikasi akun Exness gagal diproses.",
      }, workerResponse.status === 401 ? 401 : 502);
      const verification = await workerResponse.json();
      if (verification?.affiliated !== true) {
        const { error } = await db.from("member_access").update({
          ib_verified: false,
          exness_client_uid: null,
          exness_account_id: null,
          exness_balance_band: null,
          exness_equity_band: null,
          exness_report_checked_at: null,
          exness_verification_status: "not_affiliated",
          balance_usd: null,
          balance_checked_at: null,
          updated_at: new Date().toISOString(),
        }).eq("user_id", user.id);
        if (error) throw error;
        return json({ verification: {
          status: "not_affiliated",
          message: "Email ini belum terdeteksi berada di bawah IB Gain Family. Jika akun lama, ajukan perpindahan IB melalui Exness Support.",
        }});
      }

      const band = Number.isInteger(verification.balance_band) ? verification.balance_band : null;
      const equityBand = Number.isInteger(verification.equity_band) ? verification.equity_band : null;
      const checkedAt = verification.report_checked_at ?? null;
      const status = band !== null && band >= 3 && band <= 6 ? "verified" :
        band !== null && band >= 1 && band <= 2 ? "below_threshold" : "pending_report";
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email));
      const hash = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
      const update = {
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
      const { error } = await db.from("member_access").update(update).eq("user_id", user.id);
      if (error) throw error;
      const message = status === "verified"
        ? "Afiliasi Gain Family terkonfirmasi dan rentang saldo memenuhi syarat akses tanpa batas."
        : status === "below_threshold"
          ? "Afiliasi Gain Family terkonfirmasi, tetapi rentang saldo belum mencapai USD 50."
          : "Afiliasi Gain Family terkonfirmasi. Laporan saldo Exness masih menunggu.";
      return json({ verification: { status, message, balance_band: band, report_checked_at: checkedAt } });
    }

    if (req.method !== "GET") return json({ error: "Metode tidak didukung." }, 405);
    const now = new Date();
    const band = Number(member.exness_balance_band);
    const unlimitedEligible = member.ib_verified === true && Number.isInteger(band) && band >= 3 && band <= 6;
    const trialActive = member.trial_ends_at != null && new Date(member.trial_ends_at) > now;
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
      member = data;
    }

    let signals: unknown[] = [];
    let history: unknown[] = [];
    if (allowed) {
      const [activeResult, historyResult] = await Promise.all([
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at")
          .in("status", ["active", "tp1", "tp2", "tp3"]).order("generated_at", { ascending: false }).limit(50),
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at")
          .in("status", ["sl", "closed", "cancelled"]).order("generated_at", { ascending: false }).limit(100),
      ]);
      if (activeResult.error) throw activeResult.error;
      if (historyResult.error) throw historyResult.error;
      signals = activeResult.data ?? []; history = historyResult.data ?? [];
    }
    const { data: worker } = await db.from("worker_status")
      .select("connection_state,last_tick_at,last_candle_at,updated_at,last_mid,last_bid,last_ask")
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
      access_allowed: allowed, signals, history, worker: worker ?? { connection_state: "not_configured" },
    });
  } catch (error) {
    console.error("gain-family-api", error);
    return json({ error: "Terjadi kesalahan pada server Gain Family." }, 500);
  }
});
