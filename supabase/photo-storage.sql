-- CONEXA — armazenamento privado de fotos
-- Execute no SQL Editor do Supabase. O bucket permanece privado.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('conexa-photos', 'conexa-photos', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public = false,
    file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "conexa users read own photos" on storage.objects;
create policy "conexa users read own photos"
on storage.objects for select to authenticated
using (bucket_id = 'conexa-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "conexa users upload own photos" on storage.objects;
create policy "conexa users upload own photos"
on storage.objects for insert to authenticated
with check (bucket_id = 'conexa-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "conexa users update own photos" on storage.objects;
create policy "conexa users update own photos"
on storage.objects for update to authenticated
using (bucket_id = 'conexa-photos' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'conexa-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "conexa users delete own photos" on storage.objects;
create policy "conexa users delete own photos"
on storage.objects for delete to authenticated
using (bucket_id = 'conexa-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
