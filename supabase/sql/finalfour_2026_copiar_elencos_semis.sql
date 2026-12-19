-- Run after registering finals and third-place matches.
-- Copy active semifinal rosters within the same competition and team.
-- Existing match_players (including inactive ones) are never overwritten.
begin;
lock table public.match_players in share row exclusive mode;

with games as (
  select m.id, m.competition_id, m.home_team_id, m.away_team_id, m.match_stage
  from public.matches m
  join public.competitions c on c.id = m.competition_id
  where c.year = 2026
    and c.name in ('FinalFour 2026 - Feminino', 'FinalFour 2026 - Masculino')
    and m.match_stage in ('semifinal', 'final', 'terceiro_lugar')
), sides as (
  select id, competition_id, match_stage, home_team_id as team_id from games
  union all
  select id, competition_id, match_stage, away_team_id from games
), sources as (
  select competition_id, team_id, min(id::text)::uuid as match_id
  from sides where match_stage = 'semifinal'
  group by competition_id, team_id having count(*) = 1
), candidates as (
  select target.id as match_id, target.team_id, p.player_id, p.shirt_number,
    p.is_goalkeeper, p.position_in_match, p.is_active_in_match
  from sides target
  join sources src on src.competition_id = target.competition_id and src.team_id = target.team_id
  join public.match_players p on p.match_id = src.match_id and p.team_id = src.team_id
  where target.match_stage in ('final', 'terceiro_lugar')
    and p.is_active_in_match is true
    and not exists (
      select 1 from public.match_players existing
      where existing.match_id = target.id and existing.team_id = target.team_id
        and existing.player_id = p.player_id
    )
), inserted as (
  insert into public.match_players
    (match_id, team_id, player_id, shirt_number, is_goalkeeper, position_in_match, is_active_in_match)
  select match_id, team_id, player_id, shirt_number, is_goalkeeper, position_in_match, is_active_in_match
  from candidates
  returning match_id, team_id
)
select c.name as campeonato, m.match_stage, t.name as time, count(*) as atletas_copiados
from inserted i
join public.matches m on m.id = i.match_id
join public.competitions c on c.id = m.competition_id
join public.teams t on t.id = i.team_id
group by c.name, m.match_stage, t.name
order by c.name, m.match_stage, t.name;
commit;
