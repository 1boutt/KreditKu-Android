import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...cors, "Content-Type": "application/json" },
    });

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Sesi login diperlukan." }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceKey) {
      return json({ error: "Konfigurasi server belum lengkap." }, 503);
    }

    const admin = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: authData, error: authError } = await admin.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Sesi tidak valid." }, 401);

    const user = authData.user;
    const db = admin.schema("gain_family");
    const { data: existing, error: readError } = await db
      .from("member_access")
      .select("*")
      .eq("user_id", user.id)
      .maybeSingle();
    if (readError) throw readError;

    let member = existing;
    if (!member) {
      const started = new Date();
      const ends = new Date(started.getTime() + 7 * 24 * 60 * 60 * 1000);
      const { data, error } = await db.from("member_access").insert({
        user_id: user.id,
        trial_started_at: started.toISOString(),
        trial_ends_at: ends.toISOString(),
        access_state: "trial",
      }).select("*").single();
      if (error) throw error;
      member = data;
    }

    const now = new Date();
    const eligible = member.ib_verified === true &&
      Number(member.balance_usd ?? 0) >= 10 &&
      member.subscription_expires_at != null &&
      new Date(member.subscription_expires_at) > now;
    const trialActive = member.trial_ends_at != null &&
      new Date(member.trial_ends_at) > now;
    const allowed = eligible || trialActive;

    if (!allowed && member.access_state !== "blocked") {
      await db.from("member_access").update({
        access_state: "expired",
        updated_at: now.toISOString(),
      }).eq("user_id", user.id);
      member.access_state = "expired";
    } else if (eligible && member.access_state !== "active") {
      await db.from("member_access").update({
        access_state: "active",
        updated_at: now.toISOString(),
      }).eq("user_id", user.id);
      member.access_state = "active";
    } else if (trialActive && !eligible && member.access_state !== "trial") {
      await db.from("member_access").update({
        access_state: "trial",
        updated_at: now.toISOString(),
      }).eq("user_id", user.id);
      member.access_state = "trial";
    }

    let signals: unknown[] = [];
    let history: unknown[] = [];
    if (allowed) {
      const [activeResult, historyResult] = await Promise.all([
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at,rationale_internal")
          .in("status", ["active", "tp1", "tp2", "tp3"]).order("generated_at", { ascending: false }).limit(50),
        db.from("signals").select("id,symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,generated_at,closed_at,rationale_internal")
          .in("status", ["sl", "closed", "cancelled"]).order("generated_at", { ascending: false }).limit(100),
      ]);
      if (activeResult.error) throw activeResult.error;
      if (historyResult.error) throw historyResult.error;
      signals = activeResult.data ?? [];
      history = historyResult.data ?? [];
    }

    const { data: worker } = await db.from("worker_status")
      .select("connection_state,last_tick_at,last_candle_at,updated_at")
      .eq("worker_name", "exness-xauusd").maybeSingle();

    return json({
      user: { id: user.id, email: user.email },
      member: {
        access_state: member.access_state,
        ib_verified: member.ib_verified,
        balance_usd: member.balance_usd,
        trial_ends_at: member.trial_ends_at,
        subscription_expires_at: member.subscription_expires_at,
      },
      access_allowed: allowed,
      signals,
      history,
      worker: worker ?? { connection_state: "not_configured" },
    });
  } catch (error) {
    console.error("gain-family-api", error);
    return json({ error: "Terjadi kesalahan pada server Gain Family." }, 500);
  }
});
