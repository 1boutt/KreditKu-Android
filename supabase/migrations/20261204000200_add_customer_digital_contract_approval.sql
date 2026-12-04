alter table public.credit_contracts
  add column if not exists contract_status text not null default 'pending_signature',
  add column if not exists signed_name text,
  add column if not exists accepted_at timestamptz,
  add column if not exists accepted_by uuid,
  add column if not exists terms_snapshot jsonb;

update public.credit_contracts
set contract_status = 'legacy'
where accepted_at is null
  and contract_status = 'pending_signature'
  and approved_at < now() - interval '1 minute';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'credit_contracts_contract_status_check'
      and conrelid = 'public.credit_contracts'::regclass
  ) then
    alter table public.credit_contracts
      add constraint credit_contracts_contract_status_check
      check (contract_status in ('pending_signature','signed','legacy'));
  end if;
end $$;

drop policy if exists "customer signs own pending contract" on public.credit_contracts;
create policy "customer signs own pending contract"
on public.credit_contracts
for update
to authenticated
using (customer_id = (select auth.uid()) and contract_status = 'pending_signature')
with check (
  customer_id = (select auth.uid())
  and contract_status = 'signed'
  and accepted_by = (select auth.uid())
  and accepted_at is not null
  and length(trim(coalesce(signed_name,''))) > 1
);

create or replace function public.protect_contract_financial_terms()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not private.is_admin() then
    if row(
      new.application_id,new.customer_id,new.product_id,new.cash_price,new.down_payment,
      new.principal_after_dp,new.monthly_flat_interest,new.tenor_months,new.total_interest,
      new.total_payable,new.monthly_installment,new.approved_at,new.terms_snapshot
    ) is distinct from row(
      old.application_id,old.customer_id,old.product_id,old.cash_price,old.down_payment,
      old.principal_after_dp,old.monthly_flat_interest,old.tenor_months,old.total_interest,
      old.total_payable,old.monthly_installment,old.approved_at,old.terms_snapshot
    ) then
      raise exception 'Rincian kontrak tidak dapat diubah pelanggan.';
    end if;
    if old.contract_status <> 'pending_signature'
      or new.contract_status <> 'signed'
      or new.accepted_by <> auth.uid()
      or new.accepted_at is null
      or length(trim(coalesce(new.signed_name,''))) < 2 then
      raise exception 'Persetujuan kontrak tidak valid.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists protect_contract_financial_terms on public.credit_contracts;
create trigger protect_contract_financial_terms
before update on public.credit_contracts
for each row execute function public.protect_contract_financial_terms();
