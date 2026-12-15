-- CONEXA — compartilhamento autorizado da galeria íntima
-- Execute no SQL Editor do Supabase somente depois de conferir que está no projeto CONEXA.
-- As fotos continuam privadas. O destinatário só poderá gerar um link temporário
-- depois que a proprietária aprovar o compartilhamento.

begin;

create table if not exists public.intimate_photo_shares (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  object_path text not null,
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','revoked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint intimate_share_not_self check (owner_id <> recipient_id),
  constraint intimate_share_path check (
    object_path like owner_id::text || '/intimate/%'
  ),
  constraint intimate_share_unique unique (owner_id, recipient_id, object_path)
);

alter table public.intimate_photo_shares enable row level security;

revoke all on public.intimate_photo_shares from anon;
revoke all on public.intimate_photo_shares from authenticated;
grant select, insert on public.intimate_photo_shares to authenticated;
grant update (status) on public.intimate_photo_shares to authenticated;

drop policy if exists "intimate shares visible to participants" on public.intimate_photo_shares;
create policy "intimate shares visible to participants"
on public.intimate_photo_shares
for select to authenticated
using (owner_id = (select auth.uid()) or recipient_id = (select auth.uid()));

drop policy if exists "owners request intimate photo shares" on public.intimate_photo_shares;
create policy "owners request intimate photo shares"
on public.intimate_photo_shares
for insert to authenticated
with check (
  owner_id = (select auth.uid())
  and recipient_id <> (select auth.uid())
  and status = 'pending'
  and exists (
    select 1 from storage.objects o
    where o.bucket_id = 'conexa-photos'
      and o.name = object_path
      and (storage.foldername(o.name))[1] = (select auth.uid())::text
      and (storage.foldername(o.name))[2] = 'intimate'
  )
);

drop policy if exists "recipients respond to intimate photo shares" on public.intimate_photo_shares;
create policy "recipients respond to intimate photo shares"
on public.intimate_photo_shares
for update to authenticated
using (recipient_id = (select auth.uid()) and status = 'pending')
with check (
  recipient_id = (select auth.uid())
  and status in ('approved','rejected')
);

drop policy if exists "owners revoke intimate photo shares" on public.intimate_photo_shares;
create policy "owners revoke intimate photo shares"
on public.intimate_photo_shares
for update to authenticated
using (owner_id = (select auth.uid()) and status in ('pending','approved'))
with check (owner_id = (select auth.uid()) and status = 'revoked');

-- Mantém a leitura das fotos íntimas restrita à proprietária ou à pessoa
-- que recebeu autorização aprovada. Fotos comuns continuam privadas para terceiros.
drop policy if exists "conexa users read own photos" on storage.objects;
create policy "conexa users read own photos"
on storage.objects for select to authenticated
using (
  bucket_id = 'conexa-photos'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or exists (
      select 1
      from public.intimate_photo_shares s
      where s.object_path = storage.objects.name
        and s.recipient_id = (select auth.uid())
        and s.status = 'approved'
        and (storage.foldername(storage.objects.name))[2] = 'intimate'
    )
  )
);

commit;

-- Importante:
-- A interface de pedir, aprovar, rejeitar e revogar compartilhamentos ainda precisa
-- ser conectada a esta tabela antes de liberar a função no aplicativo.
-- Links assinados são temporários, mas não impedem capturas de tela.
