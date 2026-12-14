-- MyPay Beta 102: PayLater limits are entered by Admin during verification approval.
drop trigger if exists trg_assign_paylater_limit_on_approval on public.customer_verifications;
drop function if exists public.assign_paylater_limit_on_approval();
