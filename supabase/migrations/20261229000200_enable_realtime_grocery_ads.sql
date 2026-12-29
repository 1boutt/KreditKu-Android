-- Enable live refresh of member ad carousels when admins publish or edit ads.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'grocery_ads'
  ) then
    alter publication supabase_realtime add table public.grocery_ads;
  end if;
end $$;
