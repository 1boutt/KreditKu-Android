create table if not exists public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_type text not null check (order_type in ('credit','cash')),
  order_id uuid not null,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  order_number text not null default '',
  identity_name text not null check (length(trim(identity_name)) between 3 and 160),
  bank_name text not null check (length(trim(bank_name)) between 2 and 80),
  account_number text not null check (account_number ~ '^[0-9]{5,30}$'),
  reason text not null check (length(trim(reason)) between 3 and 120),
  customer_note text not null default '',
  status text not null default 'submitted' check (status in ('submitted','approved','rejected','processing','completed')),
  refund_amount numeric(14,2) not null default 0 check (refund_amount >= 0),
  admin_note text not null default '',
  refund_reference text not null default '',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(order_type, order_id)
);

create index if not exists refund_requests_customer_created_idx
  on public.refund_requests(customer_id, created_at desc);
create index if not exists refund_requests_status_created_idx
  on public.refund_requests(status, created_at desc);

alter table public.refund_requests enable row level security;
grant select, insert, update on public.refund_requests to authenticated;

drop policy if exists "Customers and admins can view refund requests" on public.refund_requests;
create policy "Customers and admins can view refund requests"
on public.refund_requests for select to authenticated
using (
  customer_id = (select auth.uid())
  or exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'admin')
);

drop policy if exists "Customers can submit own refund requests" on public.refund_requests;
create policy "Customers can submit own refund requests"
on public.refund_requests for insert to authenticated
with check (customer_id = (select auth.uid()));

drop policy if exists "Admins can update refund requests" on public.refund_requests;
create policy "Admins can update refund requests"
on public.refund_requests for update to authenticated
using (exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'admin'))
with check (exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'admin'));

create or replace function public.validate_refund_request()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_customer_id uuid;
  v_shipping_status text;
  v_order_number text;
  v_order_status text;
begin
  if tg_op = 'INSERT' then
    if new.customer_id is distinct from auth.uid() then
      raise exception 'Pengajuan refund hanya dapat dibuat oleh pemilik pesanan.';
    end if;
    if new.order_type = 'credit' then
      select customer_id, shipping_status, order_number, status::text
        into v_customer_id, v_shipping_status, v_order_number, v_order_status
      from public.credit_applications where id = new.order_id;
      if not found or v_customer_id <> auth.uid() then
        raise exception 'Pesanan kredit tidak ditemukan atau bukan milik Anda.';
      end if;
      if v_shipping_status <> 'Di proses' or v_order_status <> 'approved' then
        raise exception 'Refund hanya dapat diajukan untuk pesanan yang disetujui dan masih dalam proses, sebelum dikirim.';
      end if;
    elsif new.order_type = 'cash' then
      select customer_id, shipping_status, order_number, payment_status
        into v_customer_id, v_shipping_status, v_order_number, v_order_status
      from public.cash_purchase_orders where id = new.order_id;
      if not found or v_customer_id <> auth.uid() then
        raise exception 'Pesanan tunai tidak ditemukan atau bukan milik Anda.';
      end if;
      if v_shipping_status <> 'Di proses' or v_order_status <> 'paid' then
        raise exception 'Refund hanya dapat diajukan untuk pesanan tunai yang sudah dibayar dan masih dalam proses, sebelum dikirim.';
      end if;
    end if;
    new.order_number := coalesce(nullif(new.order_number, ''), v_order_number, '');
    new.status := 'submitted';
  else
    new.updated_at := now();
    if new.customer_id is distinct from old.customer_id
       or new.order_type is distinct from old.order_type
       or new.order_id is distinct from old.order_id
       or new.identity_name is distinct from old.identity_name
       or new.bank_name is distinct from old.bank_name
       or new.account_number is distinct from old.account_number
       or new.reason is distinct from old.reason then
      raise exception 'Data pengajuan refund tidak boleh diubah setelah dikirim.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists validate_refund_request_trigger on public.refund_requests;
create trigger validate_refund_request_trigger
before insert or update on public.refund_requests
for each row execute function public.validate_refund_request();
