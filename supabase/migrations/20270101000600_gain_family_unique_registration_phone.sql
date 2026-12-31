-- Enforce one registration phone number per Gain Family auth account.
create or replace function gain_family.set_signup_phone()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, gain_family
as $$
declare
  v_phone text;
begin
  v_phone := nullif(btrim(new.raw_user_meta_data->>'phone_e164'), '');
  if v_phone is not null then
    if v_phone !~ '^\+[1-9][0-9]{7,14}$' then
      raise exception 'Invalid registration phone number' using errcode = '22023';
    end if;
    new.phone := v_phone;
  end if;
  return new;
end;
$$;

drop trigger if exists gain_family_set_signup_phone on auth.users;
create trigger gain_family_set_signup_phone
before insert on auth.users
for each row execute function gain_family.set_signup_phone();

revoke all on function gain_family.set_signup_phone() from public, anon, authenticated;
