-- CONEXA — convites, notificações e proteção do chat
-- Execute este arquivo no SQL Editor do Supabase depois de revisar.
-- A pessoa que convida precisa de pacote ativo. A pessoa convidada recebe
-- notificação mesmo sem pacote, mas só aceita/conversa com pacote ativo.
begin;

create table if not exists public.chat_invites (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (sender_id <> recipient_id)
);

create unique index if not exists chat_invites_one_pending_pair
on public.chat_invites(sender_id, recipient_id)
where status = 'pending';

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null,
  title text not null,
  body text not null,
  invite_id uuid references public.chat_invites(id) on delete cascade,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.chat_invites enable row level security;
alter table public.notifications enable row level security;

drop policy if exists "participants read chat invites" on public.chat_invites;
create policy "participants read chat invites" on public.chat_invites
for select to authenticated
using (sender_id = (select auth.uid()) or recipient_id = (select auth.uid()));

drop policy if exists "users read own notifications" on public.notifications;
create policy "users read own notifications" on public.notifications
for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "users mark own notifications read" on public.notifications;
create policy "users mark own notifications read" on public.notifications
for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- Assinatura válida: plano premium, status ativo e período ainda vigente.
create or replace function public.conexa_has_active_package(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.subscriptions s
    where s.user_id = p_user
      and s.plan = 'premium'
      and s.status = 'active'
      and (s.current_period_end is null or s.current_period_end > now())
  );
$$;

revoke all on function public.conexa_has_active_package(uuid) from public;
grant execute on function public.conexa_has_active_package(uuid) to authenticated;

-- Envia convite. O destinatário recebe notificação mesmo sem assinatura.
create or replace function public.create_chat_invite(target_user uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sender uuid := auth.uid();
  v_invite uuid;
begin
  if v_sender is null then raise exception 'Entre na sua conta para continuar.'; end if;
  if target_user is null or target_user = v_sender then raise exception 'Convite inválido.'; end if;
  if not public.conexa_has_active_package(v_sender) then
    raise exception 'Você precisa de um pacote ativo para enviar convite.';
  end if;
  if not exists (select 1 from public.profiles p where p.id = target_user) then
    raise exception 'Este perfil não está disponível.';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = v_sender and b.blocked_id = target_user)
       or (b.blocker_id = target_user and b.blocked_id = v_sender)
  ) then raise exception 'Não é possível enviar convite para este perfil.'; end if;

  if exists (
    select 1 from public.chat_invites i
    where i.sender_id = v_sender and i.recipient_id = target_user and i.status = 'pending'
  ) then raise exception 'Você já enviou um convite pendente para esta pessoa.'; end if;

  insert into public.chat_invites(sender_id, recipient_id)
  values (v_sender, target_user)
  returning id into v_invite;

  insert into public.notifications(user_id, kind, title, body, invite_id)
  values (target_user, 'chat_invite', 'Novo convite para conversar',
    'Alguém quer iniciar uma conversa com você no CONEXA.', v_invite);

  return v_invite;
end;
$$;

-- Só aceita e cria o vínculo de conversa quando AMBAS as contas têm pacote ativo.
create or replace function public.respond_chat_invite(invite_id uuid, accept boolean)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_invite public.chat_invites%rowtype;
  v_match uuid;
  v_one uuid;
  v_two uuid;
begin
  if v_user is null then raise exception 'Entre na sua conta para continuar.'; end if;

  select * into v_invite
  from public.chat_invites
  where id = invite_id and recipient_id = v_user
  for update;

  if not found then raise exception 'Convite não encontrado.'; end if;
  if v_invite.status <> 'pending' then raise exception 'Este convite já foi respondido.'; end if;

  if not accept then
    update public.chat_invites set status = 'declined', responded_at = now() where id = invite_id;
    insert into public.notifications(user_id, kind, title, body, invite_id)
    values (v_invite.sender_id, 'chat_invite_declined', 'Convite recusado',
      'A pessoa recusou seu convite para conversar.', invite_id);
    return null;
  end if;

  if not public.conexa_has_active_package(v_user) then
    raise exception 'Para aceitar e conversar, você também precisa de um pacote ativo.';
  end if;
  if not public.conexa_has_active_package(v_invite.sender_id) then
    raise exception 'O pacote da outra pessoa não está ativo no momento.';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = v_user and b.blocked_id = v_invite.sender_id)
       or (b.blocker_id = v_invite.sender_id and b.blocked_id = v_user)
  ) then raise exception 'Não é possível abrir conversa com este perfil.'; end if;

  v_one := least(v_user, v_invite.sender_id);
  v_two := greatest(v_user, v_invite.sender_id);

  insert into public.matches(user_one, user_two)
  values (v_one, v_two)
  on conflict (user_one, user_two) do nothing;

  select id into v_match from public.matches
  where user_one = v_one and user_two = v_two;

  update public.chat_invites set status = 'accepted', responded_at = now() where id = invite_id;

  insert into public.notifications(user_id, kind, title, body, invite_id)
  values (v_invite.sender_id, 'chat_invite_accepted', 'Convite aceito',
    'A pessoa aceitou. Vocês já podem conversar enquanto os dois pacotes estiverem ativos.', invite_id);

  return v_match;
end;
$$;

revoke all on function public.create_chat_invite(uuid) from public;
revoke all on function public.respond_chat_invite(uuid, boolean) from public;
grant execute on function public.create_chat_invite(uuid) to authenticated;
grant execute on function public.respond_chat_invite(uuid, boolean) to authenticated;

-- Bloqueia leitura e envio de mensagens se qualquer assinatura expirar/cancelar.
drop policy if exists "match participants read messages" on public.messages;
create policy "match participants read messages" on public.messages
for select to authenticated using (
  exists (
    select 1 from public.matches m
    where m.id = match_id
      and (m.user_one = (select auth.uid()) or m.user_two = (select auth.uid()))
      and public.conexa_has_active_package(m.user_one)
      and public.conexa_has_active_package(m.user_two)
  )
);

drop policy if exists "match participants send messages" on public.messages;
create policy "match participants send messages" on public.messages
for insert to authenticated with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.matches m
    where m.id = match_id
      and (m.user_one = (select auth.uid()) or m.user_two = (select auth.uid()))
      and public.conexa_has_active_package(m.user_one)
      and public.conexa_has_active_package(m.user_two)
  )
);

commit;
