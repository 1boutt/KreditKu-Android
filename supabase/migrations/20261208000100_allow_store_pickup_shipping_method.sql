ALTER TABLE public.credit_applications
  DROP CONSTRAINT IF EXISTS credit_applications_shipping_method_check;

ALTER TABLE public.credit_applications
  ADD CONSTRAINT credit_applications_shipping_method_check
  CHECK (shipping_method = ANY (ARRAY[
    'JNE (Reguler)'::text,
    'JNT (Reguler)'::text,
    'Lion parcel'::text,
    'Ambil Di Toko'::text
  ]));
