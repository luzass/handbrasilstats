-- Run in Supabase SQL Editor. Existing matching fixtures are left unchanged.
begin;
set local time zone 'America/Sao_Paulo';

do $$
declare
  v_category text;
  v_comp uuid;
  v_teams uuid[];
  v_semifinal_count integer;
  v_pin uuid;
  v_lus uuid;
  v_others uuid[];
  v_fixture record;
  v_existing record;
begin
  foreach v_category in array array['Feminino', 'Masculino'] loop
    select c.id into strict v_comp from public.competitions c
    where c.year = 2026 and c.name = 'FinalFour 2026 - ' || v_category;

    select count(*) into v_semifinal_count from public.matches m
    where m.competition_id = v_comp and m.match_stage = 'semifinal';
    if v_semifinal_count <> 2 then
      raise exception '%: esperadas 2 semifinais, encontradas %', v_category, v_semifinal_count;
    end if;

    select array_agg(distinct x.team_id order by x.team_id) into v_teams
    from (
      select m.home_team_id as team_id from public.matches m
      where m.competition_id = v_comp and m.match_stage = 'semifinal'
      union all
      select m.away_team_id from public.matches m
      where m.competition_id = v_comp and m.match_stage = 'semifinal'
    ) x;
    if cardinality(v_teams) <> 4 or array_position(v_teams, null) is not null then
      raise exception '%: esperados 4 times distintos nas semifinais', v_category;
    end if;

    select t.id into strict v_pin from public.teams t
    where t.id = any(v_teams) and t.name ilike '%pinheiros%';
    select t.id into strict v_lus from public.teams t
    where t.id = any(v_teams) and t.name ilike '%portugu%';
    if v_pin = v_lus then raise exception 'Times finais invalidos'; end if;
    select array_agg(t.id order by t.id) into v_others from public.teams t
    where t.id = any(v_teams) and t.id not in (v_pin, v_lus);
    if cardinality(v_others) <> 2 then raise exception 'Terceiro lugar invalido'; end if;

    for v_fixture in
      select 'terceiro_lugar'::text as stage, v_others[1] as home_id,
        v_others[2] as away_id,
        case when v_category = 'Feminino' then timestamptz '2026-12-19 15:30:00-03'
          else timestamptz '2026-12-19 17:15:00-03' end as kickoff
      union all
      select 'final', v_pin, v_lus,
        case when v_category = 'Feminino' then timestamptz '2026-12-19 19:00:00-03'
          else timestamptz '2026-12-19 20:40:00-03' end
    loop
      select m.id, m.home_team_id, m.away_team_id into v_existing
      from public.matches m where m.competition_id = v_comp and m.match_stage = v_fixture.stage;
      if found then
        if not ((v_existing.home_team_id = v_fixture.home_id and v_existing.away_team_id = v_fixture.away_id)
          or (v_existing.home_team_id = v_fixture.away_id and v_existing.away_team_id = v_fixture.home_id)) then
          raise exception '%: confronto ja cadastrado diferente para %', v_category, v_fixture.stage;
        end if;
      else
        insert into public.matches
          (competition_id, home_team_id, away_team_id, match_stage, match_datetime, status, scout_status)
        values (v_comp, v_fixture.home_id, v_fixture.away_id, v_fixture.stage, v_fixture.kickoff,
          'agendado', 'nao_iniciado');
      end if;
    end loop;
  end loop;
end $$;
commit;

select c.name as campeonato, m.match_stage, h.name as mandante, a.name as visitante,
  m.match_datetime at time zone 'America/Sao_Paulo' as horario_local
from public.matches m join public.competitions c on c.id = m.competition_id
join public.teams h on h.id = m.home_team_id
join public.teams a on a.id = m.away_team_id
where c.year = 2026 and c.name in ('FinalFour 2026 - Feminino', 'FinalFour 2026 - Masculino')
  and m.match_stage in ('final', 'terceiro_lugar')
order by m.match_datetime;
