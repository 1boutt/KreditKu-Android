-- Publish BBMA research candidates to the member signal feed.
-- Only the Exness worker service role may publish or synchronize signals.
create unique index if not exists signals_bbma_source_unique
on gain_family.signals (symbol,timeframe,direction,strategy_code,(rationale_internal->>'signal_bar_at'))
where strategy_code is not null;

create or replace function public.gain_family_publish_candidate(p_candidate jsonb)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, gain_family
as $$
declare v_id uuid; v_at timestamptz;
begin
  if p_candidate->>'status' <> 'RESEARCH_CANDIDATE'
     or p_candidate->>'symbol' <> 'XAUUSD'
     or p_candidate->>'timeframe' not in ('M15','H1','H4')
     or p_candidate->>'direction' not in ('BUY','SELL') then
    return jsonb_build_object('published',false,'reason','not_publishable');
  end if;
  v_at := to_timestamp((p_candidate->>'bar_timestamp')::double precision);
  insert into gain_family.signals(symbol,direction,timeframe,entry_price,stop_loss,take_profits,status,strategy_code,rationale_internal,generated_at)
  values ('XAUUSD',p_candidate->>'direction',p_candidate->>'timeframe',
    (p_candidate->>'entry')::numeric,(p_candidate->>'stop_loss')::numeric,p_candidate->'take_profits',
    'active',p_candidate->>'setup',
    jsonb_build_object('signal_bar_at',v_at,'rule_version',p_candidate->>'rule_version',
      'higher_timeframe_confirmation',p_candidate->>'higher_timeframe_confirmation',
      'risk',p_candidate->>'risk','label','LIVE EKSPERIMENTAL'),v_at)
  on conflict (symbol,timeframe,direction,strategy_code,(rationale_internal->>'signal_bar_at'))
    where strategy_code is not null do nothing
  returning id into v_id;
  return jsonb_build_object('published',v_id is not null,'signal_id',v_id);
end;
$$;

create or replace function public.gain_family_sync_signals()
returns jsonb language plpgsql security definer
set search_path = pg_catalog, gain_family
as $$
declare v_count integer;
begin
  update gain_family.signals s set
    status = case
      when p.status='CLOSED' and p.exit_reason='SL' then 'sl'
      when p.status='CLOSED' and p.exit_reason='TP3' then 'tp3'
      when p.tp2_hit then 'tp2'
      when p.tp1_hit then 'tp1'
      else 'active' end,
    closed_at = case when p.status='CLOSED' then p.exit_at else null end
  from gain_family.paper_trades p
  where s.symbol=p.symbol and s.timeframe=p.timeframe and s.direction=p.direction
    and s.strategy_code=p.setup
    and s.rationale_internal->>'signal_bar_at'=p.signal_bar_at::text;
  get diagnostics v_count = row_count;
  return jsonb_build_object('updated',v_count);
end;
$$;

revoke all on function public.gain_family_publish_candidate(jsonb) from public,anon,authenticated;
grant execute on function public.gain_family_publish_candidate(jsonb) to service_role;
revoke all on function public.gain_family_sync_signals() from public,anon,authenticated;
grant execute on function public.gain_family_sync_signals() to service_role;
