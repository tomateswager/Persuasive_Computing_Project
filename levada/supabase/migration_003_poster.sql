-- =====================================================================
-- LEVADA · migração 003 — estatísticas do Results Poster (/#/poster)
-- Colar no Supabase → SQL Editor → New query → Run (uma vez).
-- Só devolve agregados e, para o A/B, uma linha por utilizador SEM qualquer
-- identificador (versão, avisos vistos, pausas). Exclui colegas de PC e contas de teste.
-- =====================================================================

create or replace function public.get_poster_stats()
returns jsonb language sql stable security definer set search_path = public as $$
  with u as (
    select p.id, p.variant from public.profiles p where not p.excluded and p.onboarded
  ),
  ev as (
    select e.* from public.events e join u on u.id = e.user_id
  ),
  per_user as (
    select u.variant,
      count(*) filter (where ev.type = 'prompt_shown')    as prompts,
      count(*) filter (where ev.type = 'break_completed') as completions,
      count(distinct (date_trunc('week', ev.created_at at time zone 'Europe/Lisbon')))
        filter (where ev.type = 'break_completed')        as active_weeks
    from u left join ev on ev.user_id = u.id
    group by u.id, u.variant
  )
  select jsonb_build_object(
    'generated_at', now(),
    'first_event', (select min(created_at) from ev),
    'last_event',  (select max(created_at) from ev),
    'funnel', jsonb_build_object(
      'onboarded',      (select count(*) from u),
      'saw_prompt',     (select count(*) from per_user where prompts > 0),
      'started_break',  (select count(distinct user_id) from ev where type in ('break_started', 'break_completed')),
      'completed',      (select count(*) from per_user where completions > 0),
      'two_plus_weeks', (select count(*) from per_user where active_weeks >= 2)
    ),
    'ab_users', (select coalesce(jsonb_agg(jsonb_build_object('v', variant, 'p', prompts, 'c', completions)), '[]'::jsonb)
                 from per_user where prompts > 0),
    'prompts',  (select count(*) from ev where type = 'prompt_shown'),
    'skips',    (select count(*) from ev where type = 'break_skipped'),
    'starts',   (select jsonb_object_agg(coalesce(src, 'tap'), n) from (
                   select data->>'source' src, count(*) n from ev where type = 'break_started' group by 1) s),
    'modes',    (select jsonb_object_agg(coalesce(m, 'normal'), n) from (
                   select data->>'mode' m, count(*) n from ev where type = 'break_completed' group by 1) s),
    'incomplete', (select count(*) from ev where type = 'break_abandoned'),
    'checkins', (select jsonb_object_agg(a, n) from (
                   select data->>'answer' a, count(*) n from ev where type = 'checkin' group by 1) s),
    'highfives', (select count(*) from ev where type = 'highfive_sent'),
    'teams',     (select count(distinct p.team_id) from public.profiles p where p.team_id is not null and not p.excluded),
    'notif',     (select count(distinct user_id) from ev where type = 'notifications_enabled'),
    'transparency_views', (select count(distinct user_id) from ev where type = 'transparency_viewed'),
    'deleted_note', 'Utilizadores que apagaram os dados já não aparecem.'
  )
$$;

revoke execute on function public.get_poster_stats() from public;
grant execute on function public.get_poster_stats() to anon, authenticated;
