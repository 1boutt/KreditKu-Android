-- Mitra Sidofast: additive grocery-distributor schema.
-- Existing credit, PayLater, Tipzy, DOKU and customer data are intentionally untouched.

create table if not exists public.grocery_store_profiles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  store_name text not null,
  owner_name text not null default '',
  phone text not null default '',
  address text not null default '',
  province text not null default '',
  city text not null default '',
  district text not null default '',
  subdistrict text not null default '',
  postal_code text not null default '',
  verification_status text not null default 'pending'
    check (verification_status in ('pending','approved','rejected')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists grocery_store_profiles_owner_idx on public.grocery_store_profiles(owner_id);

create table if not exists public.grocery_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  description text not null default '',
  image_path text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.grocery_products (
  id uuid primary key default gen_random_uuid(),
  category_id uuid references public.grocery_categories(id) on delete set null,
  sku text unique,
  barcode text,
  name text not null,
  brand text not null default '',
  description text not null default '',
  unit_name text not null default 'pcs',
  image_path text,
  retail_price numeric(14,2) not null default 0 check (retail_price >= 0),
  cost_price numeric(14,2) not null default 0 check (cost_price >= 0),
  stock_on_hand numeric(14,3) not null default 0 check (stock_on_hand >= 0),
  minimum_stock numeric(14,3) not null default 0 check (minimum_stock >= 0),
  minimum_order_qty numeric(14,3) not null default 1 check (minimum_order_qty > 0),
  weight_kg numeric(10,3) not null default 0 check (weight_kg >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists grocery_products_category_idx on public.grocery_products(category_id);
create index if not exists grocery_products_active_name_idx on public.grocery_products(is_active,name);

create table if not exists public.grocery_product_tier_prices (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.grocery_products(id) on delete cascade,
  min_qty numeric(14,3) not null check (min_qty > 0),
  unit_price numeric(14,2) not null check (unit_price >= 0),
  created_at timestamptz not null default now(),
  unique(product_id,min_qty)
);

create table if not exists public.grocery_suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  contact_name text not null default '',
  phone text not null default '',
  email text not null default '',
  address text not null default '',
  notes text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_warehouses (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  address text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_inventory_movements (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.grocery_products(id),
  warehouse_id uuid references public.grocery_warehouses(id) on delete set null,
  supplier_id uuid references public.grocery_suppliers(id) on delete set null,
  movement_type text not null check (movement_type in ('purchase','sale','return_in','return_out','adjustment','transfer')),
  quantity numeric(14,3) not null check (quantity > 0),
  unit_cost numeric(14,2) not null default 0 check (unit_cost >= 0),
  reference_type text not null default '',
  reference_id uuid,
  notes text not null default '',
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists grocery_inventory_movements_product_date_idx on public.grocery_inventory_movements(product_id,created_at desc);

create table if not exists public.grocery_cart_items (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles(id) on delete cascade,
  product_id uuid not null references public.grocery_products(id),
  quantity numeric(14,3) not null check (quantity > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(customer_id,product_id)
);

create table if not exists public.grocery_orders (
  id uuid primary key default gen_random_uuid(),
  order_number text not null unique,
  customer_id uuid not null references public.profiles(id),
  store_profile_id uuid references public.grocery_store_profiles(id) on delete set null,
  subtotal numeric(14,2) not null default 0 check (subtotal >= 0),
  discount_total numeric(14,2) not null default 0 check (discount_total >= 0),
  shipping_total numeric(14,2) not null default 0 check (shipping_total >= 0),
  grand_total numeric(14,2) not null default 0 check (grand_total >= 0),
  voucher_code text,
  shipping_address_snapshot jsonb not null default '{}'::jsonb,
  shipping_method text not null default '',
  shipping_status text not null default 'awaiting_confirmation',
  order_status text not null default 'pending'
    check (order_status in ('pending','confirmed','processing','packed','shipped','delivered','completed','cancelled','returned')),
  cash_order_id uuid unique references public.cash_purchase_orders(id) on delete set null,
  payment_provider text not null default 'tipzy',
  payment_status text not null default 'unpaid'
    check (payment_status in ('unpaid','pending','paid','failed','refunded','cancelled')),
  tipzy_transaction_id text,
  customer_note text not null default '',
  admin_note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists grocery_orders_customer_date_idx on public.grocery_orders(customer_id,created_at desc);
create index if not exists grocery_orders_status_date_idx on public.grocery_orders(order_status,created_at desc);

create table if not exists public.grocery_order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.grocery_orders(id) on delete cascade,
  product_id uuid references public.grocery_products(id) on delete set null,
  sku_snapshot text not null default '',
  product_name_snapshot text not null,
  unit_snapshot text not null default 'pcs',
  quantity numeric(14,3) not null check (quantity > 0),
  unit_price numeric(14,2) not null check (unit_price >= 0),
  line_total numeric(14,2) not null check (line_total >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_order_status_history (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.grocery_orders(id) on delete cascade,
  old_status text not null default '',
  new_status text not null,
  note text not null default '',
  changed_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists grocery_order_status_history_order_idx on public.grocery_order_status_history(order_id,created_at);

create table if not exists public.grocery_vouchers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  title text not null,
  description text not null default '',
  discount_type text not null check (discount_type in ('fixed','percent')),
  discount_value numeric(14,2) not null check (discount_value > 0),
  max_discount numeric(14,2),
  min_purchase numeric(14,2) not null default 0 check (min_purchase >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  usage_quota integer,
  per_customer_limit integer not null default 1 check (per_customer_limit > 0),
  applicable_product_ids uuid[] not null default '{}',
  applicable_category_ids uuid[] not null default '{}',
  is_active boolean not null default false,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.grocery_voucher_redemptions (
  id uuid primary key default gen_random_uuid(),
  voucher_id uuid not null references public.grocery_vouchers(id),
  customer_id uuid not null references public.profiles(id),
  order_id uuid references public.grocery_orders(id) on delete set null,
  discount_amount numeric(14,2) not null check (discount_amount >= 0),
  redeemed_at timestamptz not null default now()
);
create index if not exists grocery_voucher_redemptions_customer_idx on public.grocery_voucher_redemptions(voucher_id,customer_id);

create table if not exists public.grocery_promotions (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  product_ids uuid[] not null default '{}',
  category_ids uuid[] not null default '{}',
  discount_type text not null check (discount_type in ('fixed','percent')),
  discount_value numeric(14,2) not null check (discount_value > 0),
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.grocery_shipping_zones (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  province text not null default '',
  city text not null default '',
  district text not null default '',
  postal_codes text[] not null default '{}',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_shipping_rates (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.grocery_shipping_zones(id) on delete cascade,
  courier_name text not null,
  service_name text not null default '',
  base_fee numeric(14,2) not null default 0 check (base_fee >= 0),
  per_kg_fee numeric(14,2) not null default 0 check (per_kg_fee >= 0),
  free_shipping_minimum numeric(14,2),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_delivery_slots (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid references public.grocery_shipping_zones(id) on delete cascade,
  label text not null,
  starts_at time not null,
  ends_at time not null,
  capacity integer,
  is_active boolean not null default true
);

create table if not exists public.grocery_return_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.grocery_orders(id),
  customer_id uuid not null references public.profiles(id),
  reason text not null,
  description text not null default '',
  evidence_paths text[] not null default '{}',
  status text not null default 'submitted'
    check (status in ('submitted','reviewing','approved','rejected','received','refunded','closed')),
  admin_note text not null default '',
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.grocery_admin_settings (
  setting_key text primary key,
  setting_value jsonb not null default '{}'::jsonb,
  description text not null default '',
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);

-- RLS on every exposed table.
do $$
declare t text;
begin
  foreach t in array array[
    'grocery_store_profiles','grocery_categories','grocery_products',
    'grocery_product_tier_prices','grocery_suppliers','grocery_warehouses',
    'grocery_inventory_movements','grocery_cart_items','grocery_orders',
    'grocery_order_items','grocery_order_status_history','grocery_vouchers',
    'grocery_voucher_redemptions','grocery_promotions','grocery_shipping_zones',
    'grocery_shipping_rates','grocery_delivery_slots','grocery_return_requests',
    'grocery_admin_settings'
  ] loop
    execute format('alter table public.%I enable row level security',t);
  end loop;
end $$;

revoke all privileges on table public.grocery_store_profiles, public.grocery_categories, public.grocery_products, public.grocery_product_tier_prices, public.grocery_suppliers, public.grocery_warehouses, public.grocery_inventory_movements, public.grocery_cart_items, public.grocery_orders, public.grocery_order_items, public.grocery_order_status_history, public.grocery_vouchers, public.grocery_voucher_redemptions, public.grocery_promotions, public.grocery_shipping_zones, public.grocery_shipping_rates, public.grocery_delivery_slots, public.grocery_return_requests, public.grocery_admin_settings from anon, authenticated;

-- Catalog data is readable to shoppers; only admins can modify it.
create policy "grocery categories anon read active" on public.grocery_categories
for select to anon using (is_active);
create policy "grocery categories signed in read active or admin" on public.grocery_categories
for select to authenticated using (is_active or private.is_admin());
create policy "grocery categories admin manage" on public.grocery_categories
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery products anon read active" on public.grocery_products
for select to anon using (is_active);
create policy "grocery products signed in read active or admin" on public.grocery_products
for select to authenticated using (is_active or private.is_admin());
create policy "grocery products admin manage" on public.grocery_products
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery tier prices anon read active" on public.grocery_product_tier_prices
for select to anon using (exists(select 1 from public.grocery_products p where p.id=product_id and p.is_active));
create policy "grocery tier prices signed in read active or admin" on public.grocery_product_tier_prices
for select to authenticated using (exists(select 1 from public.grocery_products p where p.id=product_id and p.is_active) or private.is_admin());
create policy "grocery tier prices admin manage" on public.grocery_product_tier_prices
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery stores own or admin read" on public.grocery_store_profiles
for select to authenticated using (owner_id=(select auth.uid()) or private.is_admin());
create policy "grocery stores own create" on public.grocery_store_profiles
for insert to authenticated with check (owner_id=(select auth.uid()));
create policy "grocery stores owner update" on public.grocery_store_profiles
for update to authenticated using (owner_id=(select auth.uid()))
with check (owner_id=(select auth.uid()));
create policy "grocery stores admin update" on public.grocery_store_profiles
for update to authenticated using (private.is_admin())
with check (private.is_admin());

create policy "grocery cart own manage" on public.grocery_cart_items
for all to authenticated using (customer_id=(select auth.uid()))
with check (customer_id=(select auth.uid()));

create policy "grocery orders own or admin read" on public.grocery_orders
for select to authenticated using (customer_id=(select auth.uid()) or private.is_admin());
create policy "grocery orders admin manage" on public.grocery_orders
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery order items own or admin read" on public.grocery_order_items
for select to authenticated using (exists(select 1 from public.grocery_orders o where o.id=order_id and (o.customer_id=(select auth.uid()) or private.is_admin())));
create policy "grocery order items admin manage" on public.grocery_order_items
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery order history own or admin read" on public.grocery_order_status_history
for select to authenticated using (exists(select 1 from public.grocery_orders o where o.id=order_id and (o.customer_id=(select auth.uid()) or private.is_admin())));
create policy "grocery order history admin manage" on public.grocery_order_status_history
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery vouchers anon active read" on public.grocery_vouchers
for select to anon using (is_active and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now()));
create policy "grocery vouchers signed in active read or admin" on public.grocery_vouchers
for select to authenticated using ((is_active and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now())) or private.is_admin());
create policy "grocery vouchers admin manage" on public.grocery_vouchers
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery voucher redemptions own read" on public.grocery_voucher_redemptions
for select to authenticated using (customer_id=(select auth.uid()) or private.is_admin());
create policy "grocery voucher redemptions admin manage" on public.grocery_voucher_redemptions
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery promotions anon active read" on public.grocery_promotions
for select to anon using (is_active and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now()));
create policy "grocery promotions signed in active read or admin" on public.grocery_promotions
for select to authenticated using ((is_active and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>=now())) or private.is_admin());
create policy "grocery promotions admin manage" on public.grocery_promotions
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery shipping zones anon active read" on public.grocery_shipping_zones
for select to anon using (is_active);
create policy "grocery shipping zones signed in active read or admin" on public.grocery_shipping_zones
for select to authenticated using (is_active or private.is_admin());
create policy "grocery shipping zones admin manage" on public.grocery_shipping_zones
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery shipping rates anon active read" on public.grocery_shipping_rates
for select to anon using (is_active and exists(select 1 from public.grocery_shipping_zones z where z.id=zone_id and z.is_active));
create policy "grocery shipping rates signed in active read or admin" on public.grocery_shipping_rates
for select to authenticated using ((is_active and exists(select 1 from public.grocery_shipping_zones z where z.id=zone_id and z.is_active)) or private.is_admin());
create policy "grocery shipping rates admin manage" on public.grocery_shipping_rates
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery delivery slots anon active read" on public.grocery_delivery_slots
for select to anon using (is_active);
create policy "grocery delivery slots signed in active read or admin" on public.grocery_delivery_slots
for select to authenticated using (is_active or private.is_admin());
create policy "grocery delivery slots admin manage" on public.grocery_delivery_slots
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery returns own read create" on public.grocery_return_requests
for select to authenticated using (customer_id=(select auth.uid()) or private.is_admin());
create policy "grocery returns own create" on public.grocery_return_requests
for insert to authenticated with check (customer_id=(select auth.uid()) and status='submitted');
create policy "grocery returns admin manage" on public.grocery_return_requests
for all to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "grocery suppliers admin manage" on public.grocery_suppliers
for all to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "grocery warehouses admin manage" on public.grocery_warehouses
for all to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "grocery inventory admin manage" on public.grocery_inventory_movements
for all to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "grocery settings admin manage" on public.grocery_admin_settings
for all to authenticated using (private.is_admin()) with check (private.is_admin());

grant select on public.grocery_categories, public.grocery_products,
  public.grocery_product_tier_prices, public.grocery_vouchers,
  public.grocery_promotions, public.grocery_shipping_zones,
  public.grocery_shipping_rates, public.grocery_delivery_slots
to anon, authenticated;
grant select, insert, update, delete on public.grocery_store_profiles,
  public.grocery_cart_items, public.grocery_orders, public.grocery_order_items,
  public.grocery_order_status_history, public.grocery_voucher_redemptions,
  public.grocery_return_requests, public.grocery_suppliers, public.grocery_warehouses,
  public.grocery_inventory_movements, public.grocery_admin_settings
to authenticated;
grant update (store_name, owner_name, phone, address, province, city, district, subdistrict, postal_code, updated_at)
on public.grocery_store_profiles to authenticated;
grant insert, update, delete on public.grocery_categories, public.grocery_products,
  public.grocery_product_tier_prices, public.grocery_vouchers,
  public.grocery_promotions, public.grocery_shipping_zones,
  public.grocery_shipping_rates, public.grocery_delivery_slots
to authenticated;

insert into public.grocery_categories(name,slug,sort_order) values
 ('Beras & Minyak','beras-minyak',1),
 ('Gula, Tepung & Bahan Kue','gula-tepung-bahan-kue',2),
 ('Mie & Makanan Instan','mie-makanan-instan',3),
 ('Minuman','minuman',4),
 ('Susu & Produk Olahan','susu-produk-olahan',5),
 ('Makanan Kaleng & Bumbu','makanan-kaleng-bumbu',6),
 ('Sabun & Perawatan','sabun-perawatan',7),
 ('Kebutuhan Rumah Tangga','kebutuhan-rumah-tangga',8),
 ('Rokok & Produk Tembakau','rokok-produk-tembakau',9),
 ('Air Mineral','air-mineral',10),
 ('Camilan','camilan',11),
 ('Lainnya','lainnya',12)
on conflict (slug) do nothing;

insert into public.grocery_admin_settings(setting_key,setting_value,description) values
 ('order_workflow', '{"pending":["confirmed","cancelled"],"confirmed":["processing","cancelled"],"processing":["packed","cancelled"],"packed":["shipped"],"shipped":["delivered"],"delivered":["completed","returned"],"completed":[],"cancelled":[],"returned":[]}','Status dan transisi pesanan yang dapat dikelola admin'),
 ('voucher_rules', '{"allow_fixed":true,"allow_percent":true,"stackable":false}','Aturan voucher dan diskon'),
 ('shipping_defaults', '{"default_courier":"Kurir Mitra Sidofast","free_shipping_minimum":0}','Pengaturan awal ongkir'),
 ('store_rules', '{"minimum_order":1,"allow_reorder":true}','Aturan toko dan pemesanan')
on conflict (setting_key) do nothing;

-- Link Tipzy's existing cash-purchase callback to the distributor order.
-- The existing Tipzy endpoints, transaction tables and callback function remain unchanged.
create or replace function public.sync_grocery_order_after_cash_payment()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.payment_status = 'paid'
     and old.payment_status is distinct from new.payment_status then
    update public.grocery_orders
       set payment_status='paid',
           updated_at=coalesce(new.paid_at,now())
     where cash_order_id=new.id
       and payment_status in ('unpaid','pending');
  end if;
  return new;
end;
$$;
drop trigger if exists sync_grocery_order_after_cash_payment on public.cash_purchase_orders;
create trigger sync_grocery_order_after_cash_payment
after update of payment_status on public.cash_purchase_orders
for each row execute function public.sync_grocery_order_after_cash_payment();

create or replace function public.guard_grocery_store_profile_owner_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.owner_id=(select auth.uid()) and not private.is_admin() then
    new.owner_id := old.owner_id;
    new.verification_status := old.verification_status;
    new.is_active := old.is_active;
  end if;
  return new;
end;
$$;
drop trigger if exists guard_grocery_store_profile_owner_update on public.grocery_store_profiles;
create trigger guard_grocery_store_profile_owner_update
before update on public.grocery_store_profiles
for each row execute function public.guard_grocery_store_profile_owner_update();

create or replace function public.deduct_grocery_stock_after_payment()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_line record;
begin
  if new.payment_status='paid' and old.payment_status is distinct from new.payment_status then
    for v_line in select product_id,quantity from public.grocery_order_items where order_id=new.id and product_id is not null loop
      update public.grocery_products set stock_on_hand=greatest(0,stock_on_hand-v_line.quantity),updated_at=now()
       where id=v_line.product_id;
      insert into public.grocery_inventory_movements(product_id,movement_type,quantity,unit_cost,reference_type,reference_id,notes)
      values(v_line.product_id,'sale',v_line.quantity,0,'grocery_order',new.id,'Pengurangan stok setelah pembayaran Tipzy berhasil');
    end loop;
    update public.grocery_orders set shipping_status='processing' where id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists deduct_grocery_stock_after_payment on public.grocery_orders;
create trigger deduct_grocery_stock_after_payment after update of payment_status on public.grocery_orders
for each row execute function public.deduct_grocery_stock_after_payment();

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('grocery-product-images','grocery-product-images',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=true,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists "grocery product images public read" on storage.objects;
create policy "grocery product images public read" on storage.objects for select to anon,authenticated using(bucket_id='grocery-product-images');
drop policy if exists "grocery product images admin insert" on storage.objects;
create policy "grocery product images admin insert" on storage.objects for insert to authenticated with check(bucket_id='grocery-product-images' and private.is_admin());
drop policy if exists "grocery product images admin update" on storage.objects;
create policy "grocery product images admin update" on storage.objects for update to authenticated using(bucket_id='grocery-product-images' and private.is_admin()) with check(bucket_id='grocery-product-images' and private.is_admin());
drop policy if exists "grocery product images admin delete" on storage.objects;
create policy "grocery product images admin delete" on storage.objects for delete to authenticated using(bucket_id='grocery-product-images' and private.is_admin());

-- Consolidate RLS admin policies to avoid overlapping SELECT policies.
drop policy if exists "grocery categories admin manage" on public.grocery_categories;
create policy "grocery categories admin insert" on public.grocery_categories for insert to authenticated with check(private.is_admin());
create policy "grocery categories admin update" on public.grocery_categories for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery categories admin delete" on public.grocery_categories for delete to authenticated using(private.is_admin());
drop policy if exists "grocery products admin manage" on public.grocery_products;
create policy "grocery products admin insert" on public.grocery_products for insert to authenticated with check(private.is_admin());
create policy "grocery products admin update" on public.grocery_products for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery products admin delete" on public.grocery_products for delete to authenticated using(private.is_admin());
drop policy if exists "grocery tier prices admin manage" on public.grocery_product_tier_prices;
create policy "grocery tier prices admin insert" on public.grocery_product_tier_prices for insert to authenticated with check(private.is_admin());
create policy "grocery tier prices admin update" on public.grocery_product_tier_prices for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery tier prices admin delete" on public.grocery_product_tier_prices for delete to authenticated using(private.is_admin());
drop policy if exists "grocery stores owner update" on public.grocery_store_profiles;
drop policy if exists "grocery stores admin update" on public.grocery_store_profiles;
create policy "grocery stores owner or admin update" on public.grocery_store_profiles for update to authenticated using(owner_id=(select auth.uid()) or private.is_admin()) with check(owner_id=(select auth.uid()) or private.is_admin());
drop policy if exists "grocery orders admin manage" on public.grocery_orders;
create policy "grocery orders admin insert" on public.grocery_orders for insert to authenticated with check(private.is_admin());
create policy "grocery orders admin update" on public.grocery_orders for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery orders admin delete" on public.grocery_orders for delete to authenticated using(private.is_admin());
drop policy if exists "grocery order items admin manage" on public.grocery_order_items;
create policy "grocery order items admin insert" on public.grocery_order_items for insert to authenticated with check(private.is_admin());
create policy "grocery order items admin update" on public.grocery_order_items for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery order items admin delete" on public.grocery_order_items for delete to authenticated using(private.is_admin());
drop policy if exists "grocery order history admin manage" on public.grocery_order_status_history;
create policy "grocery order history admin insert" on public.grocery_order_status_history for insert to authenticated with check(private.is_admin());
create policy "grocery order history admin update" on public.grocery_order_status_history for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery order history admin delete" on public.grocery_order_status_history for delete to authenticated using(private.is_admin());
drop policy if exists "grocery vouchers admin manage" on public.grocery_vouchers;
create policy "grocery vouchers admin insert" on public.grocery_vouchers for insert to authenticated with check(private.is_admin());
create policy "grocery vouchers admin update" on public.grocery_vouchers for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery vouchers admin delete" on public.grocery_vouchers for delete to authenticated using(private.is_admin());
drop policy if exists "grocery voucher redemptions admin manage" on public.grocery_voucher_redemptions;
create policy "grocery voucher redemptions admin insert" on public.grocery_voucher_redemptions for insert to authenticated with check(private.is_admin());
create policy "grocery voucher redemptions admin update" on public.grocery_voucher_redemptions for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery voucher redemptions admin delete" on public.grocery_voucher_redemptions for delete to authenticated using(private.is_admin());
drop policy if exists "grocery promotions admin manage" on public.grocery_promotions;
create policy "grocery promotions admin insert" on public.grocery_promotions for insert to authenticated with check(private.is_admin());
create policy "grocery promotions admin update" on public.grocery_promotions for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery promotions admin delete" on public.grocery_promotions for delete to authenticated using(private.is_admin());
drop policy if exists "grocery shipping zones admin manage" on public.grocery_shipping_zones;
create policy "grocery shipping zones admin insert" on public.grocery_shipping_zones for insert to authenticated with check(private.is_admin());
create policy "grocery shipping zones admin update" on public.grocery_shipping_zones for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery shipping zones admin delete" on public.grocery_shipping_zones for delete to authenticated using(private.is_admin());
drop policy if exists "grocery shipping rates admin manage" on public.grocery_shipping_rates;
create policy "grocery shipping rates admin insert" on public.grocery_shipping_rates for insert to authenticated with check(private.is_admin());
create policy "grocery shipping rates admin update" on public.grocery_shipping_rates for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery shipping rates admin delete" on public.grocery_shipping_rates for delete to authenticated using(private.is_admin());
drop policy if exists "grocery delivery slots admin manage" on public.grocery_delivery_slots;
create policy "grocery delivery slots admin insert" on public.grocery_delivery_slots for insert to authenticated with check(private.is_admin());
create policy "grocery delivery slots admin update" on public.grocery_delivery_slots for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery delivery slots admin delete" on public.grocery_delivery_slots for delete to authenticated using(private.is_admin());
drop policy if exists "grocery returns admin manage" on public.grocery_return_requests;
drop policy if exists "grocery returns own create" on public.grocery_return_requests;
create policy "grocery returns own or admin create" on public.grocery_return_requests for insert to authenticated with check((customer_id=(select auth.uid()) and status='submitted') or private.is_admin());
create policy "grocery returns admin update" on public.grocery_return_requests for update to authenticated using(private.is_admin()) with check(private.is_admin());
create policy "grocery returns admin delete" on public.grocery_return_requests for delete to authenticated using(private.is_admin());
