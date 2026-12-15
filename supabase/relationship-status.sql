-- CONEXA: adicionar status de relacionamento ao perfil
alter table public.profiles
add column if not exists relationship_status text;

comment on column public.profiles.relationship_status is
'Status de relacionamento escolhido voluntariamente pela pessoa usuária.';
