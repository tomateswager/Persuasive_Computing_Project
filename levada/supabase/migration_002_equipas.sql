-- =====================================================================
-- LEVADA · migração 002 — equipas
-- Colar no Supabase → SQL Editor → New query → Run (uma vez).
--  1. A liga e as equipas mostram TODOS os membros (a exclusão de colegas
--     de Persuasive Computing continua a valer só para /#/dados e para a
--     League Table oficial).
--  2. É possível mudar de equipa ou sair dela sem apagar dados.
--  3. Os km de cada equipa contam as pausas feitas ENQUANTO se era membro
--     (events.team_id), por isso mudar de equipa não leva km consigo.
-- =====================================================================

create or replace function public.join_team(p_code text)
returns public.teams language plpgsql security definer set search_path = public as $$
declare t public.teams; p public.profiles; n int;
begin
  p := public._me();
  select * into t from public.teams where code = upper(trim(p_code));
  if not found then raise exception 'Código não encontrado.'; end if;
  if p.team_id = t.id then raise exception 'Já estás nesta equipa.'; end if;
  select count(*) into n from public.profiles where team_id = t.id;
  if n >= 5 then raise exception 'Esta equipa já tem 5 pessoas.'; end if;
  update public.profiles set team_id = t.id where id = p.id;
  perform public._log('team_joined', jsonb_build_object('created', false, 'from', p.team_id));
  return t;
end $$;

create or replace function public.create_team(p_name text)
returns public.teams language plpgsql security definer set search_path = public as $$
declare t public.teams; p public.profiles; c text;
begin
  p := public._me();
  loop
    c := 'LEV-' || lpad((floor(random()*10000))::int::text, 4, '0');
    exit when not exists (select 1 from public.teams where code = c);
  end loop;
  insert into public.teams (name, code) values (trim(p_name), c) returning * into t;
  update public.profiles set team_id = t.id where id = p.id;
  perform public._log('team_joined', jsonb_build_object('created', true, 'from', p.team_id));
  return t;
end $$;

create or replace function public.leave_team()
returns void language plpgsql security definer set search_path = public as $$
declare p public.profiles;
begin
  p := public._me();
  if p.team_id is null then return; end if;
  perform public._log('team_left', jsonb_build_object('from', p.team_id));
  update public.profiles set team_id = null where id = p.id;
end $$;

create or replace function public.complete_break(p_start_id bigint, p_moves int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  s public.events; p public.profiles; elapsed numeric; total int;
begin
  p := public._me();
  select * into s from public.events where id = p_start_id and user_id = p.id and type = 'break_started';
  if not found then raise exception 'pausa inválida'; end if;
  if exists (select 1 from public.events where user_id = p.id and type = 'break_completed'
             and (data->>'start_id')::bigint = p_start_id) then
    raise exception 'pausa já registada';
  end if;
  elapsed := extract(epoch from now() - s.created_at);
  if elapsed < 100 or elapsed > 900 then
    raise exception 'duração inválida (% s)', round(elapsed);
  end if;
  if coalesce(p_moves,0) < 3 then raise exception 'movimentos insuficientes'; end if;
  perform public._log('break_completed', jsonb_build_object(
    'start_id', p_start_id, 'moves', p_moves, 'mode', s.data->>'mode', 'seconds', round(elapsed)));
  if p.team_id is null then
    select count(*) into total from public.events where user_id = p.id and type = 'break_completed';
  else
    select count(*) into total from public.events where team_id = p.team_id and type = 'break_completed';
  end if;
  return jsonb_build_object('team_breaks', total);
end $$;

create or replace function public.get_home()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.profiles; t public.teams; res jsonb;
begin
  p := public._me();
  select * into t from public.teams where id = p.team_id;
  select jsonb_build_object(
    'profile', to_jsonb(p),
    'team', case when t.id is null then null else jsonb_build_object(
        'id', t.id, 'name', t.name, 'code', t.code,
        'breaks', (select count(*) from public.events e
                   where e.type = 'break_completed' and e.team_id = t.id),
        'members', (select coalesce(jsonb_agg(jsonb_build_object(
                        'nickname', m.nickname, 'me', m.id = p.id,
                        'week', (select count(*) from public.events e where e.user_id = m.id
                                 and e.team_id = t.id and e.type = 'break_completed'
                                 and e.created_at >= public._week_start()))
                      order by m.created_at), '[]'::jsonb)
                    from public.profiles m where m.team_id = t.id),
        'recent', (select coalesce(jsonb_agg(x order by x->>'at' desc), '[]'::jsonb) from (
                     select jsonb_build_object('nickname', m.nickname, 'at', e.created_at) x
                     from public.events e join public.profiles m on m.id = e.user_id
                     where e.type = 'break_completed' and e.team_id = t.id and m.id <> p.id
                     order by e.created_at desc limit 5) r)
      ) end,
    'my_breaks', (select count(*) from public.events where user_id = p.id and type = 'break_completed'),
    'today', (select count(*) from public.events where user_id = p.id and type = 'break_completed'
              and public._lisbon_day(created_at) = public._lisbon_day(now())),
    'streak', public._streak(p.id)
  ) into res;
  return res;
end $$;

-- Liga do jogo: todas as equipas com pelo menos 1 membro, todos os membros contam.
create or replace function public.get_league()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare my_team uuid;
begin
  select team_id into my_team from public.profiles where id = auth.uid();
  return (
    select coalesce(jsonb_agg(r order by (r->>'km_per_member')::numeric desc, (r->>'breaks')::int desc, r->>'name'), '[]'::jsonb)
    from (
      select jsonb_build_object(
        'name', t.name,
        'members', mem.n,
        'breaks', wk.n,
        'km_per_member', round(wk.n * 0.1 / greatest(mem.n, 1), 2),
        'mine', t.id = my_team
      ) r
      from public.teams t
      cross join lateral (select count(*) n from public.profiles m where m.team_id = t.id) mem
      cross join lateral (select count(*) n from public.events e
                          where e.team_id = t.id and e.type = 'break_completed'
                            and e.created_at >= public._week_start()) wk
      where mem.n > 0
    ) q
  );
end $$;

revoke execute on function public.leave_team() from public, anon;
grant execute on function public.leave_team() to authenticated;
