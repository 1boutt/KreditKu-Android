create or replace function public.gain_family_worker_status(p_payload jsonb)
returns void
language plpgsql
security definer
set search_path = pg_catalog, gain_family
as $$
begin
  update gain_family.worker_status
  set connection_state = coalesce(p_payload->>'connection_state', connection_state),
      last_tick_at = coalesce((p_payload->>'last_tick_at')::timestamptz, last_tick_at),
      last_candle_at = coalesce((p_payload->>'last_candle_at')::timestamptz, last_candle_at),
      last_error_code = p_payload->>'last_error_code',
      updated_at = now()
  where worker_name = 'exness-xauusd';
end;
$$;

revoke all on function public.gain_family_worker_status(jsonb) from public, anon, authenticated;
grant execute on function public.gain_family_worker_status(jsonb) to service_role;
