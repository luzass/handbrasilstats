-- Run in Supabase SQL Editor. Existing matching fixtures are left unchanged.
begin;
set local time zone 'America/Sao_Paulo';

do $$
declare
  v_category text;
  comp uuid;
  teams uuid[];
  semifinal_count integer;
  pin uuid;
  lus uuid;
  others uuid[];
  fixture record;
  existing record;
begin
  foreach v_category in array array['Feminino', 'Masculino'] loop
    select c.id into strict comp from public.competitions c
    where c.year = 2026 and c.name = 'FinalFour 2026 - ' || v_category;

    select count(*) into semifinal_count from public.matches
    where competition_id = comp and match_stage = 'semifinal';
    if semifinal_count <> 2 then
      raise exception '%: esperadas 2 semifinais, encontradas %', v_category, semifinal_count;
    end if;

    select array_agg(distinct team_id order by team_id) into teams
    from (
      select home_team_id as team_id from public.matches
      where competition_id = comp and match_stage = 'semifinal'
      union all
      select away_team_id from public.matches
      where competition_id = comp and match_stage = 'semifinal'
    ) x;
    if cardinality(teams) <> 4 or array_position(teams, null) is not null then
      raise exception '%: esperados 4 times distintos nas semifinais', v_category;
    end if;

    select id into strict pin from public.teams
    where id = any(teams) and name ilike '%pinheiros%';
    select id into strict lus from public.teams
    where id = any(teams) and name ilike '%portugu%';
    if pin = lus then raise exception 'Times finais invalidos'; end if;
    select array_agg(id order by id) into others from public.teams
    where id = any(teams) and id not in (pin, lus);
    if cardinality(others) <> 2 then raise exception 'Terceiro lugar invalido'; end if;

    for fixture in
      select 'terceiro_lugar'::text as stage, others[1] as home_id,
        others[2] as away_id,
        case when v_category = 'Feminino' then timestamptz '2026-12-19 15:30:00-03'
          else timestamptz '2026-12-19 17:15:00-03' end as kickoff
      union all
      select 'final', pin, lus,
        case when v_category = 'Feminino' then timestamptz '2026-12-19 19:00:00-03'
          else timestamptz '2026-12-19 20:40:00-03' end
    loop
      select id, home_team_id, away_team_id into existing
      from public.matches where competition_id = comp and match_stage = fixture.stage;
      if found then
        if not ((existing.home_team_id = fixture.home_id and existing.away_team_id = fixture.away_id)
          or (existing.home_team_id = fixture.away_id and existing.away_team_id = fixture.home_id)) then
          raise exception '%: confronto ja cadastrado diferente para %', v_category, fixture.stage;
        end if;
      else
        insert into public.matches
          (competition_id, home_team_id, away_team_id, match_stage, match_datetime, status, scout_status)
        values (comp, fixture.home_id, fixture.away_id, fixture.stage, fixture.kickoff,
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
