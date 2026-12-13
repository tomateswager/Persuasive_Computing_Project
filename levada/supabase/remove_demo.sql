-- Apaga TODOS os dados de demonstração gerados por seed_demo.sql.
-- Os utilizadores e equipas reais não são tocados.
delete from auth.users where id in (select id from public.profiles where is_seed);
delete from public.teams where is_seed;
