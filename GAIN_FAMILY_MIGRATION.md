# Gain Family — migration baseline

This branch converts the Mitra Sidofast Flutter application into the Gain Family forex-signal client.

## Preserved source baseline
- Source repository: 1boutt/Mitra-Sidofastku
- Source branch: mitra-sidofast
- Source commit: f28dd1b2ac9a65d2452bf3db2bd57b545839d59b
- Working branch: gain-family

The original branch remains unchanged. The Gain Family APK uses a new Android application ID so it can be installed separately from the previous Mitra Sidofast APK.

## Product scope
- Broker: Exness only (initial release)
- Instrument: XAUUSD only
- Signal engine: Supply & Demand zones (base, displacement, retest and rejection), executed in Supabase for live signals and historical backtests
- Signal timeframes: M15 entry, H1 confirmation and H4 context/confluence
- Chart timeframes: M1, M5, M15, M30, H1, H4 and D1; higher timeframes may be aggregated from real lower-timeframe Exness candles
- Member signal fields: pair, BUY/SELL, Supply/Demand zone type and proximal/distal prices, entry, stop loss beyond the zone, TP levels, timeframe, live/backtest label, signal timestamp, and outcome/history
- Eligibility: verified Gain Family IB affiliation and Exness-reported balance band of at least USD 50 for unlimited signal access, subject to server-side trial/subscription rules
- Trial: up to 7 days for users who are not yet eligible; server-side expiry and enforcement

## Security and integration boundaries
- Never place Exness API credentials or private signing keys in the Android application, source control, website, or client-visible configuration.
- The Android application must call a Gain Family backend. The backend owns Exness Trading API authentication and WebSocket market-data ingestion.
- Exness Trading API Read-only is the intended permission. The application must never submit trades.
- Do not ask members for their Exness trading password.
- Do not treat the old grocery/PPOB Supabase project as the Gain Family backend without a deliberate schema and security review.
- Do not fabricate live prices or signals. Until a verified data feed and cloud signal engine are connected, the client shows an explicit disconnected/empty state.

## Implementation sequence
1. New Gain Family Flutter client shell and independent Android identity.
2. Gain Family backend schema, authentication, membership/IB checks, trial and subscription enforcement.
3. Secure Exness Trading API Read-only connection in cloud; WebSocket XAUUSD ticks and candle aggregation.
4. Detect Supply & Demand zones from closed Exness candles; use the same zone/retest/rejection rules for live signals and historical backtests, including SL/TP evaluation.
5. Realtime signal delivery, push notifications, signal lifecycle and history.
6. Signed APK build and release after CI and device testing.
