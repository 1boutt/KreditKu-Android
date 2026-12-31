create unique index if not exists market_candles_symbol_timeframe_open_uidx
on gain_family.market_candles (symbol, timeframe, candle_open);

create or replace function public.gain_family_ingest_candle(p_candle jsonb)
returns void
language plpgsql
security definer
set search_path = pg_catalog, gain_family
as $$
begin
  insert into gain_family.market_candles (
    symbol, timeframe, candle_open, candle_close,
    open_price, high_price, low_price, close_price, tick_count, source
  ) values (
    p_candle->>'symbol',
    p_candle->>'timeframe',
    (p_candle->>'candle_open')::timestamptz,
    (p_candle->>'candle_close')::timestamptz,
    (p_candle->>'open_price')::numeric,
    (p_candle->>'high_price')::numeric,
    (p_candle->>'low_price')::numeric,
    (p_candle->>'close_price')::numeric,
    nullif(p_candle->>'tick_count','')::integer,
    p_candle->>'source'
  )
  on conflict (symbol, timeframe, candle_open) do update set
    candle_close = excluded.candle_close,
    high_price = greatest(gain_family.market_candles.high_price, excluded.high_price),
    low_price = least(gain_family.market_candles.low_price, excluded.low_price),
    close_price = excluded.close_price,
    tick_count = excluded.tick_count;
end;
$$;

revoke all on function public.gain_family_ingest_candle(jsonb) from public, anon, authenticated;
grant execute on function public.gain_family_ingest_candle(jsonb) to service_role;
