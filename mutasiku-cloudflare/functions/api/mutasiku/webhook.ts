interface Env {
  MUTASIKU_WEBHOOK_SECRET?: string;
  MUTASIKU_FORWARD_URL?: string;
  MUTASIKU_FORWARD_SECRET?: string;
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function hmacHex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(message));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export const onRequest: PagesFunction<Env> = async ({ request, env }) => {
  if (request.method === "GET") {
    return Response.json({ service: "KreditKu Mutasiku webhook", status: "endpoint_ready" });
  }
  if (request.method !== "POST") {
    return Response.json({ error: "Method not allowed" }, { status: 405 });
  }

  if (!env.MUTASIKU_WEBHOOK_SECRET || !env.MUTASIKU_FORWARD_URL || !env.MUTASIKU_FORWARD_SECRET) {
    return Response.json({ error: "Webhook belum dikonfigurasi sepenuhnya" }, { status: 503 });
  }

  const raw = await request.text();
  let payload: { type?: string; data?: unknown };
  try {
    payload = JSON.parse(raw);
  } catch {
    return Response.json({ error: "Invalid JSON" }, { status: 400 });
  }
  if (!payload || typeof payload.data !== "object" || payload.data === null) {
    return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
  }

  const signature = request.headers.get("X-Webhook-Signature") ?? "";
  const expected = await hmacHex(env.MUTASIKU_WEBHOOK_SECRET, JSON.stringify(payload.data));
  if (!safeEqual(signature.toLowerCase(), expected)) {
    return Response.json({ error: "Invalid signature" }, { status: 401 });
  }

  const upstream = await fetch(env.MUTASIKU_FORWARD_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-KreditKu-Forward-Secret": env.MUTASIKU_FORWARD_SECRET
    },
    body: raw
  });

  if (!upstream.ok) {
    return Response.json({ error: "Webhook upstream processing failed" }, { status: 502 });
  }
  return Response.json({ received: true });
};
