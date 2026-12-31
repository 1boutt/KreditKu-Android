# Gain Family Exness Worker

Long-running cloud process for **Exness Trading API Read-only** market data. This service is not part of the Android APK.

## Responsibilities

- Resolve the Exness account Access Point through the Gateway.
- Verify the API key with a signed read-only account request.
- Sign the WebSocket GET handshake with Ed25519.
- Subscribe only to XAUUSD live ticks.
- Aggregate midpoint ticks into closed M15, H1 and H4 OHLC candles.
- Write candles and worker health through service-role-only Postgres RPC functions.
- Reconnect after temporary connection failures.

No order placement or trade modification code is included. This worker does not create trading signals yet: BBMA rules must be defined and tested before the signal engine is enabled.

## Deploy as a Railway service

Create a new service from this repository and set the root directory to `server/exness_worker`. Railway detects the Dockerfile and runs the worker continuously.

Set these variables in the hosting provider's **server-side Variables/Secrets** panel:

| Variable | Value |
| --- | --- |
| `EXN_API_KEY` | Exness Trading API public key identifier |
| `EXN_PRIVATE_KEY` | Exness Ed25519 private signing key (128 hex characters or PKCS#8 PEM) |
| `EXN_ACCOUNT_ID` | Exness trading account ID |
| `EXN_DISCOVERY_BASE_URL` | HTTPS Gateway hostname shown in Exness API Management |
| `EXN_INSTRUMENT` | `XAUUSD` (default) |
| `SUPABASE_URL` | `https://ghrutmazeuygkfmzjwtf.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Service-role key for the Gain Family backend project |

Do not put any Exness credential or Supabase service-role key in the APK, GitHub files, logs, or chat. Never use a client publishable key in place of the service-role key.

## Database

The Gain Family schema is private. The worker uses two public RPC entry points whose execution is granted only to `service_role`:

- `gain_family_ingest_candle(p_candle jsonb)`
- `gain_family_worker_status(p_payload jsonb)`

The database migration files are in `supabase/migrations`. They create an idempotent candle key and restrict both RPC functions to the service role.

## Health and safety

- The worker status row is `gain_family.worker_status`, worker name `exness-xauusd`.
- A healthy status requires successful authentication and a live WebSocket tick stream.
- Verify the exact instrument identifier available to the connected Exness account. If Exness does not expose `XAUUSD` under that exact name, update `EXN_INSTRUMENT` only after checking the account's instrument list.
- Do not mark the product live until real ticks and stored candles have been observed.
- This is market-data ingestion only; BBMA strategy evaluation, signal lifecycle, backtesting and push notifications are separate next steps.
