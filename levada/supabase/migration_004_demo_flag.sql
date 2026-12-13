-- =====================================================================
-- LEVADA · migração 004 — marcador de dados de demonstração
-- Correr UMA vez antes de seed_demo.sql.
-- Os dados gerados ficam marcados com is_seed = true, para se poderem
-- identificar (exportação CSV) e apagar com remove_demo.sql.
-- =====================================================================

alter table public.profiles add column if not exists is_seed boolean not null default false;
alter table public.events   add column if not exists is_seed boolean not null default false;
alter table public.teams    add column if not exists is_seed boolean not null default false;

create or replace function public.has_seed_data()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where is_seed)
$$;
revoke execute on function public.has_seed_data() from public;
grant execute on function public.has_seed_data() to anon, authenticated;

-- A exportação passa a dizer se cada evento é de demonstração
drop view if exists public.events_export;
create view public.events_export with (security_invoker = true) as
  select e.id, e.created_at, e.type, e.variant,
         substr(md5(e.user_id::text), 1, 10) as user_hash,
         substr(md5(coalesce(e.team_id::text,'')), 1, 8) as team_hash,
         p.excluded, e.is_seed, e.data
  from public.events e join public.profiles p on p.id = e.user_id
  order by e.created_at;
revoke all on public.events_export from anon, authenticated;
