-- Gain Family: Supply & Demand strategy and complete XAUUSD chart timeframes.
-- Applied to project ghrutmazeuygkfmzjwtf on 2027-01-02.

alter table gain_family.market_candles
  drop constraint if exists market_candles_timeframe_check;

alter table gain_family.market_candles
  add constraint market_candles_timeframe_check
  check (timeframe = any (array['M1','M5','M15','M30','H1','H4','D1']::text[]));

-- Keep one canonical candle uniqueness constraint and one lookup index.
drop index if exists gain_family.market_candles_symbol_timeframe_open_uidx;
drop index if exists gain_family.market_candles_symbol_tf_open_idx;

create index if not exists candles_symbol_tf_open_idx
  on gain_family.market_candles (symbol, timeframe, candle_open desc);

-- Ensure historical backtest runs are idempotent by signal candle.
create unique index if not exists signals_historical_bar_uidx
  on gain_family.signals (strategy_code, timeframe, ((rationale_internal->>'signal_bar_at')))
  where (rationale_internal->>'is_historical') = 'true';

update gain_family.app_config
set config = (
  config
    - 'bbma_ema_fast'
    - 'bbma_ema_slow'
    - 'bbma_bb_period'
    - 'bbma_trend_ema'
    - 'bbma_bb_deviation'
    - 'signal_atr_period'
    - 'signal_sl_atr_multiplier'
    - 'signal_tp_r_multiples'
) || jsonb_build_object(
  'signal_strategy', 'SUPPLY_DEMAND_V1',
  'signal_engine_version', 'supply-demand-1.0.0',
  'signal_entry_timeframe', 'M15',
  'signal_confirmation_timeframe', 'H1',
  'signal_trend_timeframe', 'H4',
  'chart_timeframes', jsonb_build_array('M1','M5','M15','M30','H1','H4','D1')
)
where config_key = 'main';

delete from gain_family.signals
where strategy_code = 'BBMA_OMA_ALLY_PLUS_REENTRY';
