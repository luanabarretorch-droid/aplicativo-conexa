-- CONEXA — esquema inicial do banco Supabase (PostgreSQL)
-- Execute no SQL Editor do projeto Supabase após confirmar a criação.
-- Não contém chaves, senhas ou credenciais.

create extension if not exists pgcrypto;

-- Dados exibidos no perfil público. Não guardar data de nascimento nesta tabela.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 40),
  gender text,
  orientation text,
  city text,
  bio text check (char_length(coalesce(bio,'')) <= 300),
  avatar_path text,
  is_visible boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Data de nascimento fica isolada e só o próprio usuário pode consultá-la.
create table if not exists public.private_user_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  birth_date date not null,
  created_at timestamptz not null default now(),
  constraint private_user_data_adult check (birth_date <= (current_date - interval '18 years')::date)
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

alter table public.profiles enable row level security;
alter table public.private_user_data enable row level security;
alter table public.likes enable row level security;
alter table public.matches enable row level security;
alter table public.messages enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;
alter table public.subscriptions enable row level security;

-- Perfis públicos: usuários autenticados podem descobrir perfis visíveis.
drop policy if exists "profiles visible to authenticated users" on public.profiles;
create policy "profiles visible to authenticated users" on public.profiles
for select to authenticated using (is_visible = true or id = auth.uid());
drop policy if exists "users create own profile" on public.profiles;
create policy "users create own profile" on public.profiles
for insert to authenticated with check (id = auth.uid());
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Data de nascimento: acesso estritamente individual.
drop policy if exists "users manage own private data" on public.private_user_data;
create policy "users manage own private data" on public.private_user_data
for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Curtidas: só o autor cria/remove; participantes consultam as próprias.
drop policy if exists "users read own likes" on public.likes;
create policy "users read own likes" on public.likes
for select to authenticated using (from_user = auth.uid() or to_user = auth.uid());
drop policy if exists "users send own likes" on public.likes;
create policy "users send own likes" on public.likes
for insert to authenticated with check (from_user = auth.uid());
drop policy if exists "users remove own likes" on public.likes;
create policy "users remove own likes" on public.likes
for delete to authenticated using (from_user = auth.uid());

-- Matches: somente participantes podem consultar. Criação será feita por função segura no servidor.
drop policy if exists "participants read matches" on public.matches;
create policy "participants read matches" on public.matches
for select to authenticated using (user_one = auth.uid() or user_two = auth.uid());

-- Mensagens: somente participantes do match leem/enviam; remetente deve ser a conta autenticada.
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

drop policy if exists "users manage own blocks" on public.blocks;
create policy "users manage own blocks" on public.blocks
for all to authenticated using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

drop policy if exists "users read own reports" on public.reports;
create policy "users read own reports" on public.reports
for select to authenticated using (reporter_id = auth.uid());
drop policy if exists "users submit reports" on public.reports;
create policy "users submit reports" on public.reports
for insert to authenticated with check (reporter_id = auth.uid());

-- Assinaturas: consulta individual; alterações apenas por serviço seguro de pagamentos.
drop policy if exists "users read own subscription" on public.subscriptions;
create policy "users read own subscription" on public.subscriptions
for select to authenticated using (user_id = auth.uid());

-- Antes do lançamento: criar função segura de match, moderação administrativa,
-- políticas de Storage para fotos, verificação etária adequada e integração de pagamentos.
