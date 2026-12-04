alter table public.payments
  add column if not exists doku_payment_transaction_id uuid
  references public.doku_payment_transactions(id) on delete set null;

create unique index if not exists payments_doku_payment_transaction_id_uidx
  on public.payments(doku_payment_transaction_id)
  where doku_payment_transaction_id is not null;

create or replace function public.complete_doku_payment(p_transaction_id uuid, p_paid_at timestamptz default now())
returns jsonb
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_tx public.doku_payment_transactions%rowtype;
  v_installment public.installments%rowtype;
begin
  select * into v_tx from public.doku_payment_transactions where id = p_transaction_id for update;
  if not found then raise exception 'DOKU transaction not found'; end if;
  if v_tx.status = 'paid' then return jsonb_build_object('ok', true, 'already_paid', true); end if;
  if v_tx.status <> 'pending' then raise exception 'DOKU transaction is not pending'; end if;

  update public.doku_payment_transactions set status = 'paid', paid_at = p_paid_at, updated_at = now() where id = p_transaction_id;

  if v_tx.transaction_type = 'down_payment' then
    update public.down_payment_submissions set status = 'verified', verified_at = p_paid_at
    where id = v_tx.down_payment_submission_id and status = 'pending_review';
    if not found then raise exception 'Down payment submission is not pending review'; end if;
  else
    select * into v_installment from public.installments where id = v_tx.installment_id for update;
    if not found then raise exception 'Installment not found'; end if;
    insert into public.payments (installment_id, customer_id, amount, method, status, verified_at, doku_payment_transaction_id)
    values (v_tx.installment_id, v_tx.customer_id, v_tx.amount, 'doku_direct_api', 'verified', p_paid_at, p_transaction_id)
    on conflict (doku_payment_transaction_id) where doku_payment_transaction_id is not null do nothing;
    update public.installments
    set amount_paid = least(amount_due, amount_paid + v_tx.amount),
        paid_at = case when least(amount_due, amount_paid + v_tx.amount) >= amount_due then p_paid_at else paid_at end
    where id = v_tx.installment_id;
  end if;
  return jsonb_build_object('ok', true, 'already_paid', false);
end;
$$;

revoke all on function public.complete_doku_payment(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.complete_doku_payment(uuid, timestamptz) to service_role;
