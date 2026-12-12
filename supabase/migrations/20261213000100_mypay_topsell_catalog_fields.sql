-- MyPay catalog unification: additive TopSell metadata.
-- Existing product rows and existing app queries remain compatible.
alter table public.products
  add column if not exists sku text,
  add column if not exists category text,
  add column if not exists compare_at_price numeric,
  add column if not exists slug text,
  add column if not exists product_url text,
  add column if not exists external_image_url text,
  add column if not exists source_system text,
  add column if not exists source_original_id text;

create unique index if not exists products_source_original_id_uidx
  on public.products (source_system, source_original_id)
  where source_system is not null and source_original_id is not null;

create unique index if not exists products_source_sku_uidx
  on public.products (source_system, sku)
  where source_system is not null and sku is not null;

comment on column public.products.source_system is
  'Origin system for imported catalog items, e.g. topsell.';
comment on column public.products.source_original_id is
  'Stable source-system product identifier used for idempotent imports.';
comment on column public.products.external_image_url is
  'External catalog image URL used until the image is copied into private project storage.';
