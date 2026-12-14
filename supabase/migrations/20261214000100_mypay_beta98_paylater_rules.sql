-- MyPay Beta 98: flat interest, full-price limit reservation, and default approved-customer limit.
-- Apply this migration to the active MyPay Supabase project before releasing Beta 98.

update public.products
set down_payment = round(cash_price * 0.25, 0),
    monthly_flat_interest = 1.6;

update public.product_variants
set down_payment = round(cash_price * 0.25, 0);

with latest_verification as (
  select distinct on (customer_id) customer_id, status
  from public.customer_verifications
  order by customer_id, updated_at desc nulls last, created_at desc
), eligible_customers as (
  select customer_id
  from latest_verification
  where status = 'approved'
)
insert into public.paylater_accounts
  (customer_id, credit_limit, used_limit, status, source, assigned_at, updated_at)
select e.customer_id, 6500000, 0, 'active', 'admin_assigned', now(), now()
from eligible_customers e
where not exists (
  select 1 from public.paylater_accounts p
  where p.customer_id = e.customer_id and p.credit_limit > 0
)
on conflict (customer_id) do update
set credit_limit = 6500000,
    status = 'active',
    source = 'admin_assigned',
    assigned_at = now(),
    updated_at = now()
where public.paylater_accounts.credit_limit <= 0;

create or replace function public.create_paylater_purchase_order(
  p_customer_id uuid,
  p_product_id uuid,
  p_variant_id uuid,
  p_merchant_name text,
  p_tenor_months integer,
  p_shipping jsonb
)
returns public.cash_purchase_orders
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_account public.paylater_accounts%rowtype;
  v_product public.products%rowtype;
  v_variant public.product_variants%rowtype;
  v_price numeric;
  v_dp numeric;
  v_financed numeric;
  v_interest_rate numeric;
  v_monthly numeric;
  v_order public.cash_purchase_orders%rowtype;
  v_number text;
  v_allowed integer[];
  v_ship text;
  v_recipient text;
  v_phone text;
  v_street text;
  v_rt_rw text;
  v_kel text;
  v_kec text;
  v_city text;
  v_postal text;
begin
  if p_customer_id is null or p_product_id is null then
    raise exception 'Data pelanggan atau produk tidak valid';
  end if;
  if p_tenor_months not in (3,6,9,12,18,24) then
    raise exception 'Tenor tidak tersedia';
  end if;
  v_ship := coalesce(p_shipping->>'shipping_method','');
  if v_ship not in ('Pengiriman standar','Pengiriman instan') then
    raise exception 'Pilih metode pengiriman';
  end if;

  v_recipient := btrim(coalesce(p_shipping->>'recipient_name',''));
  v_phone := btrim(coalesce(p_shipping->>'recipient_phone',''));
  v_street := btrim(coalesce(p_shipping->>'shipping_street',''));
  v_rt_rw := btrim(coalesce(p_shipping->>'shipping_rt_rw',''));
  v_kel := btrim(coalesce(p_shipping->>'shipping_kelurahan',''));
  v_kec := btrim(coalesce(p_shipping->>'shipping_kecamatan',''));
  v_city := btrim(coalesce(p_shipping->>'shipping_city',''));
  v_postal := btrim(coalesce(p_shipping->>'shipping_postal_code',''));
  if v_recipient='' or v_phone='' or v_street='' or v_rt_rw='' or v_kel='' or v_kec='' or v_city='' or v_postal='' then
    raise exception 'Lengkapi seluruh alamat pengiriman';
  end if;

  select * into v_account
  from public.paylater_accounts
  where customer_id=p_customer_id
  for update;
  if not found or v_account.status<>'active' then
    raise exception 'Limit MyPay PayLater belum aktif';
  end if;

  select * into v_product
  from public.products
  where id=p_product_id and is_active=true;
  if not found then raise exception 'Produk tidak tersedia'; end if;

  v_price := v_product.cash_price;
  v_interest_rate := 1.6;
  v_allowed := v_product.available_tenors;

  if not (p_tenor_months=any(v_allowed)) then
    raise exception 'Tenor tidak tersedia untuk produk ini';
  end if;

  if p_variant_id is not null then
    select * into v_variant
    from public.product_variants
    where id=p_variant_id and product_id=p_product_id and is_active=true
    for update;
    if not found or v_variant.stock<=0 then
      raise exception 'Varian produk tidak tersedia atau stok habis';
    end if;
    v_price := v_variant.cash_price;
  elsif v_product.stock<=0 then
    raise exception 'Stok produk tidak tersedia';
  end if;

  -- Uang muka dibayar terpisah, tetapi seluruh harga produk menggunakan limit PayLater.
  v_dp := round(v_price*0.25,0);
  if v_dp<=0 or v_dp>=v_price then
    raise exception 'Harga produk tidak valid untuk uang muka 25 persen';
  end if;

  v_financed := v_price-v_dp;
  if v_account.credit_limit-v_account.used_limit<v_price then
    raise exception 'Limit MyPay PayLater tidak mencukupi untuk seluruh harga produk';
  end if;
  v_monthly := round((v_financed+(v_financed*v_interest_rate/100*p_tenor_months))/p_tenor_months,0);
  v_number := 'MP'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));

  insert into public.cash_purchase_orders (
    order_number,customer_id,product_id,product_brand,product_model,unit_price,
    recipient_name,recipient_phone,shipping_street,shipping_rt_rw,shipping_kelurahan,shipping_kecamatan,
    shipping_city,shipping_postal_code,shipping_method,shipping_insurance,payment_status,shipping_status,
    merchant_name,product_variant_id,product_variant_snapshot,purchase_type,down_payment_amount,tenor_months,
    financed_amount,monthly_installment,limit_reserved_amount
  ) values (
    v_number,p_customer_id,p_product_id,v_product.brand,v_product.model,v_price,
    v_recipient,v_phone,v_street,v_rt_rw,v_kel,v_kec,
    v_city,v_postal,v_ship,false,
    'pending','Menunggu pembayaran uang muka',
    coalesce(nullif(p_merchant_name,''),'MyPay'),p_variant_id,
    case when p_variant_id is null then '{}'::jsonb
      else jsonb_build_object('id',v_variant.id,'sku',v_variant.sku,'color',v_variant.color,
        'ram',v_variant.ram,'storage',v_variant.storage,'cash_price',v_price,'down_payment',v_dp)
    end,
    'paylater',v_dp,p_tenor_months,v_financed,v_monthly,v_price
  ) returning * into v_order;

  update public.paylater_accounts
  set used_limit=used_limit+v_price,updated_at=now()
  where customer_id=p_customer_id;

  return v_order;
end;
$function$;
