-- Dynamic advertisements, saved delivery addresses, and voucher/promotion terms.
alter table public.grocery_vouchers add column if not exists terms_conditions text not null default '';
alter table public.grocery_promotions add column if not exists terms_conditions text not null default '';

create table if not exists public.grocery_customer_addresses (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete cascade,
  recipient_name text not null,
  recipient_phone text not null,
  street text not null,
  province text not null default '',
  city text not null,
  district text not null default '',
  subdistrict text not null default '',
  postal_code text not null default '',
  address_label text not null default 'Rumah',
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.grocery_customer_addresses enable row level security;
create policy "grocery addresses own read or admin" on public.grocery_customer_addresses for select to authenticated using (customer_id = (select auth.uid()) or private.is_admin());
create policy "grocery addresses own insert or admin" on public.grocery_customer_addresses for insert to authenticated with check (customer_id = (select auth.uid()) or private.is_admin());
create policy "grocery addresses own update or admin" on public.grocery_customer_addresses for update to authenticated using (customer_id = (select auth.uid()) or private.is_admin()) with check (customer_id = (select auth.uid()) or private.is_admin());
create policy "grocery addresses own delete or admin" on public.grocery_customer_addresses for delete to authenticated using (customer_id = (select auth.uid()) or private.is_admin());

create table if not exists public.grocery_ads (
  id uuid primary key default gen_random_uuid(),
  title text not null default '',
  image_path text not null,
  placement text not null check (placement in ('home','signup','both')),
  target_url text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  starts_at timestamptz,
  ends_at timestamptz,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.grocery_ads enable row level security;
create policy "grocery ads anon active read" on public.grocery_ads for select to anon using (is_active and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at >= now()));
create policy "grocery ads authenticated active read or admin" on public.grocery_ads for select to authenticated using ((is_active and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at >= now())) or private.is_admin());
create policy "grocery ads admin insert" on public.grocery_ads for insert to authenticated with check (private.is_admin());
create policy "grocery ads admin update" on public.grocery_ads for update to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "grocery ads admin delete" on public.grocery_ads for delete to authenticated using (private.is_admin());

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('grocery-ad-images','grocery-ad-images',true,10485760,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=true,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
create policy "grocery ad images public read" on storage.objects for select to anon,authenticated using (bucket_id='grocery-ad-images');
create policy "grocery ad images admin insert" on storage.objects for insert to authenticated with check (bucket_id='grocery-ad-images' and private.is_admin());
create policy "grocery ad images admin update" on storage.objects for update to authenticated using (bucket_id='grocery-ad-images' and private.is_admin()) with check (bucket_id='grocery-ad-images' and private.is_admin());
create policy "grocery ad images admin delete" on storage.objects for delete to authenticated using (bucket_id='grocery-ad-images' and private.is_admin());
