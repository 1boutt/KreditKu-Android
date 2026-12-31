-- Persistent forward-test paper trades. No member-facing signal publication.
create table if not exists gain_family.paper_trades (
  id uuid primary key default gen_random_uuid(),
  symbol text not null check (symbol = 'XAUUSD'),
  timeframe text not null check (timeframe in ('M15','H1','H4')),
  direction text not null check (direction in ('BUY','SELL')),
  setup text not null,
  rule_version text not null,
  signal_bar_at timestamptz not null,
  candidate_entry numeric not null,
  entry_price numeric not null,
  entry_at timestamptz not null,
  stop_loss numeric not null,
  take_profits jsonb not null,
  tp1_hit boolean not null default false,
  tp2_hit boolean not null default false,
  tp3_hit boolean not null default false,
  realized_r numeric not null default 0,
  status text not null default 'OPEN' check (status in ('OPEN','CLOSED')),
  exit_price numeric,
  exit_at timestamptz,
  exit_reason text,
  last_bid numeric,
  last_ask numeric,
  spread_at_entry numeric not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(symbol, timeframe, setup, direction, signal_bar_at)
);

create index if not exists paper_trades_open_idx
on gain_family.paper_trades(status, symbol, timeframe) where status = 'OPEN';

alter table gain_family.paper_trades enable row level security;
revoke all on gain_family.paper_trades from public, anon, authenticated, service_role;

create or replace function public.gain_family_paper_tick(p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, gain_family
as $$
declare
  v_bid numeric := (p_payload->>'bid')::numeric;
  v_ask numeric := (p_payload->>'ask')::numeric;
  v_at timestamptz := (p_payload->>'timestamp')::timestamptz;
  v_candidate jsonb;
  v_side text;
  v_entry numeric;
  v_stop numeric;
  v_tps jsonb;
  v_trade record;
  v_risk numeric;
  v_realized numeric;
  v_t1 boolean;
  v_t2 boolean;
  v_t3 boolean;
  v_exit_reason text;
  v_exit_price numeric;
  v_opened integer := 0;
  v_updated integer := 0;
begin
  if v_bid is null or v_ask is null or v_bid <= 0 or v_ask < v_bid or v_at is null then
    raise exception 'Invalid paper tick payload';
  end if;

  for v_candidate in
    select value from jsonb_array_elements(coalesce(p_payload->'candidates','[]'::jsonb))
  loop
    if v_candidate->>'status' <> 'RESEARCH_CANDIDATE'
       or v_candidate->>'symbol' <> 'XAUUSD'
       or v_candidate->>'timeframe' not in ('M15','H1','H4')
       or v_candidate->>'direction' not in ('BUY','SELL') then
      continue;
    end if;
    v_side := v_candidate->>'direction';
    v_entry := case when v_side = 'BUY' then v_ask else v_bid end;
    v_stop := (v_candidate->>'stop_loss')::numeric;
    v_tps := v_candidate->'take_profits';
    if v_stop is null or jsonb_typeof(v_tps) <> 'array' or jsonb_array_length(v_tps) < 3 then
      continue;
    end if;
    if (v_side = 'BUY' and v_stop >= v_entry)
       or (v_side = 'SELL' and v_stop <= v_entry) then
      continue;
    end if;
    insert into gain_family.paper_trades (
      symbol,timeframe,direction,setup,rule_version,signal_bar_at,
      candidate_entry,entry_price,entry_at,stop_loss,take_profits,
      spread_at_entry,last_bid,last_ask
    ) values (
      'XAUUSD',v_candidate->>'timeframe',v_side,v_candidate->>'setup',
      coalesce(v_candidate->>'rule_version','unknown'),
      to_timestamp((v_candidate->>'bar_timestamp')::double precision),
      (v_candidate->>'entry')::numeric,v_entry,v_at,v_stop,v_tps,
      v_ask-v_bid,v_bid,v_ask
    )
    on conflict (symbol,timeframe,setup,direction,signal_bar_at) do nothing;
    if found then v_opened := v_opened + 1; end if;
  end loop;

  for v_trade in
    select * from gain_family.paper_trades
    where status = 'OPEN' and symbol = 'XAUUSD'
    for update
  loop
    v_side := v_trade.direction;
    v_entry := v_trade.entry_price;
    v_stop := v_trade.stop_loss;
    v_risk := abs(v_entry-v_stop);
    v_tps := v_trade.take_profits;
    v_t1 := v_trade.tp1_hit;
    v_t2 := v_trade.tp2_hit;
    v_t3 := v_trade.tp3_hit;
    v_realized := v_trade.realized_r;
    v_exit_reason := null;
    v_exit_price := null;

    if (v_side='BUY' and v_bid <= v_stop) or (v_side='SELL' and v_ask >= v_stop) then
      if not v_t1 then v_realized := v_realized - (1.0/3.0); end if;
      if not v_t2 then v_realized := v_realized - (1.0/3.0); end if;
      if not v_t3 then v_realized := v_realized - (1.0/3.0); end if;
      v_exit_reason := 'SL';
      v_exit_price := case when v_side='BUY' then v_bid else v_ask end;
    else
      if not v_t1 and ((v_side='BUY' and v_bid >= (v_tps->>0)::numeric) or (v_side='SELL' and v_ask <= (v_tps->>0)::numeric)) then
        v_realized := v_realized + (abs((v_tps->>0)::numeric-v_entry)/v_risk)/3.0;
        v_t1 := true;
      end if;
      if not v_t2 and ((v_side='BUY' and v_bid >= (v_tps->>1)::numeric) or (v_side='SELL' and v_ask <= (v_tps->>1)::numeric)) then
        v_realized := v_realized + (abs((v_tps->>1)::numeric-v_entry)/v_risk)/3.0;
        v_t2 := true;
      end if;
      if not v_t3 and ((v_side='BUY' and v_bid >= (v_tps->>2)::numeric) or (v_side='SELL' and v_ask <= (v_tps->>2)::numeric)) then
        v_realized := v_realized + (abs((v_tps->>2)::numeric-v_entry)/v_risk)/3.0;
        v_t3 := true;
        v_exit_reason := 'TP3';
        v_exit_price := case when v_side='BUY' then v_bid else v_ask end;
      end if;
    end if;

    update gain_family.paper_trades set
      tp1_hit=v_t1,tp2_hit=v_t2,tp3_hit=v_t3,realized_r=v_realized,
      status=case when v_exit_reason is not null then 'CLOSED' else 'OPEN' end,
      exit_reason=v_exit_reason,exit_price=v_exit_price,
      exit_at=case when v_exit_reason is not null then v_at else null end,
      last_bid=v_bid,last_ask=v_ask,updated_at=now()
    where id=v_trade.id;
    v_updated := v_updated + 1;
  end loop;

  return jsonb_build_object('opened',v_opened,'updated',v_updated);
end;
$$;

create or replace function public.gain_family_recent_candles(p_limit integer default 600)
returns jsonb
language sql
security definer
set search_path = pg_catalog, gain_family
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.candle_open), '[]'::jsonb)
  from (
    select symbol,timeframe,candle_open,candle_close,open_price,high_price,
           low_price,close_price,tick_count
    from (
      select mc.*, row_number() over(partition by timeframe order by candle_open desc) as rn
      from gain_family.market_candles mc
      where symbol='XAUUSD' and timeframe in ('M15','H1','H4')
    ) ranked
    where rn <= least(greatest(coalesce(p_limit,600),1),600)
  ) x;
$$;

revoke all on function public.gain_family_paper_tick(jsonb) from public, anon, authenticated;
grant execute on function public.gain_family_paper_tick(jsonb) to service_role;
revoke all on function public.gain_family_recent_candles(integer) from public, anon, authenticated;
grant execute on function public.gain_family_recent_candles(integer) to service_role;
