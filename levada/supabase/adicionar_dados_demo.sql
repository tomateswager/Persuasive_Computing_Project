-- LEVADA · ADICIONAR DADOS DE DEMONSTRAÇÃO (tudo num só ficheiro)
-- Colar no Supabase → SQL Editor → Run. Para apagar: remove_demo.sql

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

-- =====================================================================
-- LEVADA · dados de DEMONSTRAÇÃO realistas
-- Pré-requisito: migration_004_demo_flag.sql.
-- Gera ~60 utilizadores, ~12 equipas e o histórico de sessões, avisos e pausas
-- entre 10 nov e ontem. Tudo fica marcado com is_seed = true.
-- Apagar com remove_demo.sql. Para gerar de novo: remove_demo.sql e depois isto.
-- O resultado é sempre o mesmo (semente fixa).
-- =====================================================================
do $$
declare
  t0         timestamptz := timestamptz '2026-11-10 09:00 Europe/Lisbon';
  t_end      timestamptz := least(now() - interval '2 hours', timestamptz '2026-12-12 23:00 Europe/Lisbon');
  n_days     int;
  team_names text[] := array['Os Lagartixas','Levadeiros FCEE','Pausa Café','Turma do Lido','Ponta do Sol Squad',
                             'Engenharia em Pé','Bisbis Voadores','Os do Penteado','Monte Mexe','Laurissilva Crew',
                             'Gestão Ativa','Psico em Movimento'];
  animals    text[] := array['Teira','Freira','Bisbis','Tentilhão','Pombo','Garajau','Cagarra','Lobo','Morcego','Corre-caminhos','Fura-bardos','Papinho'];
  team_ids   uuid[] := '{}';
  team_count int[] := array[0,0,0,0,0,0,0,0,0,0,0,0];
  slot       int;
  t          record;
  uid        uuid;
  i          int; d int; s int; k int;
  v          text;
  tid        uuid;
  signup     timestamptz;
  day_ts     timestamptz;
  ts         timestamptz;
  p_study    numeric; half_life numeric; quick_churn boolean; conv_factor numeric;
  lib_user   boolean; minutes int; pledge int; excluded boolean;
  base_conv  numeric; p_today numeric; dow int; sessions int;
  start_id   bigint; moves int; mode text; src text; ans text;
  has_notif  boolean;
  n_users    int := 64;            -- 58 pessoas reais + 6 colegas de PC (excluídos)
begin
  perform setseed(0.4242);
  n_days := greatest(1, floor(extract(epoch from t_end - t0) / 86400)::int);

  -- Equipas
  for i in 1..array_length(team_names, 1) loop
    tid := null;
    insert into public.teams (name, code, created_at, is_seed)
    values (team_names[i], 'LEV-' || lpad((1000 + i * 731 % 9000)::text, 4, '0'),
            t0 + (floor(random() * 10) || ' days')::interval + (floor(random() * 10) || ' hours')::interval, true)
    on conflict (code) do nothing
    returning id into tid;
    if tid is not null then team_ids := team_ids || tid; end if;
  end loop;

  for i in 1..n_users loop
    uid := gen_random_uuid();
    excluded := i > 58;
    v := case when random() < 0.5 then 'A' else 'B' end;

    -- Inscrição: pico no lançamento (cartazes), depois a cair
    signup := t0 + (case
                      when random() < 0.42 then floor(random() * 4)
                      when random() < 0.55 then 4 + floor(random() * 7)
                      when random() < 0.70 then 11 + floor(random() * 8)
                      else 19 + floor(random() * greatest(1, n_days - 20)) end || ' days')::interval
                  + ((floor(random() * 13)) || ' hours')::interval + ((floor(random() * 60)) || ' minutes')::interval;
    if signup > t_end - interval '1 day' then signup := t_end - interval '1 day' - (floor(random()*3) || ' days')::interval; end if;

    -- Perfil de comportamento (heterogéneo, como gente real)
    quick_churn := random() < 0.22;                         -- experimentam e desaparecem
    p_study     := 0.35 + random() * 0.5;                  -- prob. de estudar com a app num dia
    half_life   := 8 + random() * 27;                       -- dias até o interesse cair para metade
    conv_factor := 0.55 + random() * 0.9;                   -- uns aceitam a pausa mais do que outros
    lib_user    := random() < 0.28;                         -- estuda na biblioteca
    minutes     := (array[25,45,45,45,60])[1 + floor(random() * 5)::int];
    pledge      := (array[1,1,1,2,2,3])[1 + floor(random() * 6)::int];
    has_notif   := random() < 0.6;
    base_conv   := case when v = 'B' then 0.50 else 0.42 end;

    -- Equipa: 85 % têm equipa; colegas de PC ficam juntos
    tid := null;
    if excluded then slot := 11 + (i % 2);
    elsif random() < 0.85 then slot := 1 + floor(random() * 10)::int;
    else slot := null; end if;
    if slot is not null then
      for k in 0..9 loop                                   -- máximo de 5 por equipa
        if team_count[slot] < 5 then tid := team_ids[slot]; team_count[slot] := team_count[slot] + 1; exit; end if;
        slot := case when excluded then 11 + ((slot - 10) % 2) else 1 + (slot % 10) end;
      end loop;
    end if;

    insert into auth.users (id, instance_id, aud, role, is_anonymous, created_at, updated_at)
    values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', true, signup, signup);
    insert into public.profiles (id, nickname, variant, team_id, is_adult, pc_student, excluded, pledge,
                                 block_minutes, streak_enabled, onboarded, created_at, is_seed)
    values (uid, animals[1 + floor(random() * 12)::int] || '-' || (1 + floor(random() * 99))::int, v, tid, true,
            excluded, excluded, pledge, minutes, random() < 0.9, true, signup, true);

    insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed) values
      (uid, 'user_created', v, null, '{}', signup, true),
      (uid, 'pledge_made',  v, null, jsonb_build_object('pledge', pledge), signup + interval '40 seconds', true);
    if tid is not null then
      insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
      values (uid, 'team_joined', v, tid, '{"created": false}', signup + interval '70 seconds', true);
    end if;
    if has_notif then
      insert into public.events (user_id, type, variant, team_id, created_at, is_seed)
      values (uid, 'notifications_enabled', v, tid, signup + interval '2 minutes', true);
    end if;
    if random() < 0.15 then
      insert into public.events (user_id, type, variant, team_id, created_at, is_seed)
      values (uid, 'transparency_viewed', v, tid, signup + (floor(random() * 5) || ' days')::interval, true);
    end if;

    -- Dia a dia
    for d in 0 .. greatest(0, floor(extract(epoch from t_end - signup) / 86400)::int) loop
      exit when quick_churn and d > 1 + floor(random() * 3);
      day_ts := date_trunc('day', signup at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon' + (d || ' days')::interval;
      dow := extract(isodow from day_ts at time zone 'Europe/Lisbon');
      p_today := p_study * exp(-d / half_life)
                 * case dow when 5 then 0.7 when 6 then 0.4 when 7 then 0.6 else 1 end
                 * case when day_ts >= timestamptz '2026-12-01 00:00 Europe/Lisbon' then 1.25 else 1 end;  -- época de testes
      if d = 0 then p_today := 1; end if;                   -- no dia da inscrição experimentam sempre
      continue when random() > p_today;

      sessions := 1 + floor(random() * (pledge + 1))::int;
      for s in 1..sessions loop
        ts := day_ts + ((9 + floor(random() * 10)) || ' hours')::interval + (floor(random() * 60) || ' minutes')::interval
              + ((s - 1) * (minutes + 15) || ' minutes')::interval;
        if d = 0 and ts < signup then ts := signup + interval '3 minutes' + ((s - 1) * (minutes + 15) || ' minutes')::interval; end if;
        exit when ts + (minutes || ' minutes')::interval > t_end
               or (ts + (minutes + 5 || ' minutes')::interval) at time zone 'Europe/Lisbon' >= (day_ts at time zone 'Europe/Lisbon') + interval '23 hours 30 minutes';

        if random() < 0.12 then
          -- Pausa manual ("Fazer uma pausa agora")
          src := 'manual';
        else
          src := 'timer';
          insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
          values (uid, 'session_started', v, tid, jsonb_build_object('minutes', minutes), ts, true);
          if random() < 0.1 then
            insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
            values (uid, 'session_ended', v, tid, jsonb_build_object('completed', false, 'minutes', minutes),
                    ts + ((5 + floor(random() * (minutes - 5))) || ' minutes')::interval, true);
            continue;
          end if;
          ts := ts + (minutes || ' minutes')::interval;
          insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
          values (uid, 'session_ended', v, tid, jsonb_build_object('completed', true, 'minutes', minutes), ts, true);
        end if;

        insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
        values (uid, 'prompt_shown', v, tid, jsonb_build_object('source', src), ts + interval '1 second', true);

        if random() < least(0.92, base_conv * conv_factor * case when src = 'manual' then 1.6 else 1 end) then
          mode := case when (lib_user and random() < 0.8) or (not lib_user and random() < 0.08) then 'biblioteca' else 'normal' end;
          src  := case when src = 'manual' then 'tap' when random() < 0.56 then 'autostart' else 'tap' end;
          ts := ts + case when src = 'autostart' then interval '10 seconds' else ((2 + floor(random() * 7)) || ' seconds')::interval end;
          insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
          values (uid, 'break_started', v, tid, jsonb_build_object('mode', mode, 'source', src), ts, true)
          returning id into start_id;

          if random() < 0.08 then
            moves := floor(random() * 3)::int;
            insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
            values (uid, 'break_abandoned', v, tid,
                    jsonb_build_object('reason', case when random() < 0.5 then 'closed' else 'moves' end, 'confirmed', moves, 'start_id', start_id),
                    ts + ((20 + floor(random() * 100)) || ' seconds')::interval, true);
          else
            moves := case when random() < 0.78 then 4 else 3 end;
            for k in 1..4 loop
              insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
              values (uid, case when k <= moves or (moves = 3 and k < 4) then 'move_confirmed' else 'move_skipped' end, v, tid,
                      jsonb_build_object('move', k, 'start_id', start_id), ts + ((k * 28 + floor(random() * 4)) || ' seconds')::interval, true);
            end loop;
            insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
            values (uid, 'break_completed', v, tid,
                    jsonb_build_object('start_id', start_id, 'moves', moves, 'mode', mode, 'seconds', 120 + floor(random() * 3)),
                    ts + ((120 + floor(random() * 3)) || ' seconds')::interval, true);
            if random() < 0.35 then
              ans := case when random() < 0.62 then 'Sim' when random() < 0.74 then 'Igual' else 'Não' end;
              insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
              values (uid, 'checkin', v, tid, jsonb_build_object('answer', ans), ts + interval '130 seconds', true);
            end if;
            if tid is not null and random() < 0.12 then
              insert into public.events (user_id, type, variant, team_id, created_at, is_seed)
              values (uid, 'highfive_sent', v, tid, ts + interval '140 seconds', true);
            end if;
            if tid is not null and random() < 0.05 then
              insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
              values (uid, 'landmark_viewed', v, tid, '{"id":"laurissilva"}', ts + interval '150 seconds', true);
            end if;
          end if;
        else
          insert into public.events (user_id, type, variant, team_id, data, created_at, is_seed)
          values (uid, 'break_skipped', v, tid, jsonb_build_object('source', src),
                  ts + ((2 + floor(random() * 8)) || ' seconds')::interval, true);
        end if;
      end loop;
    end loop;
  end loop;
end $$;

-- Resumo do que foi gerado
select
  (select count(*) from public.profiles where is_seed)                                    as utilizadores_demo,
  (select count(*) from public.teams where is_seed)                                       as equipas_demo,
  (select count(*) from public.events where is_seed and type = 'break_completed')         as pausas_demo,
  (select count(*) from public.events where is_seed)                                      as eventos_demo;
