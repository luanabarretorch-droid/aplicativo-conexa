-- CONEXA — campo "O que você busca?" (seleção múltipla)
-- Execute uma única vez no SQL Editor do Supabase.

begin;

alter table public.profiles
  add column if not exists relationship_goals text[] not null default '{}';

alter table public.profiles
  drop constraint if exists profiles_relationship_goals_check;

alter table public.profiles
  add constraint profiles_relationship_goals_check
  check (
    cardinality(relationship_goals) <= 4
    and relationship_goals <@ array['Amizade','Encontros','Relacionamento','Conversas']::text[]
  );

-- Permite que cada pessoa salve e edite somente este novo campo no próprio perfil.
grant insert (id, display_name, gender, orientation, city, bio, avatar_path, updated_at, relationship_goals)
  on public.profiles to authenticated;
grant update (display_name, gender, orientation, city, bio, avatar_path, updated_at, relationship_goals)
  on public.profiles to authenticated;

-- Remove a versão anterior, cuja estrutura de retorno é diferente.
drop function if exists public.list_discoverable_profiles();

-- A descoberta passa a retornar também as intenções escolhidas voluntariamente.
create function public.list_discoverable_profiles()
returns table (
  id uuid,
  display_name text,
  city text,
  bio text,
  relationship_goals text[]
)
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select p.id, p.display_name, p.city, p.bio, p.relationship_goals
  from public.profiles p
  where auth.uid() is not null
    and p.is_visible = true
    and p.id <> auth.uid()
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
    and not exists (
      select 1 from public.likes l
      where l.from_user = auth.uid() and l.to_user = p.id
    )
  order by p.created_at desc
  limit 30;
$$;

revoke all on function public.list_discoverable_profiles() from public, anon;
grant execute on function public.list_discoverable_profiles() to authenticated;

commit;
