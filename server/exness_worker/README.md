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
- Calculate candidate Entry, swing-based SL and TP1/TP2/TP3 for all implemented BBMA research labels.
- Open simulated paper trades on the first quote after a signal candle closes (BUY at ask, SELL at bid).
- Track partial TP1/TP2/TP3 realization and SL closure on each live bid/ask tick.
- Persist forward-test trades in a private Supabase ledger and restore candle history after worker restart.

No order placement or trade modification code is included. The BBMA module currently creates **research candidates only** for explicit, testable interpretations of Extreme, MHV, CSA, CSAK, CSM, Diamond, Reentry and Momentum. These definitions are a configurable research baseline, not a claim that every BBMA practitioner uses identical rules. Candidates are written to the private paper-forward-test ledger and, when they pass the explicit research-candidate filter, published to the member-facing live signal feed with the label LIVE EKSPERIMENTAL. Extreme-only watch conditions are not published. Member access is still enforced by the Gain Family API.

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

The Gain Family schema is private. The worker uses service-role-only public RPC entry points:

- `gain_family_ingest_candle(p_candle jsonb)`
- `gain_family_worker_status(p_payload jsonb)`
- `gain_family_recent_candles(p_limit integer)`
- `gain_family_paper_tick(p_payload jsonb)`

`gain_family.paper_trades` stores simulated entries, spread, TP milestones, exit reason and realized R. It is private, RLS-enabled, and inaccessible to client roles.

The database migration files are in `supabase/migrations`. They create an idempotent candle key and restrict both RPC functions to the service role.

## Health and safety

- The worker status row is `gain_family.worker_status`, worker name `exness-xauusd`.
- A healthy status requires successful authentication and a live WebSocket tick stream.
- Verify the exact instrument identifier available to the connected Exness account. If Exness does not expose `XAUUSD` under that exact name, update `EXN_INSTRUMENT` only after checking the account's instrument list.
- Do not mark the product live until real ticks and stored candles have been observed.
- ## BBMA live paper forward test (not member signals)

`bbma_engine.py` calculates Bollinger Bands (20, 2), EMA 5 High/Low, EMA 10 High/Low, SMA 50 and ATR(14). Research labels are defined as follows:

- Reentry: MA50 and EMA ribbon trend alignment, pullback intersects the EMA5/EMA10 ribbon, then a directional close resumes beyond EMA5.
- Momentum: directional candle closes outside the Bollinger Band with MA50 and EMA ribbon alignment.
- M15 candidates require H1 and H4 trend agreement; H1 requires H4 agreement; H4 is evaluated independently.
- Entry is the signal candle close; SL is beyond the recent five-bar swing; TP1/TP2/TP3 use 1.0R/1.5R/2.0R.
- Extreme is a watch condition, not an automatic reversal entry. MHV, CSA, CSAK, CSM and Diamond have explicit baseline detection rules in code. Diamond is a strict composite research interpretation; it must be reviewed against the exact BBMA rules you want to follow.

Run `python -m py_compile main.py bbma_engine.py` and `pytest -q` from this directory. The worker restores up to 600 previously closed candles per timeframe from Supabase on startup. If a timeframe has fewer than 60 bars, it requests up to 120 historical Bid/Ask candles from Exness, converts them to midpoint OHLC, stores them, and then continues with live ticks. Only fully closed candles are used. It requires 60 bars per timeframe before BBMA evaluation can begin. The forward-test ledger is persistent across worker restarts. A live Exness connection and fresh stored ticks/candles are required before forward testing can be considered started.


## Forward-test activation policy

This deployment is paper-only: no order placement, no account trading, and no member-facing signals. BUY paper entries are filled at the first post-signal ask; SELL entries at the first post-signal bid. Exits use bid for BUY and ask for SELL, so the spread is represented. One third of position risk is realized at each TP level; remaining thirds are stopped at SL. Candidate records are deduplicated by symbol, timeframe, setup, direction and signal candle.

The current rule set is an explicit research interpretation of BBMA labels, not an assertion of a single canonical rulebook. Keep it in paper mode while collecting real ticks. Review results by setup and timeframe, including closed trade count, win rate, realized R, expectancy, profit factor, spread impact and drawdown. Qualifying live candidates are published to the APK signal feed automatically. Paper-trade outcomes synchronize the member signal status (TP1, TP2, TP3 or SL). Publication does not imply that the strategy is profitable or validated.


## Railway first deployment checklist

1. Connect the Railway app to GitHub and create a project from repository `1boutt/Mitra-Sidofastku`.
2. Select branch `gain-family`.
3. Set the service root directory to `server/exness_worker`; Railway should detect the Dockerfile.
4. Add all variables from the table above in Railway Variables (server-side only).
5. Deploy and inspect logs. A successful start must show Exness read-only account verification and a live XAUUSD tick subscription.
6. Confirm `gain_family.worker_status.last_tick_at` updates and new M15/H1/H4 candles appear. BBMA needs 60 closed candles per timeframe before generating candidates.
7. The APK signal list refreshes automatically every 15 seconds. Do not treat signals as validated trading advice; they are experimental research outputs.
