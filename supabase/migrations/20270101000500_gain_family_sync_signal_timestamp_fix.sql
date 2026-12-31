-- Normalize timestamp comparison when synchronizing paper trade outcomes to live signals.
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
    and (s.rationale_internal->>'signal_bar_at')::timestamptz=p.signal_bar_at;
  get diagnostics v_count = row_count;
  return jsonb_build_object('updated',v_count);
end;
$$;
revoke all on function public.gain_family_sync_signals() from public,anon,authenticated;
grant execute on function public.gain_family_sync_signals() to service_role;