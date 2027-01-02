import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import WebSocket from "npm:ws@8.18.0";

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");

const hexBytes = (value: string) => {
  if (!/^[0-9a-fA-F]+$/.test(value) || value.length % 2) throw new Error("Invalid signing key");
  return new Uint8Array(value.match(/.{2}/g)!.map((v) => parseInt(v, 16)));
};
function pemBytes(value: string): Uint8Array {
  const body = value.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
}
async function signingKey(value: string): Promise<CryptoKey> {
  let pkcs8: Uint8Array;
  if (value.trim().startsWith("-----BEGIN PRIVATE KEY-----")) pkcs8 = pemBytes(value.trim());
  else {
    const raw = hexBytes(value.trim());
    if (raw.length !== 64) throw new Error("EXN_PRIVATE_KEY must be 128 hex chars or PKCS#8 PEM");
    const prefix = hexBytes("302e020100300506032b657004220420");
    pkcs8 = new Uint8Array(prefix.length + 32);
    pkcs8.set(prefix);
    pkcs8.set(raw.slice(0, 32), prefix.length);
  }
  return await crypto.subtle.importKey("pkcs8", pkcs8, { name: "Ed25519" }, false, ["sign"]);
}
function httpsOrigin(value: string): string {
  const url = new URL(value);
  if (url.protocol !== "https:" || url.username || url.password || url.pathname !== "/" || url.search || url.hash) {
    throw new Error("Expected HTTPS origin");
  }
  return url.origin;
}
async function signedGetHeaders(apiKey: string, key: CryptoKey, path: string) {
  const timestamp = Date.now();
  const emptyHash = b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", new Uint8Array())));
  const payload = new TextEncoder().encode(JSON.stringify({
    api_key: apiKey, idempotency_key: "", timestamp, sign_version: 1,
    method: "GET", path, body_hash: emptyHash,
  }));
  return {
    "EXN-API-KEY": apiKey, "EXN-IDEMPOTENCY-KEY": "", "EXN-TIMESTAMP": String(timestamp),
    "EXN-SIGN-VERSION": "1", "EXN-DATA": b64url(payload),
    "EXN-SIGN": b64url(new Uint8Array(await crypto.subtle.sign("Ed25519", key, payload))),
    "User-Agent": "GainFamilySignals/1.0",
  };
}
async function discoverAccessPoint(gateway: string, accountId: string, apiKey: string, key: CryptoKey) {
  const path = "/v1/trading/access-point?account_id=" + encodeURIComponent(accountId);
  const response = await fetch(gateway + path, {
    method: "GET", headers: await signedGetHeaders(apiKey, key, path),
    redirect: "error", signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error("Exness discovery HTTP " + response.status);
  const result = await response.json();
  return httpsOrigin(String(result.access_point ?? ""));
}

Deno.serve(async (req: Request) => {
  if (req.method !== "GET" || (req.headers.get("upgrade") ?? "").toLowerCase() !== "websocket") {
    return new Response(JSON.stringify({ error: "websocket_upgrade_required" }), {
      status: 426, headers: { "Content-Type": "application/json" },
    });
  }
  try {
    const authHeader = req.headers.get("authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token || token === authHeader) return new Response("Unauthorized", { status: 401 });

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY");
    const apiKey = Deno.env.get("EXN_API_KEY");
    const accountId = Deno.env.get("EXN_ACCOUNT_ID");
    const discoveryBase = Deno.env.get("EXN_DISCOVERY_BASE_URL");
    const privateKeyText = Deno.env.get("EXN_PRIVATE_KEY");
    if (!supabaseUrl || !anonKey || !serviceKey || !apiKey || !accountId || !discoveryBase || !privateKeyText) {
      return new Response(JSON.stringify({ error: "stream_server_configuration_missing" }), { status: 503 });
    }

    const authClient = createClient(supabaseUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await authClient.auth.getUser(token);
    if (authError || !authData.user) return new Response("Unauthorized", { status: 401 });

    const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const db = admin.schema("gain_family");
    const [{ data: member, error: memberError }, { data: cfgRow, error: cfgError }] = await Promise.all([
      db.from("member_access").select("access_state,ib_verified,exness_balance_band,trial_ends_at")
        .eq("user_id", authData.user.id).maybeSingle(),
      db.from("app_config").select("config").eq("config_key", "main").maybeSingle(),
    ]);
    if (memberError || cfgError) throw memberError ?? cfgError;
    if (!member) return new Response("Member access not found", { status: 403 });

    const config = cfgRow?.config ?? {};
    const minimumBand = Number(config.minimum_balance_band ?? 3);
    const band = Number(member.exness_balance_band);
    const eligible = member.ib_verified === true && Number.isInteger(band) && band >= minimumBand && band <= 6;
    const trialActive = !!member.trial_ends_at && new Date(member.trial_ends_at).getTime() > Date.now();
    if (member.access_state === "blocked" || !(eligible || trialActive)) {
      return new Response("Chart access is not enabled", { status: 403 });
    }
    if (!/^[1-9][0-9]*$/.test(accountId) || BigInt(accountId) > 18446744073709551615n) {
      return new Response("Invalid Exness account configuration", { status: 503 });
    }
    const symbol = String(config.market_symbol ?? "XAUUSD").toUpperCase();
    if (!/^[A-Z0-9._-]{3,32}$/.test(symbol)) return new Response("Invalid market symbol", { status: 503 });

    const key = await signingKey(privateKeyText);
    const accessPoint = await discoverAccessPoint(httpsOrigin(discoveryBase), accountId, apiKey, key);
    const upstreamPath = "/v1/server-events/accounts/" + accountId + "/ws/ticks";
    const upstreamHeaders = await signedGetHeaders(apiKey, key, upstreamPath);
    const upstreamUrl = accessPoint.replace(/^https:/, "wss:") + upstreamPath;

    const { socket, response } = Deno.upgradeWebSocket(req);
    let upstream: WebSocket | null = null;
    let ended = false;
    const finish = () => {
      if (ended) return;
      ended = true;
      try { upstream?.close(); } catch { /* already closed */ }
    };

    socket.onopen = () => {
      try {
        upstream = new WebSocket(upstreamUrl, { headers: upstreamHeaders });
        upstream.on("open", () => {
          upstream?.send(JSON.stringify({
            id: "gain-family-live-xauusd",
            subscribe: { event: "ticks", instruments: [symbol], "send-last-ticks-on-subscribe": true },
          }));
        });
        upstream.on("message", (raw) => {
          try {
            const message = JSON.parse(raw.toString());
            const instrument = String(message.instrument ?? "").toUpperCase();
            const bid = Number(message.bid);
            const ask = Number(message.ask);
            if (instrument !== symbol || !Number.isFinite(bid) || !Number.isFinite(ask) || bid <= 0 || ask <= 0) return;
            if (socket.readyState === WebSocket.OPEN) {
              socket.send(JSON.stringify({
                type: "tick", instrument, bid, ask, mid: (bid + ask) / 2,
                timestamp: message.timestamp ?? message.event_time ?? new Date().toISOString(),
              }));
            }
          } catch { /* ignore acknowledgements and non-JSON frames */ }
        });
        upstream.on("error", () => {
          if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ type: "stream_error" }));
          try { socket.close(); } catch { /* already closed */ }
        });
        upstream.on("close", () => {
          if (socket.readyState === WebSocket.OPEN) socket.close();
          finish();
        });
      } catch {
        if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ type: "stream_error" }));
        socket.close();
        finish();
      }
    };
    socket.onmessage = (event) => {
      if (event.data === "ping" && socket.readyState === WebSocket.OPEN) socket.send("pong");
    };
    socket.onerror = finish;
    socket.onclose = finish;

    const lifetime = new Promise<void>((resolve) => {
      socket.addEventListener("close", () => resolve(), { once: true });
      socket.addEventListener("error", () => resolve(), { once: true });
    });
    EdgeRuntime.waitUntil(lifetime);
    return response;
  } catch (error) {
    console.error("gain-family-market-stream:", error instanceof Error ? error.message : "unknown");
    return new Response(JSON.stringify({ error: "market_stream_unavailable" }), {
      status: 503, headers: { "Content-Type": "application/json" },
    });
  }
});
