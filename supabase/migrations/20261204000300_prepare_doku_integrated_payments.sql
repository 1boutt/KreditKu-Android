-- DOKU Direct API transaction groundwork for KreditKu.
-- Secrets and payment creation/webhook processing remain server-side only.

create table if not exists public.doku_payment_transactions (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete cascade,
  application_id uuid not null references public.credit_applications(id) on delete cascade,
  transaction_type text not null check (transaction_type in ('down_payment','installment')),
  down_payment_submission_id uuid references public.down_payment_submissions(id) on delete set null,
  installment_id uuid references public.installments(id) on delete set null,
  merchant_order_id text not null unique,
  doku_transaction_id text unique,
  payment_channel text,
  amount numeric(14,2) not null check (amount > 0),
  currency text not null default 'IDR' check (currency = 'IDR'),
  status text not null default 'creating' check (status in ('creating','pending','paid','expired','failed','cancelled')),
  payment_code text,
  payment_url text,
  payment_instructions jsonb not null default '{}'::jsonb,
  expires_at timestamptz,
  paid_at timestamptz,
  last_webhook_at timestamptz,
  failure_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint doku_transaction_target_check check (
    (transaction_type = 'down_payment' and down_payment_submission_id is not null and installment_id is null)
    or
    (transaction_type = 'installment' and installment_id is not null and down_payment_submission_id is null)
  )
);

create index if not exists doku_payment_transactions_customer_created_idx
  on public.doku_payment_transactions(customer_id, created_at desc);
create index if not exists doku_payment_transactions_status_expiry_idx
  on public.doku_payment_transactions(status, expires_at);
create index if not exists doku_payment_transactions_application_idx
  on public.doku_payment_transactions(application_id);

alter table public.doku_payment_transactions enable row level security;
revoke all on public.doku_payment_transactions from anon, authenticated;
grant select on public.doku_payment_transactions to authenticated;

drop policy if exists "Customers can view their own DOKU transactions" on public.doku_payment_transactions;
create policy "Customers can view their own DOKU transactions"
  on public.doku_payment_transactions
  for select to authenticated
  using ((select auth.uid()) = customer_id);

create table if not exists public.doku_webhook_events (
  id uuid primary key default gen_random_uuid(),
  event_key text not null unique,
  merchant_order_id text,
  doku_transaction_id text,
  event_status text,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  processing_error text
);

create index if not exists doku_webhook_events_order_idx
  on public.doku_webhook_events(merchant_order_id);

alter table public.doku_webhook_events enable row level security;
revoke all on public.doku_webhook_events from anon, authenticated;

alter table public.payments drop constraint if exists payments_method_check;
alter table public.payments add constraint payments_method_check
  check (method = any (array['bank_transfer'::text,'qris'::text,'in_person'::text,'fintar_sandbox'::text,'doku_direct_api'::text]));
