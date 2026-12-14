-- MyPay Beta 101: assign a 5.0–7.5 million PayLater limit when verification is approved.
-- Existing positive admin-assigned limits are preserved.

drop trigger if exists trg_assign_paylater_limit_on_approval on public.customer_verifications;
drop function if exists public.assign_paylater_limit_on_approval();

-- Backfill only approved customers who are still missing a positive limit.
insert into public.paylater_accounts
  (customer_id, credit_limit, used_limit, status, source, assigned_at, updated_at)
select
  cv.customer_id,
  5000000 + floor(random() * 6)::numeric * 500000,
  0,
  'active',
  'legacy_approved_migration',
  now(),
  now()
from public.customer_verifications cv
where cv.status = 'approved'
  and not exists (
    select 1
    from public.paylater_accounts pa
    where pa.customer_id = cv.customer_id
      and coalesce(pa.credit_limit, 0) > 0
  )
on conflict (customer_id) do update
set credit_limit = excluded.credit_limit,
    source = excluded.source,
    assigned_at = now(),
    updated_at = now()
where coalesce(public.paylater_accounts.credit_limit, 0) <= 0;


-- Normalize every already-approved customer's limit to the requested range.
update public.paylater_accounts pa
set credit_limit = 5000000 + floor(random() * 2500001)::numeric,
    updated_at = now()
from public.customer_verifications cv
where cv.customer_id = pa.customer_id
  and cv.status = 'approved';
