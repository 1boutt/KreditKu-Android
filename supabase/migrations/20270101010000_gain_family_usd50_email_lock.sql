alter table gain_family.member_access add column if not exists exness_email text;

create or replace function gain_family.prevent_verified_exness_email_change()
returns trigger language plpgsql
set search_path = pg_catalog, gain_family
as $$
begin
  if (old.ib_verified is true or old.exness_verified_email_hash is not null)
     and new.exness_email is distinct from old.exness_email then
    raise exception 'Verified Exness email is locked and cannot be changed';
  end if;
  return new;
end;
$$;

drop trigger if exists member_access_lock_verified_exness_email on gain_family.member_access;
create trigger member_access_lock_verified_exness_email
before update of exness_email on gain_family.member_access
for each row execute function gain_family.prevent_verified_exness_email_change();

create or replace function public.gain_family_update_member_balance(
  p_user_id uuid, p_balance_band smallint, p_equity_band smallint, p_checked_at timestamp with time zone
)
returns void language plpgsql security definer
set search_path = pg_catalog, gain_family
as $$
begin
  update gain_family.member_access
  set exness_balance_band = p_balance_band,
      exness_equity_band = p_equity_band,
      exness_report_checked_at = p_checked_at,
      exness_verification_status = case
        when p_balance_band between 3 and 6 then 'verified'
        when p_balance_band between 1 and 2 then 'below_threshold'
        else 'pending_report' end,
      access_state = case
        when access_state = 'blocked' then 'blocked'
        when p_balance_band between 3 and 6 then 'active'
        when trial_ends_at is not null and trial_ends_at > p_checked_at then 'trial'
        else 'balance_required' end,
      balance_usd = null,
      balance_checked_at = p_checked_at,
      updated_at = p_checked_at
  where user_id = p_user_id and ib_verified is true;
end;
$$;
