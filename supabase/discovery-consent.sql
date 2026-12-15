-- CONEXA — consentimento de descoberta com campos mínimos
-- Perfis continuam privados por padrão. A descoberta só é ativada por escolha explícita.
-- A função de descoberta retorna somente nome de exibição, cidade e bio.
-- Identidade de gênero, orientação, data de nascimento e caminhos de fotos não são expostos.

begin;

alter table public.profiles
  add column if not exists discovery_consent_at timestamptz;

-- Impede que o aplicativo altere diretamente o sinalizador de visibilidade.
-- Os demais campos usados pelo formulário continuam editáveis pelo próprio usuário.
revoke insert, update on public.profiles from authenticated;
grant insert (id, display_name, gender, orientation, city, bio, avatar_path, updated_at)
  on public.profiles to authenticated;
grant update (display_name, gender, orientation, city, bio, avatar_path, updated_at)
  on public.profiles to authenticated;

create or replace function public.set_profile_discoverability(enabled boolean)
returns boolean
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
begin
  if current_user_id is null then
    raise exception 'Entre na sua conta para alterar a descoberta do perfil.'
      using errcode = '28000';
  end if;

  if enabled then
    if not exists (
      select 1
      from public.private_user_data d
      where d.user_id = current_user_id
        and d.birth_date <= (current_date - interval '18 years')::date
    ) then
      raise exception 'A descoberta está disponível somente para contas com data de nascimento cadastrada para maiores de 18 anos.'
        using errcode = '42501';
    end if;

    update public.profiles
      set is_visible = true,
          discovery_consent_at = now(),
          updated_at = now()
      where id = current_user_id;
  else
    update public.profiles
      set is_visible = false,
          discovery_consent_at = null,
          updated_at = now()
      where id = current_user_id;
  end if;

  if not found then
    raise exception 'Crie seu perfil antes de ativar a descoberta.'
      using errcode = 'P0002';
  end if;

  return enabled;
end;
$$;

revoke all on function public.set_profile_discoverability(boolean) from public, anon;
grant execute on function public.set_profile_discoverability(boolean) to authenticated;

create or replace function public.list_discoverable_profiles()
returns table (
  id uuid,
  display_name text,
  city text,
  bio text
)
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select p.id, p.display_name, p.city, p.bio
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

-- IMPORTANTE:
-- A descoberta continua desligada para todos até cada pessoa ativá-la explicitamente.
-- A lista não revela gênero, orientação, nascimento, avatar nem fotos.
-- A data de nascimento é autodeclarada; isso não equivale a verificação documental de idade.
