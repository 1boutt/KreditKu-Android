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
- Feed closed M15/H1/H4 bars into an isolated BBMA research engine.
- Apply conservative higher-timeframe alignment (M15 needs H1+H4; H1 needs H4).
- Calculate candidate Entry, swing-based SL and TP1/TP2/TP3 for supported Reentry/Momentum setups.

No order placement or trade modification code is included. The BBMA module currently creates **research candidates only** for a first, explicit rule set (Reentry and Momentum). Extreme is watch-only; MHV, CSA/CSAK, CSM and Diamond are not yet automated. Candidates are written only to worker logs and are not saved to the member-facing signals table. Publication is hard-disabled.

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
- ## BBMA research engine (not live signals)

`bbma_engine.py` calculates Bollinger Bands (20, 2), EMA 5 High/Low, EMA 10 High/Low and SMA 50. The first research rules are conservative:

- Reentry: MA50 and EMA ribbon trend alignment, pullback intersects the EMA5/EMA10 ribbon, then a directional close resumes beyond EMA5.
- Momentum: directional candle closes outside the Bollinger Band with MA50 and EMA ribbon alignment.
- M15 candidates require H1 and H4 trend agreement; H1 requires H4 agreement; H4 is evaluated independently.
- Entry is the signal candle close; SL is beyond the recent five-bar swing; TP1/TP2/TP3 use 1.0R/1.5R/2.0R.
- Extreme is watch-only. MHV, CSA/CSAK, CSM and Diamond remain unimplemented pending precise rule review and test cases.

Run `python -m py_compile main.py bbma_engine.py` and `pytest -q` from this directory. `backtest()` is a conservative first-pass OHLC outcome evaluator (stop takes precedence if SL and TP occur in the same bar). Its output always keeps `publication_enabled=false`; passing its minimum-trade/expectancy/profit-factor gate is only eligibility for further walk-forward and live paper testing, never automatic publication.

No historical backfill is currently implemented: the worker needs 60 closed bars per timeframe after startup before evaluating. Real Exness ticks, historical replay, walk-forward results and paper-trading results must be verified before activation.
