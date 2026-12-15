-- CONEXA — curtidas gratuitas com validação no banco
-- Esta migração prepara o envio seguro de curtidas.
-- Ela NÃO ativa a descoberta de perfis nem torna perfis públicos.
-- Execute no SQL Editor do Supabase somente depois de revisar.

begin;

-- Bloqueia INSERT direto na tabela: curtidas passam pela função validada abaixo.
drop policy if exists "users send own likes" on public.likes;
revoke insert on table public.likes from anon, authenticated;

create or replace function public.send_free_like(target_user uuid)
returns boolean
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
  inserted_count integer := 0;
begin
  if current_user_id is null then
    raise exception 'É necessário entrar na conta para curtir.'
      using errcode = '28000';
  end if;

  if target_user is null or target_user = current_user_id then
    raise exception 'Não é possível curtir este perfil.'
      using errcode = '22023';
  end if;

  -- Os dois perfis precisam estar explicitamente disponíveis para descoberta.
  if not exists (
    select 1 from public.profiles p
    where p.id = current_user_id and p.is_visible = true
  ) or not exists (
    select 1 from public.profiles p
    where p.id = target_user and p.is_visible = true
  ) then
    raise exception 'Este perfil não está disponível para curtidas.'
      using errcode = '42501';
  end if;

  -- Confirma que as duas contas têm data de nascimento cadastrada e são maiores de 18.
  if not exists (
    select 1 from public.private_user_data d
    where d.user_id = current_user_id
      and d.birth_date <= (current_date - interval '18 years')::date
  ) or not exists (
    select 1 from public.private_user_data d
    where d.user_id = target_user
      and d.birth_date <= (current_date - interval '18 years')::date
  ) then
    raise exception 'Curtidas disponíveis somente entre contas verificadas para maiores de 18 anos.'
      using errcode = '42501';
  end if;

  -- Bloqueio em qualquer direção impede a interação.
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = current_user_id and b.blocked_id = target_user)
       or (b.blocker_id = target_user and b.blocked_id = current_user_id)
  ) then
    raise exception 'Não é possível curtir este perfil.'
      using errcode = '42501';
  end if;

  insert into public.likes (from_user, to_user)
  values (current_user_id, target_user)
  on conflict (from_user, to_user) do nothing;

  get diagnostics inserted_count = row_count;
  return inserted_count = 1;
end;
$$;

revoke all on function public.send_free_like(uuid) from public, anon;
grant execute on function public.send_free_like(uuid) to authenticated;

commit;

-- Retorno da função:
-- true  = curtida nova registrada.
-- false = essa curtida já existia.
--
-- A leitura de curtidas recebidas, criação de matches e descoberta de perfis
-- permanecem desativadas até a implementação das respectivas regras de privacidade.
