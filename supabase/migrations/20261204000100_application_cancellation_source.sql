alter table public.credit_applications
  add column if not exists cancellation_source text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'credit_applications_cancellation_source_check'
      and conrelid = 'public.credit_applications'::regclass
  ) then
    alter table public.credit_applications
      add constraint credit_applications_cancellation_source_check
      check (cancellation_source is null or cancellation_source in ('customer','system'));
  end if;
end $$;

create or replace function public.prevent_duplicate_open_credit_application()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.customer_id::text, 0));

  if exists (
    select 1 from public.credit_applications ca
    where ca.customer_id = new.customer_id
      and ca.status in ('submitted', 'reviewing')
  ) then
    raise exception 'Masih ada pengajuan yang sedang diproses.';
  end if;

  if exists (
    select 1
    from public.credit_contracts cc
    join public.installments i on i.contract_id = cc.id
    join public.credit_applications ca on ca.id = cc.application_id
    where cc.customer_id = new.customer_id
      and ca.status <> 'cancelled'
      and i.amount_paid < i.amount_due
  ) then
    raise exception 'Pengajuan baru dapat dilakukan setelah seluruh cicilan lunas.';
  end if;

  if exists (
    select 1 from public.credit_applications ca
    where ca.customer_id = new.customer_id
      and ca.status = 'approved'
      and not exists (
        select 1 from public.credit_contracts cc
        where cc.application_id = ca.id
      )
  ) then
    raise exception 'Pengajuan yang disetujui masih menunggu proses pembayaran.';
  end if;

  return new;
end;
$function$;
