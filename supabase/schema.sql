-- CONEXA — esquema inicial do banco Supabase (PostgreSQL)
-- Execute somente no SQL Editor do projeto Supabase depois de criá-lo.
-- Este arquivo não contém chaves, senhas ou credenciais.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 40),
  birth_date date not null,
  gender text,
  orientation text,
  city text,
  bio text check (char_length(coalesce(bio,'')) <= 300),
  avatar_path text,
  is_visible boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_adult_only check (birth_date <= (current_date - interval '18 years')::date)
);

create table if not exists public.likes (
  id uuid primary key default gen_random_uuid(),
  from_user uuid not null references public.profiles(id) on delete cascade,
  to_user uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(from_user,to_user),
  check (from_user <> to_user)
);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  user_one uuid not null references public.profiles(id) on delete cascade,
  user_two uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  check (user_one < user_two),
  unique(user_one,user_two)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),
  check (blocker_id <> blocked_id)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_user_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(reason) between 3 and 1000),
  status text not null default 'pending' check (status in ('pending','reviewing','resolved','dismissed')),
  created_at timestamptz not null default now(),
  check (reporter_id <> reported_user_id)
);

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  plan text not null default 'free' check (plan in ('free','premium')),
  status text not null default 'inactive' check (status in ('inactive','active','past_due','cancelled')),
  current_period_end timestamptz,
  created_at timestamptz not null default now()
);

-- Ative RLS em todas as tabelas: acesso negado por padrão até haver política.
alter table public.profiles enable row level security;
alter table public.likes enable row level security;
alter table public.matches enable row level security;
alter table public.messages enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;
alter table public.subscriptions enable row level security;

-- Perfil: cada pessoa só cria/altera o próprio registro. Perfis visíveis podem ser descobertos.
drop policy if exists "profiles visible to authenticated users" on public.profiles;
create policy "profiles visible to authenticated users" on public.profiles
for select to authenticated using (is_visible = true or id = auth.uid());
drop policy if exists "users create own profile" on public.profiles;
create policy "users create own profile" on public.profiles
for insert to authenticated with check (id = auth.uid());
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Curtidas: cada pessoa só pode registrar e consultar as próprias curtidas recebidas/enviadas.
drop policy if exists "users read own likes" on public.likes;
create policy "users read own likes" on public.likes
for select to authenticated using (from_user = auth.uid() or to_user = auth.uid());
drop policy if exists "users send own likes" on public.likes;
create policy "users send own likes" on public.likes
for insert to authenticated with check (from_user = auth.uid());
drop policy if exists "users remove own likes" on public.likes;
create policy "users remove own likes" on public.likes
for delete to authenticated using (from_user = auth.uid());

-- Matches: somente participantes podem consultar.
drop policy if exists "participants read matches" on public.matches;
create policy "participants read matches" on public.matches
for select to authenticated using (user_one = auth.uid() or user_two = auth.uid());

-- Mensagens: só participantes do match podem ler/enviar, e remetente deve ser o usuário logado.
drop policy if exists "match participants read messages" on public.messages;
create policy "match participants read messages" on public.messages
for select to authenticated using (
  exists (select 1 from public.matches m where m.id = match_id and (m.user_one = auth.uid() or m.user_two = auth.uid()))
);
drop policy if exists "match participants send messages" on public.messages;
create policy "match participants send messages" on public.messages
for insert to authenticated with check (
  sender_id = auth.uid() and exists (
    select 1 from public.matches m where m.id = match_id and (m.user_one = auth.uid() or m.user_two = auth.uid())
  )
);

-- Bloqueios: cada pessoa gerencia somente os bloqueios que criou.
drop policy if exists "users manage own blocks" on public.blocks;
create policy "users manage own blocks" on public.blocks
for all to authenticated using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- Denúncias: usuário envia e consulta somente as próprias denúncias.
drop policy if exists "users read own reports" on public.reports;
create policy "users read own reports" on public.reports
for select to authenticated using (reporter_id = auth.uid());
drop policy if exists "users submit reports" on public.reports;
create policy "users submit reports" on public.reports
for insert to authenticated with check (reporter_id = auth.uid());

-- Assinatura: usuário pode consultar a própria assinatura; alterações devem vir do servidor/pagamento.
drop policy if exists "users read own subscription" on public.subscriptions;
create policy "users read own subscription" on public.subscriptions
for select to authenticated using (user_id = auth.uid());

-- IMPORTANTE: ainda não existe fluxo seguro de criação de matches, moderação administrativa,
-- armazenamento de fotos, pagamentos ou verificação de idade. Implementar no servidor antes do lançamento.
