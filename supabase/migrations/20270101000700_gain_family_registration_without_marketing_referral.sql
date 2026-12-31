-- Allow only the Gain Family registration endpoint to skip the marketing referral.
-- All other applications retain the existing mandatory referral-code flow.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_referral text;
begin
  if coalesce(new.raw_app_meta_data->>'application', '') <> 'gain_family' then
    v_referral := upper(btrim(coalesce(new.raw_user_meta_data->>'referral_code', '')));
    if v_referral = '' then
      raise exception 'Kode marketing wajib diisi.';
    end if;

    update public.marketing_referral_codes
    set used_count = used_count + 1
    where upper(code) = v_referral
      and is_active = true
      and used_count < application_limit
    returning code into v_referral;

    if not found then
      raise exception 'Kode marketing tidak valid atau kuota pengajuan telah habis.';
    end if;
  else
    v_referral := null;
  end if;

  insert into public.profiles(id, full_name, phone, role, referred_by_code)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    coalesce(new.raw_user_meta_data->>'phone', new.phone, ''),
    'customer',
    v_referral
  )
  on conflict(id) do nothing;

  return new;
end;
$function$;
