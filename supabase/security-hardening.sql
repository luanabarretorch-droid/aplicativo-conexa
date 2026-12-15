-- CONEXA — endurecimento inicial das regras de acesso
-- Execute no SQL Editor do Supabase somente depois de revisar este arquivo.
-- Esta migração fecha temporariamente a descoberta pública de perfis.
-- A descoberta será reaberta por uma VIEW segura após implementar consentimento
-- explícito e seleção dos campos que cada pessoa deseja exibir.

begin;

-- Perfis: por enquanto, cada pessoa só pode consultar o próprio registro.
-- Isso evita expor identidade de gênero, orientação e cidade a todos os usuários.
drop policy if exists "profiles visible to authenticated users" on public.profiles;
drop policy if exists "users read own profile" on public.profiles;
create policy "users read own profile" on public.profiles
for select to authenticated using (id = (select auth.uid()));

drop policy if exists "users create own profile" on public.profiles;
create policy "users create own profile" on public.profiles
for insert to authenticated with check (id = (select auth.uid()));

drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles
for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

-- Dados privados: acesso somente ao próprio usuário.
drop policy if exists "users manage own private data" on public.private_user_data;
create policy "users manage own private data" on public.private_user_data
for all to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- Curtidas: o usuário só consulta as próprias curtidas enviadas.
-- Curtidas recebidas não ficam diretamente expostas.
drop policy if exists "users read own likes" on public.likes;
create policy "users read own likes" on public.likes
for select to authenticated using (from_user = (select auth.uid()));

drop policy if exists "users send own likes" on public.likes;
create policy "users send own likes" on public.likes
for insert to authenticated
with check (
  from_user = (select auth.uid())
  and not exists (
    select 1 from public.blocks b
    where (b.blocker_id = (select auth.uid()) and b.blocked_id = to_user)
       or (b.blocker_id = to_user and b.blocked_id = (select auth.uid()))
  )
);

drop policy if exists "users remove own likes" on public.likes;
create policy "users remove own likes" on public.likes
for delete to authenticated using (from_user = (select auth.uid()));

-- Matches: somente participantes podem consultar.
drop policy if exists "participants read matches" on public.matches;
create policy "participants read matches" on public.matches
for select to authenticated
using (user_one = (select auth.uid()) or user_two = (select auth.uid()));

-- Mensagens: somente participantes podem ler/enviar; não enviar para usuário bloqueado.
drop policy if exists "match participants read messages" on public.messages;
create policy "match participants read messages" on public.messages
for select to authenticated using (
  sender_id = (select auth.uid())
  or exists (
    select 1 from public.matches m
    where m.id = match_id
      and (m.user_one = (select auth.uid()) or m.user_two = (select auth.uid()))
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
  )
  and not exists (
    select 1 from public.matches m
    join public.blocks b
      on (b.blocker_id = m.user_one and b.blocked_id = m.user_two)
      or (b.blocker_id = m.user_two and b.blocked_id = m.user_one)
    where m.id = match_id
  )
);

-- Bloqueios: somente quem bloqueou pode consultar e administrar.
drop policy if exists "users manage own blocks" on public.blocks;
create policy "users manage own blocks" on public.blocks
for all to authenticated
using (blocker_id = (select auth.uid()))
with check (blocker_id = (select auth.uid()));

-- Denúncias: o autor pode enviar e consultar apenas as próprias.
drop policy if exists "users read own reports" on public.reports;
create policy "users read own reports" on public.reports
for select to authenticated using (reporter_id = (select auth.uid()));

drop policy if exists "users submit reports" on public.reports;
create policy "users submit reports" on public.reports
for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and reported_user_id <> (select auth.uid())
);

-- Assinaturas: leitura individual; nenhum usuário pode alterar o próprio plano.
drop policy if exists "users read own subscription" on public.subscriptions;
create policy "users read own subscription" on public.subscriptions
for select to authenticated using (user_id = (select auth.uid()));

commit;

-- IMPORTANTE:
-- Esta é uma etapa inicial, não uma auditoria de segurança completa.
-- Antes do lançamento: criar uma VIEW de descoberta com campos explicitamente
-- autorizados pelo titular, fluxo seguro de matches, moderação administrativa,
-- políticas de Storage, exclusão/exportação de dados, verificação etária e
-- testes de segurança independentes.
